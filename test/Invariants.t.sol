// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {DualOriginGate} from "../contracts/DualOriginGate.sol";
import {RescueGate} from "../contracts/RescueGate.sol";
import {RecordSystemContract} from "../contracts/test/RecordSystemContract.sol";
import {ProofHarness} from "../contracts/test/ProofHarness.sol";
import {DeployedSystem} from "../contracts/test/DeployedSystem.sol";

/// @notice Named invariants of the two-origin rescue path. Each test name maps to
///         an `INV-*` statement in `docs/INVARIANTS.md`.
///
///         Fixture (the production pairing): `DualOriginGate` + `RescueGate` over
///         `ProofHarness`. `RecordSystemContract` stands in for the Reactive
///         network's delivery only — logging, fee charging and the 0x8888 shape —
///         and the tests deliver the exact callback bytes the gate requested.
///
///         Convention used throughout, matching `PositionVault`:
///           collateral, debt, allowance : 1e18 = one unit
///           price                       : 1e18 = 1.0
///           priced   = collateral * price / 1e18
///           HF       = priced * 1e18 / debt
///           needed   = debt - priced * 1e18 / 1.2e18
///         Expected amounts are derived from the vault's own views, not from
///         hard-coded human numbers.
contract InvariantsTest is Test {
    address payable constant SYSTEM_ADDR = payable(0x8888888888888888888888888888888888888888);
    address constant ORIGIN_A = address(0xAAAA);
    address constant ORIGIN_B = address(0xBBBB);
    uint256 constant ORIGIN_A_CHAIN = 84532; // Base Sepolia
    uint256 constant ORIGIN_B_CHAIN = 1301;  // Unichain Sepolia
    uint256 constant DEST_CHAIN = 84532;

    // Fixture policy, matching the live deployment and the shipped tests.
    uint256 constant WINDOW = 3;
    uint256 constant REPAY_CAP = 5e18;
    uint256 constant DAILY_CAP = 20e18;
    uint256 constant COOLDOWN = 60;
    uint256 constant CLOCK_SKEW = 30;
    uint64 constant CALLBACK_GAS_LIMIT = 1_000_000;

    address constant PROXY = address(0xCA11);
    address constant BORROWER = address(0xB0B);

    // Position shape: 100 collateral, 80 debt, price 1.0 -> HF 1.25.
    uint256 constant COLLATERAL = 100e18;
    uint256 constant DEBT = 80e18;
    uint256 constant START_PRICE = 1e18;

    RecordSystemContract sys;
    ProofHarness vault;
    RescueGate rescueGate;
    DualOriginGate gate;
    DeployedSystem system;

    uint256 honestId;
    uint256 attackedId;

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

        honestId = vault.open(COLLATERAL, DEBT, START_PRICE);
        attackedId = vault.open(COLLATERAL, DEBT, START_PRICE);

        vm.deal(BORROWER, 100 ether);
        vm.prank(BORROWER);
        vault.fund{value: 20e18}(honestId);
        vm.prank(BORROWER);
        vault.fund{value: 20e18}(attackedId);
    }

    // ---------------------------------------------------------------------
    // helpers
    // ---------------------------------------------------------------------

    /// @dev Price moves are applied to the harness before the origin records are
    ///      stamped, mirroring "the price had already moved when the oracle saw it".
    function _wick(uint256 pos, uint256 price) internal {
        vault.setPrice(pos, price);
    }

    function _a(uint256 ts, bool danger, uint256 price, uint256 pos) internal view returns (IReactive.LogRecord memory) {
        return system.originARecord(ts, danger, price, COLLATERAL, DEBT, pos);
    }

    function _b(uint256 ts, bool danger, uint256 spot, uint256 pos) internal view returns (IReactive.LogRecord memory) {
        return system.originBRecord(ts, danger, spot, pos);
    }

    function _react(IReactive.LogRecord memory r) internal {
        // The reactive chain's head advances to the origin's block time; it never
        // moves backwards, so "a stale origin" is expressed by an older record,
        // not by rewinding the clock.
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

    /// @dev Fire A and B at the current second and return the timestamps used.
    function _firePair(uint256 pos, uint256 price) internal returns (uint256 t) {
        t = block.timestamp;
        _react(_a(t, true, price, pos));
        _react(_b(t, true, price, pos));
    }

    /// @dev Wick, then fire A and B: contract-level price already reflects the move.
    function _wickAndAgree(uint256 pos, uint256 price) internal returns (uint256 t) {
        _wick(pos, price);
        t = _firePair(pos, price);
    }

    /// @dev Deliver the callback the gate just requested, through the proxy, with
    ///      the reactive address injected exactly as the system does.
    function _deliverLast() internal returns (bool ok, bytes memory ret) {
        bytes memory delivered = _injectReactive(sys.lastCallbackPayload(), address(gate));
        vm.prank(PROXY);
        (ok, ret) = address(rescueGate).call(delivered);
    }

    function _injectReactive(bytes memory payload, address reactive) internal pure returns (bytes memory out) {
        out = new bytes(payload.length);
        for (uint256 i = 0; i < payload.length; i++) out[i] = payload[i];
        bytes20 r = bytes20(reactive);
        for (uint256 i = 0; i < 20; i++) out[16 + i] = r[i];
    }

    function _decode() internal view returns (uint256 pos, uint256 amount, uint256 tsA, uint256 tsB) {
        bytes memory payload = sys.lastCallbackPayload();
        bytes memory args = new bytes(payload.length - 4);
        for (uint256 i = 0; i < args.length; i++) args[i] = payload[i + 4];
        (pos, amount, tsA, tsB) = abi.decode(_dropAddress(args), (uint256, uint256, uint256, uint256));
    }

    function _dropAddress(bytes memory args) internal pure returns (bytes memory out) {
        out = new bytes(args.length - 32);
        for (uint256 i = 0; i < out.length; i++) out[i] = args[i + 32];
    }

    // Expected values from the contract, not from prose.
    function _expectedNeeded(uint256 collateral, uint256 price, uint256 debt) internal pure returns (uint256) {
        if (price == 0) return 0;
        uint256 priced = (collateral * price) / 1e18;
        uint256 debtAfter = (priced * 1e18) / 1.2e18;
        if (debtAfter >= debt) return 0;
        return debt - debtAfter;
    }

    // =====================================================================
    // INV-1  A single origin, at any age, never causes a callback or a state
    //         change on the destination.
    // =====================================================================

    function test_inv1_singleOriginNeverRescues() public {
        _wick(honestId, 0.6e18); // HF 0.75: deeply liquidatable
        uint256 debtBefore = vault.debtOf(honestId);
        uint256 allowanceBefore = vault.rescueAllowanceOf(honestId);
        uint256 hfBefore = vault.healthFactor(honestId);

        // 1,000 origin-A reports, fresh and stale, one second apart in reactive
        // time; no second origin ever arrives.
        for (uint256 i = 0; i < 1_000; i++) {
            uint256 stamp = block.timestamp - (i % (WINDOW + CLOCK_SKEW + 2));
            _react(_a(stamp, true, 0.6e18, honestId));
            assertEq(sys.callbackRequestCount(), 0, "INV-1: a single origin produced a callback");
        }

        assertEq(vault.debtOf(honestId), debtBefore, "INV-1: debt changed without a second origin");
        assertEq(vault.rescueAllowanceOf(honestId), allowanceBefore, "INV-1: allowance changed without a second origin");
        assertEq(vault.healthFactor(honestId), hfBefore, "INV-1: HF changed without a second origin");
        assertEq(rescueGate.lastRescueAt(honestId), 0, "INV-1: a rescue was recorded");
    }

    function test_inv1_singleOriginNeverRescues_reverseOrder() public {
        _wick(honestId, 0.6e18);
        for (uint256 i = 0; i < 50; i++) {
            _react(_b(block.timestamp - (i % 5), true, 0.6e18, honestId));
            assertEq(sys.callbackRequestCount(), 0, "INV-1: origin B alone produced a callback");
        }
        assertEq(vault.debtOf(honestId), DEBT, "INV-1: debt moved");
    }

    // =====================================================================
    // INV-2  Two origins further apart than the freshness window never rescue.
    // =====================================================================

    function test_inv2_originsBeyondWindowNeverRescue() public {
        _wick(honestId, 0.6e18);

        // Base clock from the fixture; all later timestamps are absolute so no
        // read of a mutated chain clock can drift them.
        uint256 base = vm.getBlockTimestamp();

        // Exactly one second beyond the window: A at t, B at t + WINDOW + 1.
        uint256 t = base + 1;
        _react(_a(t, true, 0.6e18, honestId));
        _react(_b(t + WINDOW + 1, true, 0.6e18, honestId));
        assertEq(sys.callbackRequestCount(), 0, "INV-2: a 4 s gap must be refused (window is 3 s)");

        // Far apart. Fresh position: slots are per (asset, positionId), so a new
        // id starts with an empty correlation slot.
        uint256 farId = vault.open(COLLATERAL, DEBT, START_PRICE);
        vm.prank(BORROWER);
        vault.fund{value: 20e18}(farId);
        vault.setPrice(farId, 0.6e18);
        uint256 far = base + 10_000;
        _react(_a(far + 3_600, true, 0.6e18, farId));
        _react(_b(far, true, 0.6e18, farId));
        assertEq(sys.callbackRequestCount(), 0, "INV-2: origins an hour apart must be refused");

        // Exactly at the window edge still agrees, so the refusals above are
        // about the gap and not about the fixture.
        uint256 edgeId = vault.open(COLLATERAL, DEBT, START_PRICE);
        vm.prank(BORROWER);
        vault.fund{value: 20e18}(edgeId);
        vault.setPrice(edgeId, 0.6e18);
        uint256 w = base + 20_000;
        _react(_a(w, true, 0.6e18, edgeId));
        _react(_b(w + WINDOW, true, 0.6e18, edgeId));
        assertEq(sys.callbackRequestCount(), 1, "INV-2: exactly 3 s apart is inside the window");
    }

    // =====================================================================
    // INV-3  A repay never exceeds min(needed, per-rescue cap, remaining
    //         allowance, remaining daily cap, debt).
    // =====================================================================

    function test_inv3_repayBoundedByNeeded() public {
        // 0.9 wick: needed = 80 - 90/1.2 = 5, exactly the cap. Sanity check only;
        // the next test shrinks needed so the needed bound actually binds.
        _wickAndAgree(honestId, 0.9e18);
        uint256 needed = vault.neededToReachTargetHF(honestId);
        assertEq(needed, _expectedNeeded(COLLATERAL, 0.9e18, DEBT), "INV-3: contract needed matches the formula");

        (bool ok,) = _deliverLast();
        assertTrue(ok, "INV-3: callback should land");
        uint256 paid = DEBT - vault.debtOf(honestId);
        assertEq(paid, REPAY_CAP, "INV-3: repay is the cap when needed equals it");
        assertLe(paid, needed, "INV-3: repay may not exceed needed");
    }

    function test_inv3_repayBoundedByNeededWhenSmallerThanCap() public {
        // 0.95 wick: priced 95, needed = 80 - 95/1.2 = 0.833.., below the cap.
        _wickAndAgree(honestId, 0.95e18);
        uint256 needed = vault.neededToReachTargetHF(honestId);
        assertLt(needed, REPAY_CAP, "fixture: needed is below the cap");
        (bool ok,) = _deliverLast();
        assertTrue(ok);
        assertEq(DEBT - vault.debtOf(honestId), needed, "INV-3: repays exactly needed, never more");
        assertEq(vault.healthFactor(honestId), 1.2e18, "INV-3: needed is what reaches the target");
    }

    function test_inv3_repayBoundedByAllowance() public {
        uint256 id = vault.open(COLLATERAL, DEBT, START_PRICE);
        vm.deal(BORROWER, 1 ether);
        vm.prank(BORROWER);
        vault.fund{value: 0.7e18}(id);
        _wickAndAgree(id, 0.9e18); // needed 5, allowance 0.7
        (bool ok,) = _deliverLast();
        assertTrue(ok);
        assertEq(vault.debtOf(id), DEBT - 0.7e18, "INV-3: repay limited to the remaining allowance");
        assertEq(vault.rescueAllowanceOf(id), 0, "INV-3: allowance fully consumed");
    }

    function test_inv3_repayBoundedByDailyCap() public {
        // A second gate with a 7 daily cap, so the daily budget binds before the
        // per-rescue cap on the second rescue of a day (5 + 5 > 7).
        ProofHarness v2 = new ProofHarness();
        RescueGate g2 = new RescueGate(PROXY, address(0xDEC0DE), address(v2), REPAY_CAP, 7e18, COOLDOWN, WINDOW, CLOCK_SKEW);
        v2.setGate(address(g2));
        uint256 id = v2.open(COLLATERAL, DEBT, START_PRICE);
        vm.deal(BORROWER, 100 ether);
        vm.prank(BORROWER);
        v2.fund{value: 20e18}(id);

        // First rescue: needed 5, pays 5, 2 left in the day.
        v2.setPrice(id, 0.9e18);
        uint256 t = vm.getBlockTimestamp();
        vm.prank(PROXY);
        g2.rescue(address(0xDEC0DE), id, 0, t - 1, t);
        assertEq(v2.debtOf(id), DEBT - 5e18, "INV-3: first rescue spends 5");
        assertEq(g2.dailySpent(id), 5e18, "INV-3: daily spend recorded");

        // Second rescue same day: wick again so needed ~4.17, but only 2 remain
        // in the daily budget, so the rescue pays exactly 2.
        uint256 t2 = t + COOLDOWN + 2;
        vm.warp(t2);
        v2.setPrice(id, 0.83e18);
        vm.prank(PROXY);
        g2.rescue(address(0xDEC0DE), id, 0, t2 - 1, t2);
        assertEq(v2.debtOf(id), DEBT - 7e18, "INV-3: repay limited to the remaining daily budget");
        assertEq(g2.dailySpent(id), 7e18, "INV-3: daily cap exactly consumed");

        // Third rescue same day: nothing left, refused outright.
        uint256 t3 = t2 + COOLDOWN + 2;
        vm.warp(t3);
        v2.setPrice(id, 0.6e18);
        vm.prank(PROXY);
        vm.expectRevert(RescueGate.DailyCapExceeded.selector);
        g2.rescue(address(0xDEC0DE), id, 0, t3 - 1, t3);
        assertEq(v2.debtOf(id), DEBT - 7e18, "INV-3: rescue past the daily budget moved debt");
    }

    function test_inv3_repayNeverExceedsDebt() public {
        // Small position: 100 collateral at price 0.05 against 5 debt.
        uint256 id = vault.open(100e18, 5e18, START_PRICE);
        vm.prank(BORROWER);
        vault.fund{value: 20e18}(id);
        _wick(id, 0.05e18);
        uint256 t = block.timestamp;
        _react(_a(t, true, 0.05e18, id));
        _react(_b(t, true, 0.05e18, id));
        uint256 needed = vault.neededToReachTargetHF(id);
        assertLt(needed, 5e18, "fixture: needed is below the whole debt");
        assertEq(needed, _expectedNeeded(100e18, 0.05e18, 5e18), "INV-3: contract needed matches the formula");
        (bool ok,) = _deliverLast();
        assertTrue(ok);
        assertEq(vault.debtOf(id), 5e18 - needed, "INV-3: paid exactly needed");
        assertEq(vault.rescueAllowanceOf(id), 20e18 - needed, "INV-3: nothing beyond needed was spent");
    }

    // =====================================================================
    // INV-4  A rescue spends only the borrower's pre-funded allowance;
    //         principal is never touched.
    // =====================================================================

    function test_inv4_rescueSpendsOnlyAllowanceNeverPrincipal() public {
        uint256 principalBefore = vault.collateralOf(honestId);
        uint256 allowanceBefore = vault.rescueAllowanceOf(honestId);
        uint256 vaultEthBefore = address(vault).balance;

        _wickAndAgree(honestId, 0.9e18);
        (bool ok,) = _deliverLast();
        assertTrue(ok);

        uint256 spent = allowanceBefore - vault.rescueAllowanceOf(honestId);
        assertEq(spent, 5e18, "INV-4: rescue spent exactly the capped amount");
        assertLe(spent, allowanceBefore, "INV-4: rescue spent outside the allowance");
        assertEq(vault.collateralOf(honestId), principalBefore, "INV-4: collateral principal moved");
        assertEq(address(vault).balance, vaultEthBefore, "INV-4: vault ETH movement means principal was touched");
    }

    function test_inv4_exhaustedAllowanceRejectsFurtherCallbacks() public {
        // Drain the whole allowance over successive rescues, then present a
        // fully fresh, cooldown-clear callback: the gate must refuse rather than
        // reach into anything else.
        uint256 strict = block.timestamp + 1;
        _wick(honestId, 0.55e18); // needed 34.16, cap 5: every rescue pays 5
        while (vault.rescueAllowanceOf(honestId) > 0) {
            vm.warp(strict);
            strict += COOLDOWN + 2;
            uint256 t = block.timestamp;
            _react(_a(t, true, 0.55e18, honestId));
            _react(_b(t, true, 0.55e18, honestId));
            (bool ok,) = _deliverLast();
            assertTrue(ok, "INV-4: rescue inside the funded allowance landed");
        }
        assertEq(vault.rescueAllowanceOf(honestId), 0, "INV-4: allowance drained as expected");
        uint256 debtBefore = vault.debtOf(honestId);

        vm.warp(strict);
        uint256 t4 = block.timestamp;
        _react(_a(t4, true, 0.55e18, honestId));
        _react(_b(t4, true, 0.55e18, honestId));
        bytes memory delivered = _injectReactive(sys.lastCallbackPayload(), address(gate));
        vm.prank(PROXY);
        vm.expectRevert(RescueGate.ZeroAmount.selector);
        address(rescueGate).call(delivered);
        assertEq(vault.debtOf(honestId), debtBefore, "INV-4: nothing was repaid after the allowance was gone");
    }

    // =====================================================================
    // INV-5  A replayed or reordered second callback for the same position is
    //         rejected; redelivery cannot double-repay.
    // =====================================================================

    function test_inv5_identicalCallbackReplayCannotDoubleRepay() public {
        _wickAndAgree(honestId, 0.9e18);
        bytes memory delivered = _injectReactive(sys.lastCallbackPayload(), address(gate));

        vm.prank(PROXY);
        (bool ok,) = address(rescueGate).call(delivered);
        assertTrue(ok, "INV-5: first delivery lands");
        uint256 debtAfterFirst = vault.debtOf(honestId);
        uint256 stampAfterFirst = rescueGate.lastRescueAt(honestId);

        // Byte-identical replay in the same block: cooldown.
        vm.prank(PROXY);
        (ok,) = address(rescueGate).call(delivered);
        assertFalse(ok, "INV-5: a byte-identical replay must be rejected (cooldown)");
        assertEq(vault.debtOf(honestId), debtAfterFirst, "INV-5: replay repaid twice");
        assertEq(rescueGate.lastRescueAt(honestId), stampAfterFirst, "INV-5: replay overwrote the last-rescue stamp");

        // Replay after the cooldown: timestamps are now stale.
        vm.warp(block.timestamp + COOLDOWN + 1);
        vm.prank(PROXY);
        (ok,) = address(rescueGate).call(delivered);
        assertFalse(ok, "INV-5: replay after cooldown must be rejected (stale timestamps)");
        assertEq(vault.debtOf(honestId), debtAfterFirst, "INV-5: late replay repaid twice");
    }

    function test_inv5_reorderedSecondCallbackRejected() public {
        // A second, independently fresh agreement lands inside the cooldown:
        // rejected. After the cooldown the old payload is stale: also rejected.
        _wickAndAgree(honestId, 0.9e18);
        (bool ok,) = _deliverLast();
        assertTrue(ok);
        uint256 debt = vault.debtOf(honestId);

        vm.warp(block.timestamp + 10);
        _wickAndAgree(honestId, 0.85e18);
        bytes memory fresh = _injectReactive(sys.lastCallbackPayload(), address(gate));
        vm.prank(PROXY);
        (ok,) = address(rescueGate).call(fresh);
        assertFalse(ok, "INV-5: a second callback inside the cooldown is rejected");
        assertEq(vault.debtOf(honestId), debt, "INV-5: the reordered callback moved debt");

        vm.warp(block.timestamp + COOLDOWN);
        vm.prank(PROXY);
        (ok,) = address(rescueGate).call(fresh);
        assertFalse(ok, "INV-5: the old payload does not become valid later");
        assertEq(vault.debtOf(honestId), debt, "INV-5: no late second repay");
    }

    // =====================================================================
    // INV-6  Stale or future-dated origin timestamps are rejected at the
    //         destination.
    // =====================================================================

    function _attempt(uint256 pos, uint256 amount, uint256 tsA, uint256 tsB) internal returns (bool ok) {
        bytes memory call = abi.encodeWithSelector(RescueGate.rescue.selector, address(gate), pos, amount, tsA, tsB);
        vm.prank(PROXY);
        (ok,) = address(rescueGate).call(call);
    }

    function test_inv6_futureDatedTimestampRejected() public {
        _wickAndAgree(honestId, 0.9e18);
        (uint256 p, uint256 amt, uint256 tsA, uint256 tsB) = _decode();
        uint256 future = block.timestamp + WINDOW + CLOCK_SKEW + 1;
        assertFalse(_attempt(p, amt, future, tsB), "INV-6: future-dated tsA must be rejected");
        assertFalse(_attempt(p, amt, tsA, future), "INV-6: future-dated tsB must be rejected");
        assertEq(vault.debtOf(honestId), DEBT, "INV-6: nothing repaid");
    }

    function test_inv6_staleTimestampRejected() public {
        _wickAndAgree(honestId, 0.9e18);
        (uint256 p, uint256 amt,, uint256 tsB) = _decode();
        uint256 stale = block.timestamp - (WINDOW + CLOCK_SKEW + 1);
        assertFalse(_attempt(p, amt, stale, tsB), "INV-6: an origin older than window + skew must be rejected");
        assertEq(vault.debtOf(honestId), DEBT, "INV-6: nothing repaid");
    }

    function test_inv6_zeroTimestampRejected() public {
        _wickAndAgree(honestId, 0.9e18);
        (uint256 p, uint256 amt, uint256 tsA,) = _decode();
        assertFalse(_attempt(p, amt, tsA, 0), "INV-6: ts == 0 must be rejected");
        assertEq(vault.debtOf(honestId), DEBT, "INV-6: nothing repaid");
    }

    function test_inv6_originsTooFarApartRejectedAtDestination() public {
        _wickAndAgree(honestId, 0.9e18);
        (uint256 p, uint256 amt,, uint256 tsB) = _decode();
        // Both timestamps are fresh, but the gap is beyond the window: a correct
        // reactive contract cannot produce this, a spoofing one can.
        assertFalse(
            _attempt(p, amt, tsB, tsB + WINDOW + 1),
            "INV-6: a gap beyond the window must be rejected at the destination"
        );
        assertEq(vault.debtOf(honestId), DEBT, "INV-6: nothing repaid");
    }

    // =====================================================================
    // INV-7  The destination cannot be spoofed: only the registered proxy,
    //         carrying our reactive address, can rescue.
    // =====================================================================

    function test_inv7_onlyRegisteredProxyCanRescue() public {
        _wickAndAgree(honestId, 0.9e18);
        (,, uint256 tsA, uint256 tsB) = _decode();

        address[3] memory impostors = [address(0xDEAD), address(sys), address(gate)];
        for (uint256 i = 0; i < impostors.length; i++) {
            vm.prank(impostors[i]);
            vm.expectRevert(RescueGate.NotCallbackProxy.selector);
            rescueGate.rescue(address(gate), honestId, 5e18, tsA, tsB);
        }
        assertEq(vault.debtOf(honestId), DEBT, "INV-7: an impostor rescued");

        vm.prank(PROXY);
        vm.expectRevert(RescueGate.BadReactiveSender.selector);
        rescueGate.rescue(address(0xBADBAD), honestId, 5e18, tsA, tsB);

        vm.prank(PROXY);
        vm.expectRevert(RescueGate.BadReactiveSender.selector);
        rescueGate.rescue(address(0), honestId, 5e18, tsA, tsB);

        // Genuine delivery still succeeds, proving the refusals are the checks.
        vm.prank(PROXY);
        rescueGate.rescue(address(gate), honestId, 5e18, tsA, tsB);
        assertEq(vault.debtOf(honestId), DEBT - 5e18, "INV-7: genuine delivery still works");
    }

    function test_inv7_reactiveContractNotReactableByStranger() public {
        IReactive.LogRecord memory r = _a(block.timestamp, true, 0.6e18, honestId);
        vm.prank(address(0xDEAD));
        vm.expectRevert(abi.encodeWithSignature("NotAuthorized(address,address)", address(0xDEAD), SYSTEM_ADDR));
        gate.react(r);
        assertEq(sys.callbackRequestCount(), 0, "INV-7: a stranger drove the reactive contract");
    }

    // =====================================================================
    // INV-8  A rescue never pushes HF above the target by over-repaying; debt
    //         and allowance accounting stay consistent.
    // =====================================================================

    function test_inv8_rescueLandsExactlyOnTargetNeverAbove() public {
        _wick(honestId, 0.9e18);
        uint256 hfBefore = vault.healthFactor(honestId); // 1.125
        uint256 debtBefore = vault.debtOf(honestId);
        uint256 allowanceBefore = vault.rescueAllowanceOf(honestId);
        uint256 needed = vault.neededToReachTargetHF(honestId); // 5

        uint256 t = block.timestamp;
        _react(_a(t, true, 0.9e18, honestId));
        _react(_b(t, true, 0.9e18, honestId));
        uint256 executedAt = block.timestamp;

        vm.expectEmit(true, true, true, true, address(rescueGate));
        emit RescueGate.RescueExecuted(honestId, 5e18, hfBefore, 1.2e18, t, t, executedAt, uint256(uint160(address(gate))));
        (bool ok,) = _deliverLast();
        assertTrue(ok);

        assertEq(vault.healthFactor(honestId), 1.2e18, "INV-8: HF after rescue is not the target");
        assertLe(vault.healthFactor(honestId), 1.2e18, "INV-8: HF was pushed above the target (over-repay)");
        uint256 paid = debtBefore - vault.debtOf(honestId);
        assertEq(paid, needed, "INV-8: paid exactly needed to reach the target");
        assertEq(allowanceBefore - vault.rescueAllowanceOf(honestId), paid, "INV-8: debt and allowance deltas agree");
    }

    function test_inv8_wickTooDeepStillNeverOvershoots() public {
        // Needed 26.67 with a cap of 5: the rescue improves HF but must not claim
        // the target and must not pay more than the cap.
        _wickAndAgree(honestId, 0.6e18);
        uint256 hfBefore = vault.healthFactor(honestId);
        (bool ok,) = _deliverLast();
        assertTrue(ok);
        uint256 hfAfter = vault.healthFactor(honestId);
        assertGt(hfAfter, hfBefore, "INV-8: deep wick rescue made no progress");
        assertLt(hfAfter, 1.2e18, "INV-8: deep wick claimed to reach target");
        assertEq(DEBT - vault.debtOf(honestId), REPAY_CAP, "INV-8: paid something other than the cap");
    }

    function test_inv8_healthyPositionIsNotRescued() public {
        // HF 1.25 > target: needed == 0 and the destination refuses to spend.
        assertEq(vault.neededToReachTargetHF(honestId), 0, "fixture: healthy position needs nothing");
        _wickAndAgree(honestId, START_PRICE);
        bytes memory delivered = _injectReactive(sys.lastCallbackPayload(), address(gate));
        vm.prank(PROXY);
        vm.expectRevert(RescueGate.ZeroAmount.selector);
        address(rescueGate).call(delivered);
        assertEq(vault.rescueAllowanceOf(honestId), 20e18, "INV-8: a healthy position was charged");
        assertEq(vault.debtOf(honestId), DEBT, "INV-8: a healthy position's debt moved");
    }
}
