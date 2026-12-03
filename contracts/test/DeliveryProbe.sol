// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {AbstractReactive} from "@reactive/src/base/AbstractReactive.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";

/// @title DeliveryProbe
/// @notice Diagnostic-only subscriber. It subscribes to a single origin emitter and
///         records every delivery, so we can tell whether the platform delivers a
///         given emitter into Lasna at all, independent of the gate's logic.
/// @dev    Not part of the product. Deployed once to isolate why a PoolBeacon's
///         PoolDanger events never reach the gate.
contract DeliveryProbe is AbstractReactive {
    uint256 public constant POOL_DANGER_TOPIC0 =
        uint256(keccak256("PoolDanger(bytes32,uint256,uint256,uint256,bool)"));

    uint256 public deliveries;
    uint256 public lastChainId;
    address public lastEmitter;

    event ProbeDelivery(uint256 chainId, address emitter, uint256 count);

    constructor(uint256 chainId_, address emitter_) {
        SYSTEM.subscribe(chainId_, emitter_, POOL_DANGER_TOPIC0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
    }

    function react(IReactive.LogRecord calldata log) external override onlySystem {
        deliveries += 1;
        lastChainId = log.chainId;
        lastEmitter = log.contractAddress;
        emit ProbeDelivery(log.chainId, log.contractAddress, deliveries);
    }
}
