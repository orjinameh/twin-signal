// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {DualOriginGate} from "../contracts/DualOriginGate.sol";
import {RescueGate} from "../contracts/RescueGate.sol";
import {RecordSystemContract} from "../contracts/test/RecordSystemContract.sol";
import {ProofHarness} from "../contracts/test/ProofHarness.sol";
import {DeployedSystem} from "../contracts/test/DeployedSystem.sol";
import {CallbackFee} from "../contracts/test/CallbackFee.sol";

/// @notice The callback dispatch fee is paid as `msg.value`, not tracked as
///         debt. The deployed system contract charges the per-gas rate at
///         dispatch and drops a request that cannot cover it; a zero-value
///         dispatch therefore produces no callback at all.
///
///         These tests drive a real two-origin agreement through `react` against
///         `RecordSystemContract`, which enforces the same rate, and assert the
///         exact value the system received.
contract CallbackFeeTest is Test {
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
            ORIGIN_A,
            ORIGIN_B,
            address(rescueGate),
            ORIGIN_A_CHAIN,
            ORIGIN_B_CHAIN,
            DEST_CHAIN,
            WINDOW,
            REPAY_CAP,
            1.2e18,
            CALLBACK_GAS_LIMIT
        );
        rescueGate.setReactiveContract(address(gate));
        vault.setGate(address(rescueGate));

        system = new DeployedSystem(
            address(gate), address(rescueGate), address(vault), PROXY, ORIGIN_A, ORIGIN_B, ORIGIN_A_CHAIN, ORIGIN_B_CHAIN, WINDOW
        );

        posId = vault.open(COLLATERAL, DEBT, 1e18);
        vm.deal(BORROWER, 100 ether);
        vm.prank(BORROWER);
        vault.fund{value: 20e18}(posId);
        vault.setPrice(posId, 0.9e18); // wick so a rescue is needed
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

    /// @dev The gate must send exactly `gasLimit * callbackFeePerGas` as value.
    function test_dispatchSendsExactFee() public {
        CallbackFee.fund(payable(address(gate)), 1);
        uint256 expected = uint256(CALLBACK_GAS_LIMIT) * gate.callbackFeePerGas();
        assertEq(address(gate).balance, expected, "gate funded for exactly one dispatch");

        uint256 t = vm.getBlockTimestamp();
        _react(system.originARecord(t, true, 0.9e18, COLLATERAL, DEBT, posId));
        assertEq(sys.callbackRequestCount(), 0, "one origin must not dispatch");

        _react(system.originBRecord(t + 1, true, 0.9e18, posId));
        assertEq(sys.callbackRequestCount(), 1, "two origins inside the window must dispatch");

        (uint64 gasLimit, uint256 valuePaid) = sys.lastCallbackValue();
        assertEq(gasLimit, CALLBACK_GAS_LIMIT, "gas limit forwarded");
        assertEq(valuePaid, expected, "dispatch paid the exact per-gas fee");
        assertEq(address(gate).balance, 0, "gate spent its whole fee budget on the dispatch");
        assertEq(sys.debt(address(gate)), 0, "no fee left as debt");
    }

    /// @dev A gate funded below the fee cannot dispatch: the low-level call into
    ///      the system reverts, the gate's `require(ok)` surfaces it, and no
    ///      callback request is recorded. This is the deployed failure mode —
    ///      an underpaid dispatch never becomes a delivered callback.
    function test_underfundedDispatchIsRefused() public {
        CallbackFee.fund(payable(address(gate)), 1);
        vm.deal(address(gate), address(gate).balance - 1); // one wei short

        uint256 t = vm.getBlockTimestamp();
        _react(system.originARecord(t, true, 0.9e18, COLLATERAL, DEBT, posId));
        IReactive.LogRecord memory record = system.originBRecord(t + 1, true, 0.9e18, posId);
        if (t + 1 > vm.getBlockTimestamp()) vm.warp(t + 1);
        vm.prank(SYSTEM_ADDR);
        vm.expectRevert(bytes("callback dispatch failed"));
        gate.react(record);

        assertEq(sys.callbackRequestCount(), 0, "underpaid dispatch must not record a callback");
    }

    /// @dev Owner can retune the rate; the dispatch follows the new rate.
    function test_ownerCanRetuneFee() public {
        uint256 newRate = 20_000_000_000;
        gate.setCallbackFeePerGas(newRate);
        assertEq(gate.callbackFeePerGas(), newRate);

        CallbackFee.fund(payable(address(gate)), 1);
        // Refund the difference so the gate holds exactly the new fee.
        uint256 newFee = uint256(CALLBACK_GAS_LIMIT) * newRate;
        vm.deal(address(gate), newFee);

        uint256 t = vm.getBlockTimestamp();
        _react(system.originARecord(t, true, 0.9e18, COLLATERAL, DEBT, posId));
        _react(system.originBRecord(t + 1, true, 0.9e18, posId));

        (, uint256 valuePaid) = sys.lastCallbackValue();
        assertEq(valuePaid, newFee, "dispatch follows the retuned rate");
    }
}
