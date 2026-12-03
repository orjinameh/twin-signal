// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";
import {ISubscriptionService} from "@reactive/src/interfaces/ISubscriptionService.sol";
import {IPayable} from "@reactive/src/interfaces/IPayable.sol";
import {IPayer} from "@reactive/src/interfaces/IPayer.sol";

/// @title RecordSystemContract
/// @notice Test-only stand-in for the Reactive system contract, etched at
///         0x8888... on a local chain. It records subscriptions and callback
///         requests and performs no delivery. Foundry tests only.
///
/// @dev    Fee semantics match the deployed Lasna system contract, verified by
///         `cast run` of a real dispatch:
///           - `requestCallbackV_1_0` must be called with **zero** value; a
///             non-zero value makes the system revert immediately;
///           - the callback fee is charged through `pay()` against the calling
///             contract's balance.
///         A mock that accepted `msg.value` hid a live revert, so this one
///         rejects it the same way the real contract does.
contract RecordSystemContract is ISubscriptionService, IPayable {
    struct Sub {
        uint256 chainId;
        address contractAddr;
        uint256 topic0;
        uint256 topic1;
        uint256 topic2;
        uint256 topic3;
        address subscriber;
    }

    struct CallbackRequest {
        uint256 chainId;
        address recipient;
        uint64 gasLimit;
        bytes payload;
        uint256 feeCharged;
    }

    struct CallbackConfiguration_V_1_0 {
        uint256 chainId;
        address recipient;
        uint64 gasLimit;
        bytes payload;
    }

    enum CallbackVersion {
        V_1_0
    }

    /// @notice lREACT wei charged per unit of callback gas limit. Same rate the
    ///         deployed system billed on Lasna (16,361,900,000), rounded up.
    uint256 public constant FEE_PER_GAS = 16_362_000_000;

    Sub[] public subscriptions;
    CallbackRequest[] public callbackRequests;

    /// @notice Unpaid callback fees owed by a reactive contract. The real system
    ///         tracks this and settles it through `pay()`.
    mapping(address => uint256) public debt;

    receive() external payable {}

    /// @dev Called by the system after `react()` returns, exactly as the
    ///      deployed contract does. Collects the amount from the payer's
    ///      balance; reverts if the payer cannot cover it.
    /// @dev Called by the system after `react()` returns, exactly as the
    ///      deployed contract does: it pulls the booked fee from the payer's
    ///      balance. Tests invoke it right after a successful dispatch.
    function collectFee(address payer, uint256 amount_) external payable {
        require(msg.value >= amount_, "fee shortfall");
        require(debt[payer] >= amount_, "overpayment");
        debt[payer] -= amount_;
        callbacksBilled += amount_;
    }

    function pay(uint256 amount_) external payable {
        require(msg.value >= amount_, "payment shortfall");
        require(debt[msg.sender] >= amount_, "overpayment");
        debt[msg.sender] -= amount_;
        callbacksBilled += amount_;
    }

    uint256 public callbacksBilled;

    function subscribe(
        uint256 chainId,
        address contractAddr,
        uint256 topic0,
        uint256 topic1,
        uint256 topic2,
        uint256 topic3
    ) external {
        subscriptions.push(Sub(chainId, contractAddr, topic0, topic1, topic2, topic3, msg.sender));
    }

    function unsubscribe(
        uint256 chainId,
        address contractAddr,
        uint256 topic0,
        uint256 topic1,
        uint256 topic2,
        uint256 topic3
    ) external {
        uint256 len = subscriptions.length;
        for (uint256 i = 0; i < len; i++) {
            Sub storage s = subscriptions[i];
            if (
                s.subscriber == msg.sender && s.chainId == chainId && s.contractAddr == contractAddr
                    && s.topic0 == topic0 && s.topic1 == topic1 && s.topic2 == topic2 && s.topic3 == topic3
            ) {
                s = subscriptions[len - 1];
                subscriptions.pop();
                return;
            }
        }
    }

    function requestCallback(CallbackVersion, bytes memory) external {}

    /// @dev Mirrors the deployed contract: value on the request is rejected
    ///      outright, and the fee is recorded as debt on the caller to be
    ///      settled by `pay()`.
    function requestCallbackV_1_0(CallbackConfiguration_V_1_0 memory config) external payable {
        require(msg.value == 0, "value not accepted");
        uint256 fee = uint256(config.gasLimit) * _rateOf(msg.sender);
        debt[msg.sender] += fee;
        callbackRequests.push(
            CallbackRequest(config.chainId, config.recipient, config.gasLimit, config.payload, fee)
        );
    }

    /// @dev The system bills each reactive contract at the rate it advertises,
    ///      so a retuned gate is charged the retuned rate.
    function _rateOf(address payer) internal view returns (uint256) {
        (bool ok, bytes memory data) = payer.staticcall(abi.encodeWithSignature("callbackFeePerGas()"));
        if (ok && data.length == 32) return abi.decode(data, (uint256));
        return FEE_PER_GAS;
    }

    // ---- test helpers ----

    function subscriptionCount() external view returns (uint256) {
        return subscriptions.length;
    }

    function callbackRequestCount() external view returns (uint256) {
        return callbackRequests.length;
    }

    function lastCallbackPayload() external view returns (bytes memory) {
        return callbackRequests[callbackRequests.length - 1].payload;
    }

    function lastCallbackValue() external view returns (uint64 gasLimit, uint256 feeCharged) {
        CallbackRequest storage r = callbackRequests[callbackRequests.length - 1];
        return (r.gasLimit, r.feeCharged);
    }

    function totalFeesPaid() external view returns (uint256 total) {
        for (uint256 i = 0; i < callbackRequests.length; i++) total += callbackRequests[i].feeCharged;
    }
}
