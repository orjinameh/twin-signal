// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script } from "forge-std/Script.sol";
import { PriceBeacon } from "../contracts/PriceBeacon.sol";
import { PoolBeacon } from "../contracts/PoolBeacon.sol";
import { PositionVault } from "../contracts/PositionVault.sol";

/// @title replay-false-wick
/// @notice A03 False-Wick Replay Lab (callable independently of the UI flag).
/// @dev    Deterministic single-origin false-wick then dual-origin rescue using the
///         existing controlled emitters. Step 1 (origin A alone) produces NO callback;
///         step 2 (origin B agreeing inside the window) produces ONE RescueExecuted.
///         Fallback if chain unavailable: use the clearly-labeled recorded artifact
///         app/data/replay-fixture.json ("recorded testnet replay, not live").
contract ReplayFalseWick is Script {
    bytes32 constant ASSET = keccak256("ETH");

    function run() external {
        address priceBeaconAddr = vm.envAddress("PRICE_BEACON_ADDRESS");
        address poolBeaconAddr = vm.envAddress("POOL_BEACON_ADDRESS");
        address vaultAddr = vm.envAddress("POSITION_VAULT_ADDRESS");
        uint256 positionId = vm.envOr("POSITION_ID", uint256(1));
        uint256 wickPrice = vm.envOr("WICK_PRICE", uint256(0.9e18));

        PriceBeacon priceBeacon = PriceBeacon(priceBeaconAddr);
        PoolBeacon poolBeacon = PoolBeacon(poolBeaconAddr);
        PositionVault vault = PositionVault(vaultAddr);
        uint256 collateral = vault.collateralOf(positionId);
        uint256 debt = vault.debtOf(positionId);

        vm.startBroadcast();

        // ---- step 1: single-origin false wick on origin A only -> no callback ----
        priceBeacon.setPrice(ASSET, wickPrice);
        priceBeacon.emitPrice(ASSET, positionId, wickPrice, collateral, debt, true);

        // (operator pauses here to show 1/2 NO ACTION on the dashboard; no callback)

        // ---- step 2: origin B agrees inside window -> one authenticated callback ----
        poolBeacon.emitPoolDanger(ASSET, positionId, wickPrice, true, 100, 90);

        vm.stopBroadcast();
    }
}
