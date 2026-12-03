// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {DualOriginGate} from "../contracts/DualOriginGate.sol";
import {RescueGate} from "../contracts/RescueGate.sol";
import {RecordSystemContract} from "../contracts/test/RecordSystemContract.sol";
import {ProofHarness} from "../contracts/test/ProofHarness.sol";
import {DeployedSystem} from "../contracts/test/DeployedSystem.sol";

/// @notice End-to-end scenarios for the two-origin rescue path, from raw origin
///         events to a destination state change.
///
///         Fixture (the production pairing): `DualOriginGate` + `RescueGate` over
///         `ProofHarness`, with `RecordSystemContract` standing in for the
///         Reactive network's delivery only. The tests take the exact callback
///         bytes the gate requested and deliver them through the proxy, so the
///         destination is exercised on the same bytes the network would carry.
///
///         Number convention matches `PositionVault` and `InvariantsTest`:
///         collateral/debt in 1e18 units, price as a 1e18 ratio, and every
///         expected amount is derived from the vault's own views.
contract ScenariosTest is Test {
    address payable constant SYSTEM_ADDR = payable(0x8888888888888888888888888888888888888888);
    address constant ORIGIN_A = address(0xAAAA);
    address constant ORIGIN_B = address(0xBBBB);
    uint256 constant ORIGIN_A_CHAIN = 84532;
    uint256 constant ORIGIN_B_CHAIN = 1301;
    uint256 constant DEST_CHAIN = 84532;

    uint256 constant WINDOW = 3;
    uint256 constant REPAY_CAP = 5e18;
    uint256 constant DAILY_CAP = 20e18;
    uint256 constant COOLDOWN = 60;
    uint256 constant CLOCK_SKEW = 30;
    uint64 constant CALLBACK_GAS_LIMIT = 1_000_000;

    address constant PROXY = address(0xCA11);
    address constant BORROWER = address(0xB0B);

    uint256 constant COLLATERAL = 100e18;
    uint256 constant DEBT = 80e18;
    uint256 constant START_PRICE = 1e18;

    RecordSystemContract sys;
    ProofHarness vault;
    RescueGate rescueGate;
    DualOriginGate gate;
    DeployedSystem system;

    uint256 posId;

    function setUp() public {
        vm.warp(1_000_000);
        RecordSystemContract impl = new RecordSystemContract();
        vm.etch(SYSTEM_ADDR, address(impl).code);
        sys = RecordSystemContract(SYSTEM_ADDR);

        vault = new ProofHarness();
        rescueGate = new RescueGate(PROXY, address(0), address(vault), REPAY_CAP, DAILY_CAP, COOLDOWN, WINDOW, CLOCK_SKEW);
        gate = new DualOriginGate(
            ORIGIN_A, ORIGIN_B, address(rescueGate),
            ORIGIN_A_CHAIN, ORIGIN_B_CHAIN, DEST_CHAIN,
            WINDOW, REPAY_CAP, 1.2e18, CALLBACK_GAS_LIMIT
        );
        // The gate pays the callback dispatch fee itself; fund it for the run.
        vm.deal(address(gate), 64 * uint256(CALLBACK_GAS_LIMIT) * gate.callbackFeePerGas());
        rescueGate.setReactiveContract(address(gate));
        vault.setGate(address(rescueGate));

        system = new DeployedSystem(
            address(gate), address(rescueGate), address(vault), PROXY,
            ORIGIN_A, ORIGIN_B, ORIGIN_A_CHAIN, ORIGIN_B_CHAIN, WINDOW
        );

        posId = vault.open(COLLATERAL, DEBT, START_PRICE);
        vm.deal(BORROWER, 100 ether);
        vm.prank(BORROWER);
        vault.fund{value: 20e18}(posId);
    }

    // ---------------------------------------------------------------------
    // helpers
    // ---------------------------------------------------------------------

    function _wick(uint256 price) internal {
        vault.setPrice(posId, price);
    }

    function _a(uint256 ts, bool danger, uint256 price) internal view returns (IReactive.LogRecord memory) {
        return system.originARecord(ts, danger, price, COLLATERAL, DEBT, posId);
    }

    function _b(uint256 ts, bool danger, uint256 spot) internal view returns (IReactive.LogRecord memory) {
        return system.originBRecord(ts, danger, spot, posId);
    }

    function _react(IReactive.LogRecord memory r) internal {
        uint256 ts = _tsOf(r);
        if (ts > vm.getBlockTimestamp()) vm.warp(ts);
        vm.prank(SYSTEM_ADDR);
        gate.react(r);
    }

    function _tsOf(IReactive.LogRecord memory r) internal pure returns (uint256 ts) {
        if (r.topic0 == uint256(keccak256("PriceUpdated(bytes32,uint256,uint256,uint256,uint256,uint256,bool)"))) {
            (,,, ts,) = abi.decode(r.data, (uint256, uint256, uint256, uint256, bool));
        } else {
            (, ts,) = abi.decode(r.data, (uint256, uint256, bool));
        }
    }

    function _deliver() internal returns (bool ok) {
        bytes memory delivered = _injectReactive(sys.lastCallbackPayload(), address(gate));
        vm.prank(PROXY);
        (ok,) = address(rescueGate).call(delivered);
    }

    function _injectReactive(bytes memory payload, address reactive) internal pure returns (bytes memory out) {
        out = new bytes(payload.length);
        for (uint256 i = 0; i < payload.length; i++) out[i] = payload[i];
        bytes20 r = bytes20(reactive);
        for (uint256 i = 0; i < 20; i++) out[16 + i] = r[i];
    }

    function _expectedNeeded(uint256 collateral, uint256 price, uint256 debt) internal pure returns (uint256) {
        if (price == 0) return 0;
        uint256 priced = (collateral * price) / 1e18;
        uint256 debtAfter = (priced * 1e18) / 1.2e18;
        if (debtAfter >= debt) return 0;
        return debt - debtAfter;
    }

    // =====================================================================
    // S1  A single-source wick rescues nothing.
    // =====================================================================
    function test_scenario1_singleSourceWickRescuesNothing() public {
        // Each origin is tested from an empty correlation slot (a fresh position
        // is per-(asset, positionId)), so no leftover record can complete the
        // other origin's work.
        uint256 testA = vault.open(COLLATERAL, DEBT, START_PRICE);
        uint256 testB = vault.open(COLLATERAL, DEBT, START_PRICE);
        vm.startPrank(BORROWER);
        vault.fund{value: 20e18}(testA);
        vault.fund{value: 20e18}(testB);
        vm.stopPrank();
        vault.setPrice(testA, 0.6e18);
        vault.setPrice(testB, 0.6e18);
        uint256 t = block.timestamp;

        for (uint256 i = 0; i < 200; i++) {
            _react(system.originARecord(t + i, true, 0.6e18, COLLATERAL, DEBT, testA));
            assertEq(sys.callbackRequestCount(), 0, "S1: origin A alone produced a callback");
        }
        for (uint256 i = 0; i < 200; i++) {
            _react(system.originBRecord(t + i, true, 0.6e18, testB));
            assertEq(sys.callbackRequestCount(), 0, "S1: origin B alone produced a callback");
        }
        assertEq(vault.debtOf(testA), DEBT, "S1: single-source wick moved debt");
        assertEq(vault.rescueAllowanceOf(testA), 20e18, "S1: single-source wick spent allowance");
        assertEq(vault.debtOf(testB), DEBT, "S1: single-source wick moved debt (B)");
    }

    // =====================================================================
    // S2  Two origins agreeing rescues exactly to target.
    // =====================================================================
    function test_scenario2_twoOriginsWickRescuesExactlyToTarget() public {
        _wick(0.9e18); // needed = 80 - 90/1.2 = 5, equals the cap
        uint256 t = block.timestamp + 1;
        _react(_a(t, true, 0.9e18));
        _react(_b(t, true, 0.9e18));

        assertEq(sys.callbackRequestCount(), 1, "S2: agreement must produce one callback");
        (bool ok) = _deliver();
        assertTrue(ok, "S2: callback must land");

        uint256 needed = _expectedNeeded(COLLATERAL, 0.9e18, DEBT);
        assertEq(vault.debtOf(posId), DEBT - needed, "S2: debt after rescue is not DEBT - needed");
        assertEq(vault.healthFactor(posId), 1.2e18, "S2: HF after rescue is not the target");
        assertEq(vault.rescueAllowanceOf(posId), 20e18 - needed, "S2: allowance delta is not the repay");
    }

    // =====================================================================
    // S3  Replay and redelivery cannot double-repay.
    // =====================================================================
    function test_scenario3_replayedAndRedeliveredCallbacksCannotDoubleRepay() public {
        _wick(0.9e18);
        uint256 t = block.timestamp;
        _react(_a(t, true, 0.9e18));
        _react(_b(t, true, 0.9e18));

        bytes memory delivered = _injectReactive(sys.lastCallbackPayload(), address(gate));
        vm.prank(PROXY);
        (bool ok,) = address(rescueGate).call(delivered);
        assertTrue(ok, "S3: first delivery must land");
        uint256 debt = vault.debtOf(posId);

        // Byte-identical replay, same block.
        vm.prank(PROXY);
        (ok,) = address(rescueGate).call(delivered);
        assertFalse(ok, "S3: byte-identical replay must be rejected");
        assertEq(vault.debtOf(posId), debt, "S3: replay repaid twice");

        // Replay after the cooldown: the evidence is stale.
        vm.warp(block.timestamp + COOLDOWN + 1);
        vm.prank(PROXY);
        (ok,) = address(rescueGate).call(delivered);
        assertFalse(ok, "S3: late replay must be rejected");
        assertEq(vault.debtOf(posId), debt, "S3: late replay repaid twice");
    }

    // =====================================================================
    // S4  A burst of single-source reports never rescues; a genuine pair does.
    // =====================================================================
    function test_scenario4_burstOfSingleSourceReports_neverRescues_thenPairDoes() public {
        _wick(0.6e18);

        // A burst of A-only reports, one per second: one origin refreshing its
        // slot; nothing may fire. Absolute timestamps keep the clock drift-free.
        uint256 base = vm.getBlockTimestamp();
        uint256 start = base + 1;
        for (uint256 i = 0; i < 120; i++) {
            _react(_a(start + i, true, 0.6e18));
            assertEq(sys.callbackRequestCount(), 0, "S4: A burst produced a callback without a second origin");
        }

        // A genuine second origin one second inside the window fires exactly once.
        uint256 pairTs = start + 120;
        _react(_b(pairTs, true, 0.6e18));
        assertEq(sys.callbackRequestCount(), 1, "S4: a genuine pair did not fire");
        (bool ok) = _deliver();
        assertTrue(ok, "S4: the genuine pair's callback must land");
        assertEq(vault.debtOf(posId), DEBT - REPAY_CAP, "S4: deep wick is capped");
    }

    // =====================================================================
    // S5  Stale evidence: two origins four seconds apart (window is 3 s) is
    //     refused at the reactive contract and, independently, at the
    //     destination.
    //
    //     This is a Foundry test for the code path; there is no live transaction
    //     for this scenario.
    // =====================================================================
    function test_scenario5_staleEvidenceOriginsFourSecondsApartIsRefused() public {
        _wick(0.6e18);
        uint256 t = block.timestamp + 1;
        _react(_a(t, true, 0.6e18));
        _react(_b(t + WINDOW + 1, true, 0.6e18)); // 4 s gap
        assertEq(sys.callbackRequestCount(), 0, "S5: reactive contract should refuse a 4 s gap");

        // A correct-looking payload with a 4 s gap is refused at the destination
        // too, so a spoofing reactive sender cannot land it either.
        uint256 tsB = block.timestamp;
        bytes memory call = abi.encodeWithSelector(RescueGate.rescue.selector, address(gate), posId, 5e18, tsB - WINDOW - 1, tsB);
        vm.prank(PROXY);
        (bool landed,) = address(rescueGate).call(call);
        assertFalse(landed, "S5: destination should refuse a gap beyond the window");
        assertEq(vault.debtOf(posId), DEBT, "S5: nothing further repaid");
    }
}
