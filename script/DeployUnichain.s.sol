// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Script, console2} from "forge-std/Script.sol";
import {PoolBeacon} from "../contracts/PoolBeacon.sol";

/// @notice Deploy origin-B emitter on Unichain Sepolia (1301).
contract DeployUnichain is Script {
    function run() external returns (PoolBeacon pool) {
        vm.startBroadcast();
        pool = new PoolBeacon();
        vm.stopBroadcast();
        console2.log("PoolBeacon", address(pool));
    }
}
