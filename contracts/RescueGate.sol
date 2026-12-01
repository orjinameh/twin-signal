// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title RescueGate
/// @notice Authenticated destination callback on Base Sepolia.
/// @dev    Only callable by the chain's callback proxy, and only with our Reactive
///         contract as the injected first-160-bit RVM sender. Re-checks freshness
///         of BOTH origin timestamps, enforces cooldown + per-rescue cap +
///         per-day cap, and performs a capped partial repay `amount =
///         min(neededToReachTargetHF, cap)` from the borrower's pre-funded rescue
///         allowance. Two-origin agreement was already enforced on Lasna; this
///         contract re-verifies everything it can on the destination chain and
///         never trusts the UI.
interface IPositionVault {
    function repayFromRescue(uint256 positionId, uint256 amount) external;
    function neededToReachTargetHF(uint256 positionId) external view returns (uint256);
    function healthFactor(uint256 positionId) external view returns (uint256);
    function debtOf(uint256 positionId) external view returns (uint256);
    function rescueAllowanceOf(uint256 positionId) external view returns (uint256);
}

contract RescueGate {
    address public immutable callbackProxy; // chain callback proxy (Base Sepolia)
    address public reactiveContract; // our Lasna reactive address (RVM sender)
    IPositionVault public immutable vault;

    uint256 public immutable repayCap; // per-rescue cap, 1e18
    uint256 public immutable dailyCap; // per-day cap, 1e18
    uint256 public immutable cooldown; // seconds between rescues per position
    uint256 public immutable freshnessWindow; // seconds, applied to tsA & tsB
    uint256 public immutable clockSkew; // seconds tolerance for future timestamps

    address internal _deployer;
    bool internal _reactiveSet;

    mapping(uint256 => uint256) public lastRescueAt; // per position
    mapping(uint256 => uint256) public dailySpent; // per day bucket
    mapping(uint256 => uint256) public dailyWindowStart; // per position

    event RescueExecuted(
        uint256 indexed positionId,
        uint256 amount,
        uint256 healthFactorBefore,
        uint256 healthFactorAfter,
        uint256 tsA,
        uint256 tsB,
        uint256 executedAt,
        uint256 reactive
    );
    event RescueRefused(uint256 indexed positionId, string reason);

    /// @notice One-time wiring of the reactive contract address (deploy-time only).
    function setReactiveContract(address reactive_) external {
        require(msg.sender == _deployer, "not deployer");
        require(!_reactiveSet, "already set");
        require(reactive_ != address(0), "zero");
        reactiveContract = reactive_;
        _reactiveSet = true;
    }

    error NotCallbackProxy();
    error BadReactiveSender();
    error StaleTimestamp(string which);
    error OriginWindowExceeded();
    error CooldownActive();
    error DailyCapExceeded();
    error ZeroAmount();

    constructor(
        address callbackProxy_,
        address reactiveContract_,
        address vault_,
        uint256 repayCap_,
        uint256 dailyCap_,
        uint256 cooldown_,
        uint256 freshnessWindow_,
        uint256 clockSkew_
    ) {
        callbackProxy = callbackProxy_;
        reactiveContract = reactiveContract_;
        _deployer = msg.sender;
        vault = IPositionVault(vault_);
        repayCap = repayCap_;
        dailyCap = dailyCap_;
        cooldown = cooldown_;
        freshnessWindow = freshnessWindow_;
        clockSkew = clockSkew_;
    }

    /// @notice Reactive callback. `reactive` first arg is injected by the system
    ///         (first 160 bits overwritten with the calling reactive contract).
    function rescue(
        address reactive,
        uint256 positionId,
        uint256 repayAmount, // hint from reactive: min(needed, cap); re-checked here
        uint256 tsA,
        uint256 tsB
    )
        external
    {
        // ---- authentication ----
        if (msg.sender != callbackProxy) revert NotCallbackProxy();
        if (reactive != reactiveContract || reactive == address(0)) revert BadReactiveSender();

        // ---- freshness re-check of BOTH origins ----
        _requireFresh(tsA, "tsA");
        _requireFresh(tsB, "tsB");
        uint256 delta = tsA > tsB ? tsA - tsB : tsB - tsA;
        if (delta > freshnessWindow) revert OriginWindowExceeded();

        // ---- cooldown ----
        if (block.timestamp < lastRescueAt[positionId] + cooldown) revert CooldownActive();

        // ---- amount = min(needed, cap, allowance, debt, reactiveHint) ----
        uint256 needed = vault.neededToReachTargetHF(positionId);
        uint256 allowance = vault.rescueAllowanceOf(positionId);
        uint256 debt = vault.debtOf(positionId);
        uint256 amount = needed;
        if (amount > repayCap) amount = repayCap;
        if (repayAmount != 0 && repayAmount < amount) amount = repayAmount;
        if (amount > allowance) amount = allowance;
        if (amount > debt) amount = debt;
        if (amount == 0) revert ZeroAmount();

        // ---- per-day cap ----
        uint256 dayBucket = block.timestamp / 1 days;
        uint256 start = dailyWindowStart[positionId];
        uint256 spent = dailySpent[positionId];
        if (start != dayBucket) {
            start = dayBucket;
            spent = 0;
        }
        if (spent + amount > dailyCap) {
            amount = dailyCap > spent ? dailyCap - spent : 0;
            if (amount == 0) revert DailyCapExceeded();
        }

        uint256 hfBefore = vault.healthFactor(positionId);

        // effects before interaction
        lastRescueAt[positionId] = block.timestamp;
        dailyWindowStart[positionId] = start;
        dailySpent[positionId] = spent + amount;

        vault.repayFromRescue(positionId, amount);

        emit RescueExecuted(
            positionId,
            amount,
            hfBefore,
            vault.healthFactor(positionId),
            tsA,
            tsB,
            block.timestamp,
            uint256(uint160(reactive))
        );
    }

    function _requireFresh(uint256 ts, string memory which) internal view {
        if (ts == 0) revert StaleTimestamp(which);
        if (ts > block.timestamp + clockSkew) revert StaleTimestamp(which); // future
        if (block.timestamp > ts + freshnessWindow + clockSkew) revert StaleTimestamp(which); // too old
    }
}
