// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Script} from "forge-std/Script.sol";
import {PriceBeacon} from "../contracts/PriceBeacon.sol";
import {PoolBeacon} from "../contracts/PoolBeacon.sol";
import {PositionVault} from "../contracts/PositionVault.sol";

/// @notice Fire the two-origin danger sequence with REAL testnet transactions.
/// @dev    One forge invocation broadcasts to one chain. Origin A lives on Base
///         Sepolia and origin B on Unichain Sepolia, so this file has one contract
///         per chain and you run them one after the other, within
///         FRESHNESS_WINDOW seconds (default 3):
///
///           forge script script/TriggerWick.s.sol:TriggerWickBase \
///             --rpc-url $BASE_SEPOLIA_RPC_URL --broadcast --private-key $DEPLOYER_KEY
///           forge script script/TriggerWick.s.sol:TriggerWickUnichain \
///             --rpc-url $UNICHAIN_SEPOLIA_RPC_URL --broadcast --private-key $DEPLOYER_KEY
///
///         Run TriggerWickBase alone for the negative case: the gate records 1/2 and
///         requests no callback. Then run both back to back for the 2/2 rescue.
contract TriggerWickBase is Script {
    bytes32 constant ASSET = keccak256("ETH");

    function run() external {
        address beaconAddr = vm.envAddress("PRICE_BEACON_ADDRESS");
        address vaultAddr = vm.envAddress("POSITION_VAULT_ADDRESS");
        uint256 positionId = vm.envOr("POSITION_ID", uint256(1));
        uint256 wickPrice = vm.envOr("WICK_PRICE", uint256(0.6e18));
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
        uint256 wickSpot = vm.envOr("WICK_PRICE", uint256(0.6e18));
        PoolBeacon pool = PoolBeacon(poolAddr);

        vm.startBroadcast();
        pool.emitPoolDanger(ASSET, positionId, wickSpot, true, 100, 60); // origin B danger
        vm.stopBroadcast();
    }
}
