// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {ISubscriptionService} from "@reactive/src/interfaces/ISubscriptionService.sol";
import {IPayable} from "@reactive/src/interfaces/IPayable.sol";

/// @title MockSystemContract
/// @notice Test-only stand-in etched at 0x8888... on a local chain.
///         Records subscriptions + callback requests; performs NO real delivery.
///         Used by Foundry tests; never deployed. On Lasna the REAL system
///         contract at 0x8888... provides subscription matching + callback delivery.
contract MockSystemContract is ISubscriptionService, IPayable {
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

    Sub[] public subscriptions;
    CallbackRequest[] public callbackRequests;

    // IPayable
    function debt(address) external pure returns (uint256) {
        return 0;
    }

    receive() external payable {}

    // IPayer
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

    /// @dev Declared payable because the gate now pays the dispatch fee as
    ///      `msg.value`; the deployed system contract charges it there and drops
    ///      a request that cannot cover it.
    uint256 public constant FEE_PER_GAS = 16_362_000_000;

    function requestCallbackV_1_0(CallbackConfiguration_V_1_0 memory config) external payable {
        // The deployed system rejects value on the request and bills the fee
        // against the caller's balance instead. Model that exactly.
        require(msg.value == 0, "value not accepted");
        callbackRequests.push(CallbackRequest(config.chainId, config.recipient, config.gasLimit, config.payload));
    }

    function requestCallback(CallbackVersion, bytes memory) external {}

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
}
