// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {DualOriginGate} from "../contracts/DualOriginGate.sol";
import {RescueGate} from "../contracts/RescueGate.sol";
import {RecordSystemContract} from "../contracts/test/RecordSystemContract.sol";
import {ProofHarness} from "../contracts/test/ProofHarness.sol";
import {DeployedSystem} from "../contracts/test/DeployedSystem.sol";

/// @notice Naive-lender control. The same wick is run twice against the same
///         `RescueGate`:
///           - without a two-origin admission test (a naive integration accepting
///             whatever the callback proxy delivers), the single-origin wick
///             succeeds: the victim's allowance is spent;
///           - with `DualOriginGate` in front, the same wick produces no
///             callback, so the destination is never asked;
///           - then a genuine second origin rescues the victim, proving the gate
///             is not merely "refuse everything".
///
///         Number convention matches `ProofHarness` and `PositionVault`:
///         collateral/debt in 1e18 units, price as a 1e18 ratio.
contract NaiveLenderControlTest is Test {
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

        posId = vault.open(COLLATERAL, DEBT, 1e18);
        vm.deal(BORROWER, 100 ether);
        vm.prank(BORROWER);
        vault.fund{value: 20e18}(posId);
    }

    function _aFor(uint256 id, uint256 ts, bool danger, uint256 price) internal view returns (IReactive.LogRecord memory) {
        return system.originARecord(ts, danger, price, COLLATERAL, DEBT, id);
    }

    function _bFor(uint256 id, uint256 ts, bool danger, uint256 spot) internal view returns (IReactive.LogRecord memory) {
        return system.originBRecord(ts, danger, spot, id);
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

    // =====================================================================
    // Arm A: no gate. The naive lender accepts a single-origin callback.
    // Arm B: the gate refuses that callback. Then a real pair rescues.
    // =====================================================================
    function test_attackSucceedsWithoutGate_andIsBlockedWithGate() public {
        // --- Arm A: no two-origin test, the callback is taken as delivered ---
        vault.setPrice(posId, 0.6e18);
        uint256 t = block.timestamp;
        uint256 allowanceBefore = vault.rescueAllowanceOf(posId);
        vm.prank(PROXY);
        rescueGate.rescue(address(gate), posId, REPAY_CAP, t, t);
        uint256 spentNaive = allowanceBefore - vault.rescueAllowanceOf(posId);
        assertEq(spentNaive, REPAY_CAP, "NAIVE CONTROL: without the gate the single-origin wick spends the allowance");

        // --- Arm B: the gate is in front, the same single-origin wick ---
        // A fresh victim so both arms start from the same state.
        uint256 victim = vault.open(COLLATERAL, DEBT, 1e18);
        vm.prank(BORROWER);
        vault.fund{value: 20e18}(victim);
        vault.setPrice(victim, 0.6e18);
        uint256 beforeB = vault.rescueAllowanceOf(victim);
        _react(_aFor(victim, block.timestamp + 1, true, 0.6e18));
        assertEq(sys.callbackRequestCount(), 0, "NAIVE CONTROL: with the gate the single-origin wick must not produce a callback");
        assertEq(vault.rescueAllowanceOf(victim), beforeB, "NAIVE CONTROL: with the gate the allowance must be untouched");
        assertEq(vault.debtOf(victim), DEBT, "NAIVE CONTROL: with the gate debt must be untouched");

        // --- Then a genuine pair rescues the victim, so the gate is not "refuse everything" ---
        uint256 t2 = block.timestamp + 1;
        _react(_aFor(victim, t2, true, 0.6e18));
        _react(_bFor(victim, t2, true, 0.6e18));
        assertEq(sys.callbackRequestCount(), 1, "NAIVE CONTROL: a genuine pair must fire");
        bytes memory delivered = _injectReactive(sys.lastCallbackPayload(), address(gate));
        vm.prank(PROXY);
        (bool ok,) = address(rescueGate).call(delivered);
        assertTrue(ok, "NAIVE CONTROL: the genuine pair's callback must land");
        assertEq(vault.debtOf(victim), DEBT - REPAY_CAP, "NAIVE CONTROL: the rescue repays the cap");
    }

    // =====================================================================
    // A different single-origin attack shape is blocked too: origin B alone
    // does not complete agreement.
    // =====================================================================
    function test_attackWithBOnly_blocked() public {
        vault.setPrice(posId, 0.6e18);
        uint256 before = vault.rescueAllowanceOf(posId);
        for (uint256 i = 0; i < 20; i++) {
            _react(_bFor(posId, block.timestamp - (i % WINDOW), true, 0.6e18));
            assertEq(sys.callbackRequestCount(), 0, "NAIVE CONTROL: B alone must not produce a callback");
        }
        assertEq(vault.rescueAllowanceOf(posId), before, "NAIVE CONTROL: B alone must not spend the allowance");
        assertEq(vault.debtOf(posId), DEBT, "NAIVE CONTROL: B alone must not change debt");
    }

    function _injectReactive(bytes memory payload, address reactive) internal pure returns (bytes memory out) {
        out = new bytes(payload.length);
        for (uint256 i = 0; i < payload.length; i++) out[i] = payload[i];
        bytes20 r = bytes20(reactive);
        for (uint256 i = 0; i < 20; i++) out[16 + i] = r[i];
    }
}
