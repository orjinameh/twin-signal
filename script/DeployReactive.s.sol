// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Script, console2} from "forge-std/Script.sol";
import {DualOriginGate} from "../contracts/DualOriginGate.sol";

/// @notice Deploy the reactive contract on Reactive Lasna (5318007).
/// @dev    Requires PriceBeacon (Base), PoolBeacon (Unichain), RescueGate (Base) already live.
///         After this, call RescueGate.setReactiveContract(<this contract address>) on Base Sepolia.
///         Fund the reactive contract with lREACT (send lREACT to it) so it is not in debt.
/// Run: forge script script/DeployReactive.s.sol --rpc-url $LASNA_RPC_URL --broadcast --private-key $REACTIVE_KEY
contract DeployReactive is Script {
    uint256 constant ORIGIN_A_CHAIN = 84532;
    uint256 constant ORIGIN_B_CHAIN = 1301;
    uint256 constant DEST_CHAIN = 84532;

    function run() external returns (DualOriginGate gate) {
        address originA = vm.envAddress("PRICE_BEACON_ADDRESS");
        address originB = vm.envAddress("POOL_BEACON_ADDRESS");
        address destination = vm.envAddress("RESCUE_GATE_ADDRESS");
        uint256 window = vm.envOr("FRESHNESS_WINDOW", uint256(3));
        uint256 repayCap = vm.envOr("REPAY_CAP", uint256(5e18));
        uint256 targetHF = vm.envOr("TARGET_HF", uint256(1.2e18));
        uint64 gasLimit = uint64(vm.envOr("CALLBACK_GAS_LIMIT", uint256(1_000_000)));

        vm.startBroadcast();
        gate = new DualOriginGate(
            originA,
            originB,
            destination,
            ORIGIN_A_CHAIN,
            ORIGIN_B_CHAIN,
            DEST_CHAIN,
            window,
            repayCap,
            targetHF,
            gasLimit
        );
        vm.stopBroadcast();
        console2.log("DualOriginGate", address(gate));
    }
}
