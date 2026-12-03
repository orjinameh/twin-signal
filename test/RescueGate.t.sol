// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {PriceBeacon} from "../contracts/PriceBeacon.sol";
import {PoolBeacon} from "../contracts/PoolBeacon.sol";
import {PositionVault} from "../contracts/PositionVault.sol";
import {RescueGate} from "../contracts/RescueGate.sol";
import {DualOriginGate} from "../contracts/DualOriginGate.sol";
import {MockSystemContract} from "../contracts/test/MockSystemContract.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";

/// @notice Full-loop test on one local chain: real contracts, real events,
///         real callback target. MockSystemContract stands in ONLY for the
///         Reactive network delivery itself; all twin-signal logic is real.
contract RescueGateTest is Test {
    address payable constant SYSTEM_ADDR = payable(0x8888888888888888888888888888888888888888);
    uint256 constant ORIGIN_A_CHAIN = 84532;
    uint256 constant ORIGIN_B_CHAIN = 1301;
    uint256 constant DEST_CHAIN = 84532;
    uint256 constant WINDOW = 3;

    bytes32 constant PRICE_TOPIC0 = keccak256("PriceUpdated(bytes32,uint256,uint256,uint256,uint256,uint256,bool)");
    bytes32 constant POOL_TOPIC0 = keccak256("PoolDanger(bytes32,uint256,uint256,uint256,bool)");

    bytes32 asset = keccak256("ETH");
    address proxy = address(0xCA11);
    address borrower = address(0xB0B);

    MockSystemContract sys;
    PriceBeacon priceBeacon;
    PoolBeacon poolBeacon;
    PositionVault vault;
    RescueGate rescueGate;
    DualOriginGate gate;

    uint256 positionId;
    uint256 constant REPAY_CAP = 5e18;
    uint256 constant DAILY_CAP = 20e18;
    uint256 constant COOLDOWN = 60;

    function setUp() public {
        vm.warp(1_000_000);
        MockSystemContract impl = new MockSystemContract();
        vm.etch(SYSTEM_ADDR, address(impl).code);
        sys = MockSystemContract(SYSTEM_ADDR);

        priceBeacon = new PriceBeacon();
        poolBeacon = new PoolBeacon();
        vault = new PositionVault(address(priceBeacon));

        // price = 1.0 initially
        priceBeacon.setPrice(asset, 1e18);

        // rescue gate (reactiveContract wired after reactive deploy)
        rescueGate = new RescueGate(proxy, address(0), address(vault), REPAY_CAP, DAILY_CAP, COOLDOWN, WINDOW, 30);
        vault.setRescueGate(address(rescueGate));

        // reactive gate (destination = rescueGate on Base Sepolia)
        gate = new DualOriginGate(
            address(priceBeacon),
            address(poolBeacon),
            address(rescueGate),
            ORIGIN_A_CHAIN,
            ORIGIN_B_CHAIN,
            DEST_CHAIN,
            WINDOW,
            REPAY_CAP,
            1.2e18,
            1_000_000
        );
        vm.deal(address(gate), 8 * uint256(gate.callbackGasLimit()) * gate.callbackFeePerGas());
        rescueGate.setReactiveContract(address(gate));

        // open a real position: 100 ETH collateral, 80 debt, price 1.0 -> HF 1.25
        vm.deal(borrower, 200 ether);
        vm.prank(borrower);
        positionId = vault.openPosition{value: 100e18}(asset, 80e18);
        vm.prank(borrower);
        vault.fundRescue{value: 20e18}(positionId);
    }

    // ---------- position math ----------

    function test_position_math() public view {
        assertEq(vault.collateralOf(positionId), 100e18);
        assertEq(vault.debtOf(positionId), 80e18);
        assertEq(vault.healthFactor(positionId), 1.25e18); // 100*1/80
        assertFalse(vault.liquidatable(positionId));
    }

    function test_wick_makes_liquidatable() public {
        priceBeacon.setPrice(asset, 0.9e18); // wick down
        // priced=90e18; HF=90/80=1.125
        assertEq(vault.healthFactor(positionId), 1.125e18);
        assertTrue(vault.healthFactor(positionId) < 1.2e18, "below target");
    }

    function test_needed_to_reach_target() public {
        priceBeacon.setPrice(asset, 0.9e18);
        // priced=90e18; debtAfter=90/1.2=75; needed=5
        assertEq(vault.neededToReachTargetHF(positionId), 5e18);
    }

    // ---------- full reactive loop ----------

    function _warpFireDualOrigin() internal returns (uint256 tsA, uint256 tsB) {
        priceBeacon.setPrice(asset, 0.9e18); // wick
        tsA = block.timestamp;
        // origin A real event + real log read-back
        priceBeacon.emitPrice(asset, positionId, 0.9e18, 100e18, 80e18, true);
        // origin B real event (different chain in prod; here direct react on Lasna)
        tsB = block.timestamp + 1;
        vm.warp(tsB);
        // drive reactive react() with records matching what Reactive would deliver
        vm.prank(SYSTEM_ADDR);
        gate.react(
            IReactive.LogRecord({
                chainId: ORIGIN_A_CHAIN,
                contractAddress: address(priceBeacon),
                topic0: uint256(PRICE_TOPIC0),
                topic1: uint256(asset),
                topic2: positionId,
                topic3: 0,
                data: abi.encode(uint256(0.9e18), uint256(100e18), uint256(80e18), tsA, true),
                blockNumber: 1,
                opCode: 0,
                blockHash: 0,
                txHash: 1,
                logIndex: 0
            })
        );
        vm.prank(SYSTEM_ADDR);
        gate.react(
            IReactive.LogRecord({
                chainId: ORIGIN_B_CHAIN,
                contractAddress: address(poolBeacon),
                topic0: uint256(POOL_TOPIC0),
                topic1: uint256(asset),
                topic2: positionId,
                topic3: 0,
                data: abi.encode(uint256(0.9e18), tsB, true),
                blockNumber: 1,
                opCode: 0,
                blockHash: 0,
                txHash: 2,
                logIndex: 0
            })
        );
    }

    function test_single_origin_refusal_no_rescue() public {
        priceBeacon.setPrice(asset, 0.9e18);
        uint256 hfBefore = vault.healthFactor(positionId);
        // only origin A
        vm.prank(SYSTEM_ADDR);
        gate.react(
            IReactive.LogRecord({
                chainId: ORIGIN_A_CHAIN,
                contractAddress: address(priceBeacon),
                topic0: uint256(PRICE_TOPIC0),
                topic1: uint256(asset),
                topic2: positionId,
                topic3: 0,
                data: abi.encode(uint256(0.9e18), uint256(100e18), uint256(80e18), block.timestamp, true),
                blockNumber: 1,
                opCode: 0,
                blockHash: 0,
                txHash: 1,
                logIndex: 0
            })
        );
        assertEq(sys.callbackRequestCount(), 0, "1/2 no callback");
        assertEq(vault.healthFactor(positionId), hfBefore, "HF unchanged");
    }

    function test_full_loop_rescue() public {
        (uint256 tsA, uint256 tsB) = _warpFireDualOrigin();
        assertEq(sys.callbackRequestCount(), 1, "one authenticated callback requested");

        // capture request, deliver it like the callback proxy would
        bytes memory payload = sys.lastCallbackPayload();
        uint256 debtBefore = vault.debtOf(positionId);
        uint256 hfBeforeWick = vault.healthFactor(positionId); // wicked, pre-rescue
        // deliver callback as proxy; inject reactive address into first arg slot
        bytes memory delivered = _injectReactive(payload, address(gate));
        vm.prank(proxy);
        (bool ok,) = address(rescueGate).call(delivered);
        assertTrue(ok, "callback delivery ok");

        uint256 debtAfter = vault.debtOf(positionId);
        assertEq(debtBefore - debtAfter, 5e18, "debt reduced by min(needed,cap)=5e18");
        uint256 hfAfter = vault.healthFactor(positionId);
        assertGt(hfAfter, hfBeforeWick, "HF improved");
        assertGe(hfAfter, 1.2e18, "HF lifted above target");
        // allowance spent
        assertEq(vault.rescueAllowanceOf(positionId), 15e18);
        tsA;
        tsB;
    }

    function test_callback_auth_wrong_proxy() public {
        (, bytes memory payload) = _dualOriginPayload();
        bytes memory delivered = _injectReactive(payload, address(gate));
        vm.prank(address(0xDEAD)); // not proxy
        (bool ok,) = address(rescueGate).call(delivered);
        assertFalse(ok, "non-proxy rejected");
    }

    function test_callback_auth_wrong_reactive() public {
        (, bytes memory payload) = _dualOriginPayload();
        bytes memory delivered = _injectReactive(payload, address(0xBAD)); // wrong RVM sender
        vm.prank(proxy);
        (bool ok,) = address(rescueGate).call(delivered);
        assertFalse(ok, "wrong reactive sender rejected");
    }

    function test_callback_stale_timestamp_rejected() public {
        (, bytes memory payload) = _dualOriginPayload();
        bytes memory delivered = _injectReactive(payload, address(gate));
        vm.warp(block.timestamp + WINDOW + 100); // advance far past freshness
        vm.prank(proxy);
        (bool ok,) = address(rescueGate).call(delivered);
        assertFalse(ok, "stale timestamps rejected");
    }

    function test_cooldown() public {
        // first rescue
        (uint256 tsA, uint256 tsB) = _warpFireDualOrigin();
        bytes memory payload = sys.lastCallbackPayload();
        vm.prank(proxy);
        (bool ok1,) = address(rescueGate).call(_injectReactive(payload, address(gate)));
        assertTrue(ok1);
        tsA;
        tsB;

        // second rescue immediately after, within cooldown -> revert
        // re-fire dual origin for a fresh callback
        uint256 t = block.timestamp + 1;
        vm.warp(t);
        vm.prank(SYSTEM_ADDR);
        gate.react(
            IReactive.LogRecord({
                chainId: ORIGIN_A_CHAIN,
                contractAddress: address(priceBeacon),
                topic0: uint256(PRICE_TOPIC0),
                topic1: uint256(asset),
                topic2: positionId,
                topic3: 0,
                data: abi.encode(uint256(0.9e18), uint256(100e18), uint256(75e18), t, true),
                blockNumber: 2,
                opCode: 0,
                blockHash: 0,
                txHash: 3,
                logIndex: 0
            })
        );
        vm.prank(SYSTEM_ADDR);
        gate.react(
            IReactive.LogRecord({
                chainId: ORIGIN_B_CHAIN,
                contractAddress: address(poolBeacon),
                topic0: uint256(POOL_TOPIC0),
                topic1: uint256(asset),
                topic2: positionId,
                topic3: 0,
                data: abi.encode(uint256(0.9e18), t, true),
                blockNumber: 2,
                opCode: 0,
                blockHash: 0,
                txHash: 4,
                logIndex: 0
            })
        );
        bytes memory payload2 = sys.lastCallbackPayload();
        vm.prank(proxy);
        (bool ok2,) = address(rescueGate).call(_injectReactive(payload2, address(gate)));
        assertFalse(ok2, "cooldown blocks immediate second rescue");
    }

    // ---------- internal ----------

    function _dualOriginPayload() internal returns (uint256, bytes memory) {
        (uint256 tsA, uint256 tsB) = _warpFireDualOrigin();
        tsA;
        tsB;
        return (0, sys.lastCallbackPayload());
    }

    /// @dev Replace first 160 bits of arg after selector with `reactive`.
    function _injectReactive(bytes memory payload, address reactive) internal pure returns (bytes memory out) {
        out = new bytes(payload.length);
        for (uint256 i = 0; i < payload.length; i++) out[i] = payload[i];
        // selector is 4 bytes; first arg occupies bytes [4..36); its last 20 bytes are [16..36)
        bytes20 r = bytes20(reactive);
        for (uint256 i = 0; i < 20; i++) out[16 + i] = r[i];
    }
}
