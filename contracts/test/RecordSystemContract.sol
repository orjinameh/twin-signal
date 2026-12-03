// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";
import {ISubscriptionService} from "@reactive/src/interfaces/ISubscriptionService.sol";
import {IPayable} from "@reactive/src/interfaces/IPayable.sol";

/// @title RecordSystemContract
/// @notice Test-only stand-in for the Reactive system contract, etched at
///         0x8888... on a local chain. It records subscriptions and callback
///         requests and performs no delivery. Foundry tests only.
///
/// @dev    The callback fee is charged outside the reactive contract's own call
///         path, so the mock does not model it here. It records the request and
///         the tests deliver the recorded bytes.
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
        uint256 feePaid;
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

    /// @notice lREACT wei charged per unit of callback gas limit. Same value the gate
    ///         pays, which is rounded up from the measured Lasna rate of 16,361,900,000.
    uint256 public constant FEE_PER_GAS = 16_362_000_000;

    Sub[] public subscriptions;
    CallbackRequest[] public callbackRequests;

    function debt(address) external pure returns (uint256) {
        return 0;
    }

    receive() external payable {}

    function pay(uint256) external {}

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

    function requestCallbackV_1_0(CallbackConfiguration_V_1_0 memory config) external payable {
        require(
            msg.value >= uint256(config.gasLimit) * FEE_PER_GAS,
            "callback fee not paid"
        );
        callbackRequests.push(
            CallbackRequest(config.chainId, config.recipient, config.gasLimit, config.payload, msg.value)
        );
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

    function lastCallbackValue() external view returns (uint64 gasLimit, uint256 feePaid) {
        CallbackRequest storage r = callbackRequests[callbackRequests.length - 1];
        return (r.gasLimit, r.feePaid);
    }

    function totalFeesPaid() external view returns (uint256 total) {
        for (uint256 i = 0; i < callbackRequests.length; i++) total += callbackRequests[i].feePaid;
    }
}
