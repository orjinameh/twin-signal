// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title Deploy
/// @notice twin-signal is a multi-chain system; a single script cannot broadcast to
///         three chains. Use the per-chain scripts in order. This file documents order.
/// @dev    Order:
///   1) Base Sepolia:   forge script script/DeployBase.s.sol --rpc-url $BASE_SEPOLIA_RPC_URL --broadcast ...
///      -> PriceBeacon, PositionVault, RescueGate
///   2) Unichain Sepolia: forge script script/DeployUnichain.s.sol --rpc-url $UNICHAIN_SEPOLIA_RPC_URL --broadcast ...
///      -> PoolBeacon
///   3) Reactive Lasna:   forge script script/DeployReactive.s.sol --rpc-url $LASNA_RPC_URL --broadcast ...
///      (env PRICE_BEACON_ADDRESS, POOL_BEACON_ADDRESS, RESCUE_GATE_ADDRESS) -> DualOriginGate (auto subscribe)
///   4) Base Sepolia:   cast send $RESCUE_GATE "setReactiveContract(address)" $REACTIVE_ADDRESS ...
///   5) Fund DualOriginGate with lREACT; fund RescueGate flow; open a position + fund rescue.
///   Trigger: script/TriggerWick.s.sol (origin A on Base, then origin B on Unichain, inside window).
contract Deploy {}
