// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {AbstractReactive} from "@reactive/src/base/AbstractReactive.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";

/// @notice Diagnostic-only: subscribes to a PriceBeacon PriceUpdated emitter and counts deliveries.
contract PriceProbe is AbstractReactive {
    uint256 public constant PRICE_UPDATED_TOPIC0 =
        uint256(keccak256("PriceUpdated(bytes32,uint256,uint256,uint256,uint256,uint256,bool)"));

    uint256 public deliveries;
    uint256 public lastChainId;
    address public lastEmitter;

    event ProbeDelivery(uint256 chainId, address emitter, uint256 count);

    constructor(uint256 chainId_, address emitter_) {
        SYSTEM.subscribe(chainId_, emitter_, PRICE_UPDATED_TOPIC0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
    }

    function react(IReactive.LogRecord calldata log) external override onlySystem {
        deliveries += 1;
        lastChainId = log.chainId;
        lastEmitter = log.contractAddress;
        emit ProbeDelivery(log.chainId, log.contractAddress, deliveries);
    }
}
