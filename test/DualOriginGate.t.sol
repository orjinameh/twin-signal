// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {DualOriginGate} from "../contracts/DualOriginGate.sol";
import {MockSystemContract} from "../contracts/test/MockSystemContract.sol";

contract DualOriginGateTest is Test {
    address payable constant SYSTEM_ADDR = payable(0x8888888888888888888888888888888888888888);
    uint256 constant ORIGIN_A_CHAIN = 84532; // Base Sepolia
    uint256 constant ORIGIN_B_CHAIN = 1301; // Unichain Sepolia
    uint256 constant DEST_CHAIN = 84532;

    bytes32 constant PRICE_TOPIC0 = keccak256("PriceUpdated(bytes32,uint256,uint256,uint256,uint256,uint256,bool)");
    bytes32 constant POOL_TOPIC0 = keccak256("PoolDanger(bytes32,uint256,uint256,uint256,bool)");
    bytes4 constant RESCUE_SELECTOR = bytes4(keccak256("rescue(address,uint256,uint256,uint256,uint256)"));
    uint256 constant REACTIVE_IGNORE = 0xa65f96fc951c35ead38878e0f0b7a3c744a6f5ccc1476b313353ce31712313ad;

    address originA = address(0xA);
    address originB = address(0xB);
    address destination = address(0xD);
    bytes32 asset = keccak256("ETH");
    uint256 positionId = 1;

    MockSystemContract sys;
    DualOriginGate gate;

    uint256 constant WINDOW = 3;
    uint256 constant CAP = 5e18;
    uint256 constant TARGET = 1.2e18;

    function setUp() public {
        vm.warp(1_000_000);
        MockSystemContract impl = new MockSystemContract();
        vm.etch(SYSTEM_ADDR, address(impl).code);
        sys = MockSystemContract(SYSTEM_ADDR);

        gate = new DualOriginGate(
            originA, originB, destination, ORIGIN_A_CHAIN, ORIGIN_B_CHAIN, DEST_CHAIN, WINDOW, CAP, TARGET, 1_000_000
        );
        // Fund the gate so it can pay the dispatch fee on each reaction.
        vm.deal(address(gate), 4 * uint256(gate.callbackGasLimit()) * gate.callbackFeePerGas());
    }

    // ---------- helpers ----------

    function _logA(uint256 ts, bool danger, uint256 price, uint256 collateral, uint256 debt)
        internal
        view
        returns (IReactive.LogRecord memory)
    {
        return IReactive.LogRecord({
            chainId: ORIGIN_A_CHAIN,
            contractAddress: originA,
            topic0: uint256(PRICE_TOPIC0),
            topic1: uint256(asset),
            topic2: positionId,
            topic3: 0,
            data: abi.encode(price, collateral, debt, ts, danger),
            blockNumber: 1,
            opCode: 0,
            blockHash: 0,
            txHash: 1,
            logIndex: 0
        });
    }

    function _logB(uint256 ts, bool danger, uint256 spot) internal view returns (IReactive.LogRecord memory) {
        return IReactive.LogRecord({
            chainId: ORIGIN_B_CHAIN,
            contractAddress: originB,
            topic0: uint256(POOL_TOPIC0),
            topic1: uint256(asset),
            topic2: positionId,
            topic3: 0,
            data: abi.encode(spot, ts, danger),
            blockNumber: 1,
            opCode: 0,
            blockHash: 0,
            txHash: 2,
            logIndex: 0
        });
    }

    function _react(IReactive.LogRecord memory log) internal {
        vm.prank(SYSTEM_ADDR);
        gate.react(log);
    }

    // ---------- subscriptions ----------

    function test_two_native_subscriptions() public view {
        assertEq(sys.subscriptionCount(), 2, "two subscriptions");
        // A
        (uint256 chainId, address contractAddr, uint256 topic0,,,, address subscriber) = sys.subscriptions(0);
        assertEq(chainId, ORIGIN_A_CHAIN);
        assertEq(contractAddr, originA);
        assertEq(topic0, uint256(PRICE_TOPIC0));
        assertEq(subscriber, address(gate));
        // B
        (chainId, contractAddr, topic0,,,, subscriber) = sys.subscriptions(1);
        assertEq(chainId, ORIGIN_B_CHAIN);
        assertEq(contractAddr, originB);
        assertEq(topic0, uint256(POOL_TOPIC0));
        assertEq(subscriber, address(gate));
    }

    // ---------- subscription recovery ----------

    function test_restore_subscriptions_reissues_both() public {
        // Start from a clean slate: drop the constructor's two entries.
        (uint256 c0, address a0, uint256 t0,,,,) = sys.subscriptions(0);
        vm.prank(address(gate));
        sys.unsubscribe(c0, a0, t0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        (uint256 c1, address a1, uint256 t1,,,,) = sys.subscriptions(0);
        vm.prank(address(gate));
        sys.unsubscribe(c1, a1, t1, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        assertEq(sys.subscriptionCount(), 0, "cleared");

        // Non-owner cannot restore.
        vm.prank(address(0xBEEF));
        vm.expectRevert(DualOriginGate.NotOwner.selector);
        gate.restoreSubscriptions();

        // Owner restores: expect the event and both system calls.
        vm.expectEmit(true, true, true, true, address(gate));
        emit DualOriginGate.SubscriptionsRestored(ORIGIN_A_CHAIN, originA, ORIGIN_B_CHAIN, originB);
        gate.restoreSubscriptions();

        assertEq(sys.subscriptionCount(), 2, "both re-subscribed");
        (uint256 chainId, address contractAddr, uint256 topic0,,,, address subscriber) = sys.subscriptions(0);
        assertEq(chainId, ORIGIN_A_CHAIN);
        assertEq(contractAddr, originA);
        assertEq(topic0, uint256(PRICE_TOPIC0));
        assertEq(subscriber, address(gate), "subscriber is the gate itself");
        (chainId, contractAddr, topic0,,,, subscriber) = sys.subscriptions(1);
        assertEq(chainId, ORIGIN_B_CHAIN);
        assertEq(contractAddr, originB);
        assertEq(topic0, uint256(POOL_TOPIC0));
        assertEq(subscriber, address(gate));
    }

    function test_restore_subscriptions_is_idempotent() public {
        // Calling again while active simply registers the filters once more.
        gate.restoreSubscriptions();
        assertEq(sys.subscriptionCount(), 4, "re-registration is harmless");
    }

    function test_restore_does_not_weaken_agreement() public {
        gate.restoreSubscriptions();
        _react(_logA(block.timestamp, true, 0.9e18, 100e18, 80e18));
        assertEq(sys.callbackRequestCount(), 0, "origin A alone still ignored");
        _react(_logB(block.timestamp + 1, true, 0.9e18));
        assertEq(sys.callbackRequestCount(), 1, "agreement still required and granted");
    }

    // ---------- single-origin refusal ----------
    function test_single_origin_A_no_callback() public {
        uint256 t = block.timestamp;
        _react(_logA(t, true, 0.9e18, 100e18, 80e18));
        assertEq(sys.callbackRequestCount(), 0, "no callback on origin A alone");
        (uint256 ts,,,,,, bool filled) = gate.slots(keccak256(abi.encode(asset, positionId)));
        assertTrue(filled, "slot recorded");
        assertEq(ts, t);
    }

    function test_single_origin_B_no_callback() public {
        _react(_logB(block.timestamp, true, 0.9e18));
        assertEq(sys.callbackRequestCount(), 0, "no callback on origin B alone");
    }

    function test_same_origin_twice_no_callback() public {
        uint256 t = block.timestamp;
        _react(_logA(t, true, 0.9e18, 100e18, 80e18));
        _react(_logA(t + 1, true, 0.9e18, 100e18, 80e18)); // same chain + emitter
        assertEq(sys.callbackRequestCount(), 0, "same origin twice cannot agree");
    }

    function test_non_danger_ignored() public {
        uint256 t = block.timestamp;
        _react(_logA(t, false, 0.9e18, 100e18, 80e18)); // not danger
        _react(_logB(t + 1, true, 0.9e18)); // danger B
        assertEq(sys.callbackRequestCount(), 0, "non-danger does not count");
    }

    function test_unknown_event_ignored() public {
        IReactive.LogRecord memory log = _logA(block.timestamp, true, 0.9e18, 100e18, 80e18);
        log.topic0 = uint256(keccak256("SomethingElse()"));
        _react(log);
        assertEq(sys.callbackRequestCount(), 0);
    }

    // ---------- dual-origin agreement ----------

    function test_dual_origin_callback_A_then_B() public {
        uint256 t = block.timestamp;
        _react(_logA(t, true, 0.9e18, 100e18, 80e18));
        _react(_logB(t + 1, true, 0.9e18)); // different chain + emitter, inside window
        assertEq(sys.callbackRequestCount(), 1, "exactly one callback");

        bytes memory payload = sys.lastCallbackPayload();
        (address reactiveArg, uint256 pPos, uint256 pAmount, uint256 pTsA, uint256 pTsB) =
            abi.decode(_stripSelector(payload), (address, uint256, uint256, uint256, uint256));
        assertEq(reactiveArg, address(0), "first arg address placeholder");
        assertEq(pPos, positionId);
        assertEq(pTsA, t, "tsA = origin A ts");
        assertEq(pTsB, t + 1, "tsB = origin B ts");
        // needed: priced=90e18; debtAfter=90e18/1.2=75e18; needed=5e18; cap=5e18 -> 5e18
        assertEq(pAmount, 5e18, "amount = min(needed, cap)");
    }

    function test_dual_origin_callback_B_then_A() public {
        uint256 t = block.timestamp;
        _react(_logB(t, true, 0.9e18));
        _react(_logA(t + 1, true, 0.9e18, 100e18, 80e18));
        assertEq(sys.callbackRequestCount(), 1, "order independent");
    }

    function test_callback_selector() public {
        uint256 t = block.timestamp;
        _react(_logA(t, true, 0.9e18, 100e18, 80e18));
        _react(_logB(t + 1, true, 0.9e18));
        bytes memory payload = sys.lastCallbackPayload();
        bytes4 sel;
        assembly { sel := mload(add(payload, 32)) }
        assertEq(sel, RESCUE_SELECTOR);
    }

    function test_amount_capped() public {
        uint256 t = block.timestamp;
        // big needed -> cap
        _react(_logA(t, true, 0.1e18, 100e18, 200e18)); // priced=10e18, needed huge
        _react(_logB(t + 1, true, 0.1e18));
        bytes memory payload = sys.lastCallbackPayload();
        (,, uint256 pAmount,,) = abi.decode(_stripSelector(payload), (address, uint256, uint256, uint256, uint256));
        assertEq(pAmount, CAP, "amount capped at repayCap");
    }

    // ---------- stale window ----------

    function test_stale_second_origin_no_callback() public {
        uint256 t = block.timestamp;
        _react(_logA(t, true, 0.9e18, 100e18, 80e18));
        vm.warp(t + WINDOW + 1); // second event too late
        _react(_logB(t + WINDOW + 1, true, 0.9e18));
        assertEq(sys.callbackRequestCount(), 0, "no callback outside window");
    }

    function test_within_window_callback() public {
        uint256 t = block.timestamp;
        _react(_logA(t, true, 0.9e18, 100e18, 80e18));
        _react(_logB(t + WINDOW, true, 0.9e18)); // exactly at window edge
        assertEq(sys.callbackRequestCount(), 1, "within window");
    }

    // ---------- auth ----------

    function test_react_only_system() public {
        vm.expectRevert();
        gate.react(_logA(block.timestamp, true, 0.9e18, 100e18, 80e18));
    }

    // ---------- internal ----------

    function _stripSelector(bytes memory payload) internal pure returns (bytes memory out) {
        out = new bytes(payload.length - 4);
        for (uint256 i = 0; i < out.length; i++) out[i] = payload[i + 4];
    }
}
