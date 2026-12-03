// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Script, console2} from "forge-std/Script.sol";
import {PositionVault} from "../contracts/PositionVault.sol";
import {RescueGate} from "../contracts/RescueGate.sol";

/// @notice Deploy a fresh PositionVault + RescueGate on Base Sepolia, bound to the
///         existing PriceBeacon. Use when the reactive gate is replaced and the
///         destination stack has to follow (RescueGate.refresh is one-shot bound
///         to its reactive contract and the vault binds its RescueGate once).
///
/// Run:
///   PRICE_BEACON_ADDRESS=0x401a…7645 \
///   forge script script/DeployDestFresh.s.sol --rpc-url $BASE_SEPOLIA_RPC_URL \
///     --broadcast --private-key $DEPLOYER_KEY
///
/// The RescueGate is constructed with reactiveContract = address(0); call
/// `setReactiveContract(<new DualOriginGate>)` after the Lasna deploy.
contract DeployDestFresh is Script {
    address constant CALLBACK_PROXY_BASE_SEPOLIA = 0x476F44b11F5C942c58f4c8E3d0300E5710743585;

    function run() external {
        address beacon = vm.envAddress("PRICE_BEACON_ADDRESS");
        uint256 repayCap = vm.envOr("REPAY_CAP", uint256(5e18));
        uint256 dailyCap = vm.envOr("DAILY_CAP", uint256(20e18));
        uint256 cooldown = vm.envOr("COOLDOWN", uint256(60));
        uint256 window = vm.envOr("FRESHNESS_WINDOW", uint256(5));
        uint256 skew = vm.envOr("CLOCK_SKEW", uint256(30));

        vm.startBroadcast();
        PositionVault vault = new PositionVault(beacon);
        RescueGate gate = new RescueGate(
            CALLBACK_PROXY_BASE_SEPOLIA, address(0), address(vault), repayCap, dailyCap, cooldown, window, skew
        );
        vault.setRescueGate(address(gate));
        vm.stopBroadcast();

        require(gate.callbackProxy() == CALLBACK_PROXY_BASE_SEPOLIA, "proxy mismatch");
        require(address(gate.vault()) == address(vault), "vault mismatch");

        console2.log("PositionVault", address(vault));
        console2.log("RescueGate", address(gate));
    }
}
