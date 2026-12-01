// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Script} from "forge-std/Script.sol";
import {PriceBeacon} from "../contracts/PriceBeacon.sol";
import {PoolBeacon} from "../contracts/PoolBeacon.sol";
import {PositionVault} from "../contracts/PositionVault.sol";

/// @notice Fire the two-origin danger sequence with REAL testnet transactions.
/// @dev    Origin A on Base Sepolia + origin B on Unichain Sepolia are separate runs
///         on separate chains (a single script cannot broadcast to two chains).
///         Run origin A on Base, then origin B on Unichain, inside the freshness window.
contract TriggerWickBase is Script {
    bytes32 constant ASSET = keccak256("ETH"); // replace with configured asset key

    function run() external {
        address beaconAddr = vm.envAddress("PRICE_BEACON_ADDRESS");
        address vaultAddr = vm.envAddress("POSITION_VAULT_ADDRESS");
        uint256 positionId = vm.envOr("POSITION_ID", uint256(1));
        uint256 wickPrice = vm.envOr("WICK_PRICE", uint256(0.9e18));
        PriceBeacon beacon = PriceBeacon(beaconAddr);
        PositionVault vault = PositionVault(vaultAddr);
        uint256 collateral = vault.collateralOf(positionId);
        uint256 debt = vault.debtOf(positionId);

        vm.startBroadcast();
        beacon.setPrice(ASSET, wickPrice); // wick down
        beacon.emitPrice(ASSET, positionId, wickPrice, collateral, debt, true); // origin A danger
        vm.stopBroadcast();
    }
}

contract TriggerWickUnichain is Script {
    bytes32 constant ASSET = keccak256("ETH");

    function run() external {
        address poolAddr = vm.envAddress("POOL_BEACON_ADDRESS");
        uint256 positionId = vm.envOr("POSITION_ID", uint256(1));
        uint256 wickSpot = vm.envOr("WICK_PRICE", uint256(0.9e18));
        PoolBeacon pool = PoolBeacon(poolAddr);

        vm.startBroadcast();
        pool.emitPoolDanger(ASSET, positionId, wickSpot, true, 100, 90); // origin B danger
        vm.stopBroadcast();
    }
}
