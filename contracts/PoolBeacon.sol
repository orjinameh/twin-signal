// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title PoolBeacon
/// @notice Controlled, real on-chain AMM-spot emitter on Unichain Sepolia (origin B).
/// @dev    Hackathon testnet emitter producing *real* on-chain logs. It represents
///         "thin AMM spot on a different chain" - a genuinely different failure mode
///         from a lending-oracle report on Base Sepolia. Honest labeling: controlled
///         emitter, not a live Uniswap pool; the two-origin rule does not change.
contract PoolBeacon {
    /// @notice Correlation key + danger report consumed by the Reactive gate.
    /// @param asset Collateral asset identifier (bytes32), must match origin A.
    /// @param positionId Lending position key, must match origin A.
    /// @param spotPrice Observed pool spot price in debt-token units, 1e18 scale.
    /// @param timestamp block.timestamp at emission.
    /// @param danger Whether this origin independently reports danger.
    event PoolDanger(
        bytes32 indexed asset, uint256 indexed positionId, uint256 spotPrice, uint256 timestamp, bool danger
    );

    /// @notice Uniswap-V2-style spot signal, emitted alongside `PoolDanger`
    ///         for explorers; the reactive subscription listens to `PoolDanger`.
    event Sync(uint112 reserve0, uint112 reserve1);

    address public owner;

    /// @dev topic0 for `PoolDanger`.
    bytes32 public constant POOL_DANGER_SIG = keccak256("PoolDanger(bytes32,uint256,uint256,uint256,bool)");

    error NotOwner();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor() {
        owner = msg.sender;
    }

    function transferOwnership(address newOwner) external onlyOwner {
        owner = newOwner;
    }

    /// @notice Emit a real `PoolDanger` log on Unichain Sepolia.
    /// @param reserve0/reserve1 optional pool reserves to also emit `Sync`.
    function emitPoolDanger(
        bytes32 asset,
        uint256 positionId,
        uint256 spotPrice,
        bool danger,
        uint112 reserve0,
        uint112 reserve1
    ) external onlyOwner {
        emit PoolDanger(asset, positionId, spotPrice, block.timestamp, danger);
        emit Sync(reserve0, reserve1);
    }
}
