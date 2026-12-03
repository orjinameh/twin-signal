// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {DualOriginGate} from "../contracts/DualOriginGate.sol";
import {RescueGate} from "../contracts/RescueGate.sol";
import {RecordSystemContract} from "../contracts/test/RecordSystemContract.sol";
import {ProofHarness} from "../contracts/test/ProofHarness.sol";
import {DeployedSystem} from "../contracts/test/DeployedSystem.sol";

/// @notice Callback dispatch must be sent with **zero** value. The deployed
///         system contract rejects value on `requestCallbackV_1_0` and bills the
///         per-gas fee against the reactive contract's balance instead.
///
///         These tests drive a real two-origin agreement through `react` against
///         `RecordSystemContract`, which models that behaviour, and assert that
///         the dispatch carries no value and leaves exactly the expected fee due.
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

    function _fee() internal view returns (uint256) {
        return uint256(CALLBACK_GAS_LIMIT) * gate.callbackFeePerGas();
    }

    /// @dev The dispatch carries no value and the system books the exact fee.
    function test_dispatchSendsNoValueAndBooksFee() public {
        uint256 t = vm.getBlockTimestamp();
        _react(system.originARecord(t, true, 0.9e18, COLLATERAL, DEBT, posId));
        assertEq(sys.callbackRequestCount(), 0, "one origin must not dispatch");

        _react(system.originBRecord(t + 1, true, 0.9e18, posId));
        assertEq(sys.callbackRequestCount(), 1, "two origins inside the window must dispatch");

        (uint64 gasLimit, uint256 feeBooked) = sys.lastCallbackValue();
        assertEq(gasLimit, CALLBACK_GAS_LIMIT, "gas limit forwarded");
        assertEq(feeBooked, _fee(), "system books the exact per-gas fee");
        assertEq(sys.debt(address(gate)), _fee(), "fee is owed by the gate, not prepaid");
    }

    /// @dev A gate that cannot cover the booked fee fails to settle, which is the
    ///      real reason a dispatch never becomes a delivered callback.
    function test_gateMustHoldFeeToSettle() public {
        uint256 t = vm.getBlockTimestamp();
        _react(system.originARecord(t, true, 0.9e18, COLLATERAL, DEBT, posId));
        _react(system.originBRecord(t + 1, true, 0.9e18, posId));

        uint256 fee = _fee();
        vm.deal(address(this), fee);
        sys.collectFee{value: fee}(address(gate), fee);
        assertEq(sys.debt(address(gate)), 0, "fee settled from real balance");
        assertEq(sys.callbacksBilled(), fee, "system received exactly the fee");

        // An empty gate cannot settle the next one.
        vm.deal(address(this), fee);
        vm.expectRevert(bytes("fee shortfall"));
        sys.collectFee{value: fee - 1}(address(gate), fee);
    }

    /// @dev Sending value on the request is rejected outright. This is the bug
    ///      that made every live dispatch revert.
    function test_requestWithValueReverts() public {
        RecordSystemContract.CallbackConfiguration_V_1_0 memory cfg = RecordSystemContract.CallbackConfiguration_V_1_0({
            chainId: DEST_CHAIN,
            recipient: address(rescueGate),
            gasLimit: CALLBACK_GAS_LIMIT,
            payload: ""
        });
        vm.deal(address(this), 1 ether);
        vm.expectRevert(bytes("value not accepted"));
        sys.requestCallbackV_1_0{value: 1}(cfg);
    }

    /// @dev Owner can retune the rate; the booked fee follows the new rate.
    function test_ownerCanRetuneFee() public {
        uint256 newRate = 20_000_000_000;
        gate.setCallbackFeePerGas(newRate);
        assertEq(gate.callbackFeePerGas(), newRate);

        uint256 t = vm.getBlockTimestamp();
        _react(system.originARecord(t, true, 0.9e18, COLLATERAL, DEBT, posId));
        _react(system.originBRecord(t + 1, true, 0.9e18, posId));

        (, uint256 feeBooked) = sys.lastCallbackValue();
        assertEq(feeBooked, uint256(CALLBACK_GAS_LIMIT) * newRate, "dispatch follows the retuned rate");
    }
}
