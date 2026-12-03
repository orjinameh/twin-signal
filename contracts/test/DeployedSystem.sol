// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {IReactive} from "@reactive/src/interfaces/IReactive.sol";

/// @title DeployedSystem
/// @notice Test-only helper holding the fixture addresses and the two origin
///         log records. `DualOriginGate.react()` is `onlySystem`, so tests
///         impersonate the system contract to drive it exactly as the network
///         does on Lasna.
contract DeployedSystem {
    address public immutable gate;
    address public immutable rescueGate;
    address public immutable vault;
    address public immutable callbackProxy;
    address public immutable originA;
    address public immutable originB;
    uint256 public immutable originAChain;
    uint256 public immutable originBChain;
    uint256 public immutable window;

    bytes32 public constant PRICE_TOPIC0 = keccak256("PriceUpdated(bytes32,uint256,uint256,uint256,uint256,uint256,bool)");
    bytes32 public constant POOL_TOPIC0 = keccak256("PoolDanger(bytes32,uint256,uint256,uint256,bool)");
    bytes32 public constant ASSET = keccak256("ETH");

    constructor(
        address gate_,
        address rescueGate_,
        address vault_,
        address callbackProxy_,
        address originA_,
        address originB_,
        uint256 originAChain_,
        uint256 originBChain_,
        uint256 window_
    ) {
        gate = gate_;
        rescueGate = rescueGate_;
        vault = vault_;
        callbackProxy = callbackProxy_;
        originA = originA_;
        originB = originB_;
        originAChain = originAChain_;
        originBChain = originBChain_;
        window = window_;
    }

    function originARecord(uint256 ts, bool danger, uint256 price, uint256 collateral, uint256 debt, uint256 positionId)
        external
        view
        returns (IReactive.LogRecord memory)
    {
        return IReactive.LogRecord({
            chainId: originAChain,
            contractAddress: originA,
            topic0: uint256(PRICE_TOPIC0),
            topic1: uint256(ASSET),
            topic2: positionId,
            topic3: 0,
            data: abi.encode(price, collateral, debt, ts, danger),
            blockNumber: 1,
            opCode: 0,
            blockHash: 0,
            txHash: 1,
            logIndex: 0
        });
    }

    function originBRecord(uint256 ts, bool danger, uint256 spot, uint256 positionId)
        external
        view
        returns (IReactive.LogRecord memory)
    {
        return IReactive.LogRecord({
            chainId: originBChain,
            contractAddress: originB,
            topic0: uint256(POOL_TOPIC0),
            topic1: uint256(ASSET),
            topic2: positionId,
            topic3: 0,
            data: abi.encode(spot, ts, danger),
            blockNumber: 1,
            opCode: 0,
            blockHash: 0,
            txHash: 2,
            logIndex: 0
        });
    }
}
