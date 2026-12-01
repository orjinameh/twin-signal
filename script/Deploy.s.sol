// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title Deploy
/// @notice twin-signal is a multi-chain system; a single script cannot broadcast to
///         three chains. Use the per-chain scripts in order. This file documents order.
/// @dev    Order (verified end to end on 2026-12-01, see docs/ONCHAIN.md):
///   1) Base Sepolia:   forge script script/DeployBase.s.sol --rpc-url $BASE_SEPOLIA_RPC_URL --broadcast --private-key $DEPLOYER_KEY
///      -> PriceBeacon, PositionVault, RescueGate (prints all three)
///   2) Unichain Sepolia: forge script script/DeployUnichain.s.sol --rpc-url $UNICHAIN_SEPOLIA_RPC_URL --broadcast --private-key $DEPLOYER_KEY
///      --priority-gas-price 0.000001gwei --gas-estimate-multiplier 130
///      -> PoolBeacon (Unichain gas is very tight; send a low priority fee)
///   3) Reactive Lasna:   PRICE_BEACON_ADDRESS=.. POOL_BEACON_ADDRESS=.. RESCUE_GATE_ADDRESS=.. \
///      forge script script/DeployReactive.s.sol --rpc-url $LASNA_RPC_URL --broadcast --private-key $REACTIVE_KEY
///      -> DualOriginGate (subscribes to both origins in its constructor)
///   4) Base Sepolia:   cast send $RESCUE_GATE "setReactiveContract(address)" $REACTIVE_CONTRACT_ADDRESS ...
///   5) Lasna:          cast send $REACTIVE_CONTRACT_ADDRESS --value 0.1ether ...   (fund the gate, debt stays 0)
///   6) Base Sepolia:   setPrice, openPosition, fundRescue via cast send (no script covers this step)
///   7) Trigger:        script/TriggerWick.s.sol:TriggerWickBase (origin A), then
///                      script/TriggerWick.s.sol:TriggerWickUnichain (origin B) within FRESHNESS_WINDOW.
///
///   lREACT comes from the Reactive faucet: send Sepolia ETH to
///   0x2afaFD298b23b62760711756088F75B7409f5967 (Base Sepolia) or
///   0x9b9BB25f1A81078C544C829c5EB7822d747Cf434 (Ethereum Sepolia).
///   Rate is 100 lREACT per 1 ETH, max 5 ETH per tx, no minimum.
contract Deploy {}
