// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title PositionVault
/// @notice Minimal lending-position adapter on Base Sepolia.
/// @dev    Honest scope: a deliberately minimal local adapter, NOT a production
///         lending market. Collateral is ETH locked in this contract; debt is a
///         bookkept amount in 1e18 units; collateral price comes from `PriceBeacon`.
///         The only protected action is `repayFromRescue`, callable solely by
///         `RescueGate`, spending a borrower-pre-funded, capped rescue allowance.
///         It reduces real on-chain debt; nothing here can pull collateral out.
interface IPriceBeacon {
    function lastPrice(bytes32 asset) external view returns (uint256);
}

contract PositionVault {
    uint256 public constant WAD = 1e18;

    struct Position {
        address owner;
        bytes32 asset;
        uint256 collateral; // 1e18 scale (ETH locked)
        uint256 debt; // 1e18 scale
        uint256 rescueAllowance; // 1e18 scale, pre-funded by borrower
    }

    mapping(uint256 => Position) public positions;
    uint256 public nextPositionId = 1;

    address public immutable priceBeacon;
    address public rescueGate;

    /// @notice Health factor below this (1e18 scale) means liquidatable.
    uint256 public liquidationThreshold = 1e18;
    /// @notice Rescue aims to lift health factor above this (1e18 scale).
    uint256 public targetHealthFactor = 1.2e18;

    event PositionOpened(
        uint256 indexed positionId, address indexed owner, bytes32 indexed asset, uint256 collateral, uint256 debt
    );
    event Repaid(uint256 indexed positionId, uint256 amount, uint256 newDebt);
    event RescueRepaid(uint256 indexed positionId, uint256 amount, uint256 newDebt, uint256 healthFactorAfter);
    event RescueAllowanceFunded(uint256 indexed positionId, uint256 amount, uint256 total);
    event RescueGateSet(address indexed rescueGate);

    error NotOwner();
    error NotRescueGate();
    error UnknownPosition();
    error InsufficientRescueAllowance();

    modifier onlyOwner(uint256 positionId) {
        if (positions[positionId].owner != msg.sender) revert NotOwner();
        _;
    }

    constructor(address priceBeacon_) {
        priceBeacon = priceBeacon_;
    }

    function setRescueGate(address rescueGate_) external {
        // one-time wiring by contract deployer via deployment script; kept simple
        require(rescueGate == address(0), "already set");
        rescueGate = rescueGate_;
        emit RescueGateSet(rescueGate_);
    }

    /// @notice Open a position. msg.value becomes locked collateral.
    function openPosition(bytes32 asset, uint256 debt) external payable returns (uint256 positionId) {
        positionId = nextPositionId++;
        positions[positionId] =
            Position({owner: msg.sender, asset: asset, collateral: msg.value, debt: debt, rescueAllowance: 0});
        emit PositionOpened(positionId, msg.sender, asset, msg.value, debt);
    }

    /// @notice Pre-fund the capped rescue allowance with real ETH.
    function fundRescue(uint256 positionId) external payable {
        Position storage p = _pos(positionId);
        p.rescueAllowance += msg.value;
        emit RescueAllowanceFunded(positionId, msg.value, p.rescueAllowance);
    }

    /// @notice Withdraw rescue allowance (owner only).
    function withdrawRescue(uint256 positionId, uint256 amount) external onlyOwner(positionId) {
        Position storage p = _pos(positionId);
        if (amount > p.rescueAllowance) revert InsufficientRescueAllowance();
        p.rescueAllowance -= amount;
        (bool ok,) = payable(msg.sender).call{value: amount}("");
        require(ok, "transfer failed");
    }

    /// @notice Borrower's own manual repay (real ETH reduces debt).
    function repay(uint256 positionId) external payable {
        Position storage p = _pos(positionId);
        uint256 payAmount = msg.value > p.debt ? p.debt : msg.value;
        p.debt -= payAmount;
        // refund overpayment
        if (msg.value > payAmount) {
            (bool ok,) = payable(msg.sender).call{value: msg.value - payAmount}("");
            require(ok, "refund failed");
        }
        emit Repaid(positionId, payAmount, p.debt);
    }

    /// @notice Capped partial repay from the pre-funded rescue allowance.
    /// @dev    Callable ONLY by RescueGate. Reduces real on-chain debt.
    function repayFromRescue(uint256 positionId, uint256 amount) external {
        if (msg.sender != rescueGate) revert NotRescueGate();
        Position storage p = _pos(positionId);
        if (amount > p.rescueAllowance) revert InsufficientRescueAllowance();
        uint256 payAmount = amount > p.debt ? p.debt : amount;
        p.rescueAllowance -= payAmount;
        p.debt -= payAmount;
        // Bookkeeping adapter: rescue allowance ETH remains in vault; debt reduced.
        emit RescueRepaid(positionId, payAmount, p.debt, healthFactor(positionId));
    }

    // ---------- views ----------

    function _pos(uint256 positionId) internal view returns (Position storage) {
        Position storage p = positions[positionId];
        if (p.owner == address(0)) revert UnknownPosition();
        return p;
    }

    function positionAsset(uint256 positionId) external view returns (bytes32) {
        return _pos(positionId).asset;
    }

    function debtOf(uint256 positionId) external view returns (uint256) {
        return _pos(positionId).debt;
    }

    function collateralOf(uint256 positionId) external view returns (uint256) {
        return _pos(positionId).collateral;
    }

    function rescueAllowanceOf(uint256 positionId) external view returns (uint256) {
        return _pos(positionId).rescueAllowance;
    }

    function priceOf(bytes32 asset) public view returns (uint256) {
        return IPriceBeacon(priceBeacon).lastPrice(asset);
    }

    /// @notice Health factor in 1e18 scale. >1e18 means above liquidation.
    function healthFactor(uint256 positionId) public view returns (uint256) {
        Position storage p = _pos(positionId);
        if (p.debt == 0) return type(uint256).max;
        uint256 price = priceOf(p.asset);
        // priced collateral in debt-token units (1e18 scale)
        uint256 pricedCollateral = (p.collateral * price) / WAD;
        // health factor 1e18 scale
        return (pricedCollateral * WAD) / p.debt;
    }

    function liquidatable(uint256 positionId) public view returns (bool) {
        return healthFactor(positionId) < liquidationThreshold;
    }

    /// @notice Debt to repay to reach `targetHealthFactor`, before caps. 1e18 scale.
    function neededToReachTargetHF(uint256 positionId) public view returns (uint256) {
        Position storage p = _pos(positionId);
        uint256 price = priceOf(p.asset);
        if (price == 0 || targetHealthFactor == 0) return 0;
        uint256 pricedCollateral = (p.collateral * price) / WAD; // debt-token units
        // want pricedCollateral / (debt - r) == targetHealthFactor
        // debt - r == pricedCollateral / targetHealthFactor  (both 1e18-scaled)
        uint256 debtAfter = (pricedCollateral * WAD) / targetHealthFactor;
        if (debtAfter >= p.debt) return 0;
        return p.debt - debtAfter;
    }
}
