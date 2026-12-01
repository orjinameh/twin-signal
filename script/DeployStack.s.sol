// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Script, console2} from "forge-std/Script.sol";
import {PositionVault} from "../contracts/PositionVault.sol";
import {RescueGate} from "../contracts/RescueGate.sol";

/// @notice Rebuild the destination stack on Base Sepolia (84532) against the
///         already-deployed PriceBeacon, and leave the vault wired to a fresh
///         RescueGate.
/// @dev    The previous vault and gate cannot be reused: `PositionVault.rescueGate`
///         is one-shot and `RescueGate.reactiveContract` is bound at construction,
///         so a new reactive contract forces a new gate and vault. The origin
///         beacons are unchanged and are passed in by address.
///
/// Run:
///   PRICE_BEACON_ADDRESS=0x... forge script script/DeployStack.s.sol \
///     --rpc-url $BASE_SEPOLIA_RPC_URL --broadcast --private-key $DEPLOYER_KEY
///
/// Then wire on Lasna with DeployReactive.s.sol using the printed RESCUE_GATE,
/// and finally call RescueGate.setReactiveContract(<new gate>).
contract DeployStack is Script {
    address constant CALLBACK_PROXY_BASE_SEPOLIA = 0x476F44b11F5C942c58f4c8E3d0300E5710743585;

    function run() external {
        address beaconAddr = vm.envAddress("PRICE_BEACON_ADDRESS");
        uint256 repayCap = vm.envOr("REPAY_CAP", uint256(5e18));
        uint256 dailyCap = vm.envOr("DAILY_CAP", uint256(20e18));
        uint256 cooldown = vm.envOr("COOLDOWN", uint256(60));
        uint256 window = vm.envOr("FRESHNESS_WINDOW", uint256(3));
        uint256 skew = vm.envOr("CLOCK_SKEW", uint256(30));

        vm.startBroadcast();
        PositionVault vault = new PositionVault(beaconAddr);
        // reactive contract address is set once the Lasna deployment exists
        RescueGate gate = new RescueGate(
            CALLBACK_PROXY_BASE_SEPOLIA, address(0), address(vault), repayCap, dailyCap, cooldown, window, skew
        );
        vault.setRescueGate(address(gate));
        vm.stopBroadcast();

        require(address(vault.priceBeacon()) == beaconAddr, "beacon mismatch");
        require(gate.callbackProxy() == CALLBACK_PROXY_BASE_SEPOLIA, "proxy mismatch");
        require(address(vault.rescueGate()) == address(gate), "vault gate mismatch");

        console2.log("PositionVault", address(vault));
        console2.log("RescueGate", address(gate));
    }
}
