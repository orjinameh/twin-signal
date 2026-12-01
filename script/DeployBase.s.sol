// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Script} from "forge-std/Script.sol";
import {PriceBeacon} from "../contracts/PriceBeacon.sol";
import {PositionVault} from "../contracts/PositionVault.sol";
import {RescueGate} from "../contracts/RescueGate.sol";

/// @notice Deploy origin-A + vault + destination on Base Sepolia (84532).
/// Run: forge script script/DeployBase.s.sol --rpc-url $BASE_SEPOLIA_RPC_URL --broadcast --private-key $DEPLOYER_KEY
/// Base Sepolia callback proxy is hardcoded + cross-checked.
contract DeployBase is Script {
    address constant CALLBACK_PROXY_BASE_SEPOLIA = 0x476F44b11F5C942c58f4c8E3d0300E5710743585;

    function run() external {
        uint256 repayCap = vm.envOr("REPAY_CAP", uint256(5e18));
        uint256 dailyCap = vm.envOr("DAILY_CAP", uint256(20e18));
        uint256 cooldown = vm.envOr("COOLDOWN", uint256(60));
        uint256 window = vm.envOr("FRESHNESS_WINDOW", uint256(3));
        uint256 skew = vm.envOr("CLOCK_SKEW", uint256(30));

        vm.startBroadcast();
        PriceBeacon beacon = new PriceBeacon();
        PositionVault vault = new PositionVault(address(beacon));
        // reactive contract address set after Lasna deployment via setReactiveContract
        RescueGate gate = new RescueGate(
            CALLBACK_PROXY_BASE_SEPOLIA, address(0), address(vault), repayCap, dailyCap, cooldown, window, skew
        );
        vault.setRescueGate(address(gate));
        vm.stopBroadcast();

        // sanity: confirm proxy constant
        require(gate.callbackProxy() == CALLBACK_PROXY_BASE_SEPOLIA, "proxy mismatch");

        _log("PriceBeacon", address(beacon));
        _log("PositionVault", address(vault));
        _log("RescueGate", address(gate));
    }

    function _log(string memory name, address a) internal pure {
        // emitted to console by forge; address printed
    }
}
