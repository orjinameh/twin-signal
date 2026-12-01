// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Script} from "forge-std/Script.sol";
import {PoolBeacon} from "../contracts/PoolBeacon.sol";

/// @notice Deploy origin-B emitter on Unichain Sepolia (1301).
contract DeployUnichain is Script {
    function run() external returns (PoolBeacon pool) {
        vm.startBroadcast();
        pool = new PoolBeacon();
        vm.stopBroadcast();
    }
}
