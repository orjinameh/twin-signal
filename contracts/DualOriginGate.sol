// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {AbstractReactive} from "@reactive/src/base/AbstractReactive.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";

/// @title DualOriginGate
/// @notice Reactive contract on Reactive Lasna (5318007). THE SIGNATURE MECHANISM.
/// @dev    Subscribes natively to TWO independent origin chains:
///           A) Base Sepolia `PriceBeacon.PriceUpdated` (origin-A oracle report)
///           B) Unichain Sepolia `PoolBeacon.PoolDanger` (origin-B AMM-spot report)
///         A rescue callback is requested ONLY when both report danger for the
///         same `(asset, positionId)` key from a DIFFERENT chain AND a DIFFERENT
///         emitter inside a `freshnessWindow`. First event records one origin and
///         requests NOTHING. One noisy / manipulated source cannot spend the
///         borrower's capped rescue allowance. Two-origin agreement IS the
///         authorization - not a UI decoration.
///
///         Note on timestamps: `IReactive.LogRecord` carries no block timestamp,
///         so freshness is taken from the `timestamp` field each origin event
///         emits (block.timestamp at emission on its own chain).
contract DualOriginGate is AbstractReactive {
    uint256 internal constant WAD = 1e18;

    // ---- chains ----
    uint256 public immutable originAChain; // Base Sepolia 84532
    uint256 public immutable originBChain; // Unichain Sepolia 1301
    uint256 public immutable destChain; // Base Sepolia 84532

    address public immutable originA; // PriceBeacon on Base Sepolia
    address public immutable originB; // PoolBeacon on Unichain Sepolia
    address public immutable destination; // RescueGate on Base Sepolia

    // ---- event topics ----
    uint256 public constant PRICE_UPDATED_TOPIC0 =
        uint256(keccak256("PriceUpdated(bytes32,uint256,uint256,uint256,uint256,uint256,bool)"));
    uint256 public constant POOL_DANGER_TOPIC0 = uint256(keccak256("PoolDanger(bytes32,uint256,uint256,uint256,bool)"));

    // ---- callback ----
    bytes4 public constant RESCUE_SELECTOR = bytes4(keccak256("rescue(address,uint256,uint256,uint256,uint256)"));
    uint64 public immutable callbackGasLimit;

    /// @notice lREACT wei charged per unit of callback gas when dispatching. The deployed
    ///         system contract takes this as `msg.value` on the dispatch call.
    ///
    ///         Measured on Lasna (`cast run` of reaction 0xab2c6566…, gasLimit 1,000,000):
    ///         `SYSTEM.pay()` billed 0.0163619 lREACT = 16,361,900,000,000,000 wei, i.e.
    ///         16,361,900,000 wei per gas. Rounded UP to 16,362,000,000 so the dispatch can
    ///         never underpay when the platform's rate drifts up slightly. The overpay is
    ///         ~0.00005 lREACT per callback at the measured rate.
    uint256 public callbackFeePerGas = 16_362_000_000;

    // ---- policy ----
    uint256 public freshnessWindow; // seconds; start 3s, tunable
    uint256 public constant CLOCK_SKEW = 30; // tolerance for cross-chain clock drift + processing
    uint256 public immutable repayCap; // per-rescue cap, 1e18
    uint256 public immutable targetHealthFactor; // 1e18; lift HF above target
    address public owner;

    /// @notice One fresh correlation slot per (asset, positionId).
    struct Slot {
        uint256 ts; // origin block.timestamp at emission
        uint256 price; // origin-A price (1e18); set for origin A
        uint256 collateral; // origin-A collateral (1e18); set for origin A
        uint256 debt; // origin-A debt (1e18); set for origin A
        uint256 chainId; // origin chain id
        address emitter; // origin contract
        bool filled;
    }

    mapping(bytes32 => Slot) public slots;

    event OriginRecorded(
        bytes32 indexed key,
        bytes32 indexed asset,
        uint256 indexed positionId,
        uint256 chainId,
        address emitter,
        uint256 ts,
        uint8 count
    );
    event AgreementReached(
        bytes32 indexed key,
        bytes32 indexed asset,
        uint256 indexed positionId,
        uint256 chainIdA,
        uint256 chainIdB,
        uint256 tsA,
        uint256 tsB,
        uint256 repayAmount
    );
    event CallbackRequested(
        bytes32 indexed key, uint256 indexed positionId, uint256 destChain, address destination, uint256 repayAmount
    );
    event SingleOriginIgnored(bytes32 indexed key, uint256 chainId, address emitter);
    event FreshnessWindowSet(uint256 windowSeconds);
    /// @notice Emitted each time the owner (re)establishes the two origin subscriptions.
    event SubscriptionsRestored(uint256 originAChain, address originA, uint256 originBChain, address originB);

    error NotOwner();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(
        address originA_,
        address originB_,
        address destination_,
        uint256 originAChain_,
        uint256 originBChain_,
        uint256 destChain_,
        uint256 freshnessWindow_,
        uint256 repayCap_,
        uint256 targetHealthFactor_,
        uint64 callbackGasLimit_
    ) {
        originA = originA_;
        originB = originB_;
        destination = destination_;
        originAChain = originAChain_;
        originBChain = originBChain_;
        destChain = destChain_;
        freshnessWindow = freshnessWindow_;
        repayCap = repayCap_;
        targetHealthFactor = targetHealthFactor_;
        callbackGasLimit = callbackGasLimit_;
        owner = msg.sender;

        // ---- native multi-origin subscriptions via Reactive system contract ----
        _subscribeBothOrigins();
    }

    /// @dev Single place that registers both origin filters. Called from the
    ///      constructor and from `restoreSubscriptions()`, so a subscription that
    ///      goes inactive on the Reactive side can be re-established without a
    ///      redeploy. `subscribe` always registers `msg.sender`, so it must be
    ///      the gate itself that calls it.
    function _subscribeBothOrigins() internal {
        SYSTEM.subscribe(
            originAChain, originA, PRICE_UPDATED_TOPIC0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE
        );
        SYSTEM.subscribe(originBChain, originB, POOL_DANGER_TOPIC0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        emit SubscriptionsRestored(originAChain, originA, originBChain, originB);
    }

    /// @notice Re-register both origin filters with the Reactive system contract.
    /// @dev    Recovery path for a subscription that became inactive on the
    ///         Reactive side. Idempotent: registering again is harmless if the
    ///         filters are already active. Owner-only; touches no matching logic.
    function restoreSubscriptions() external onlyOwner {
        _subscribeBothOrigins();
    }

    function setFreshnessWindow(uint256 windowSeconds) external onlyOwner {
        freshnessWindow = windowSeconds;
        emit FreshnessWindowSet(windowSeconds);
    }

    /// @notice Adjust the per-gas callback dispatch fee. Owner-only, so a future fee
    ///         change on the system contract does not require redeploying this gate.
    function setCallbackFeePerGas(uint256 feePerGas) external onlyOwner {
        callbackFeePerGas = feePerGas;
    }

    /// @inheritdoc IReactive
    function react(LogRecord calldata log) external override onlySystem {
        bool isA = (log.chainId == originAChain && log.contractAddress == originA && log.topic0 == PRICE_UPDATED_TOPIC0);
        bool isB = (log.chainId == originBChain && log.contractAddress == originB && log.topic0 == POOL_DANGER_TOPIC0);
        if (!isA && !isB) return; // ignore everything else

        // ---- extract correlation key + fields ----
        bytes32 asset = bytes32(log.topic1);
        uint256 positionId = uint256(log.topic2);
        bytes32 key = keccak256(abi.encode(asset, positionId));

        uint256 ts;
        uint256 price;
        uint256 collateral;
        uint256 debt;
        bool danger;

        if (isA) {
            // data = abi.encode(price, collateral, debt, timestamp, danger)
            (price, collateral, debt, ts, danger) = abi.decode(log.data, (uint256, uint256, uint256, uint256, bool));
        } else {
            // data = abi.encode(spotPrice, timestamp, danger)
            uint256 spot;
            (spot, ts, danger) = abi.decode(log.data, (uint256, uint256, bool));
            price = spot;
        }

        if (!danger) return; // only correlate danger reports
        if (ts == 0) return;

        Slot memory slot = slots[key];

        // ---- single-origin refusal: never act on one source ----
        if (!slot.filled) {
            slots[key] = Slot({
                ts: ts,
                price: isA ? price : 0,
                collateral: isA ? collateral : 0,
                debt: isA ? debt : 0,
                chainId: log.chainId,
                emitter: log.contractAddress,
                filled: true
            });
            emit OriginRecorded(key, asset, positionId, log.chainId, log.contractAddress, ts, 1);
            emit SingleOriginIgnored(key, log.chainId, log.contractAddress); // 1/2 - NO ACTION
            return;
        }

        // ---- second event on the SAME chain/emitter cannot complete agreement ----
        bool differentChain = log.chainId != slot.chainId;
        bool differentEmitter = log.contractAddress != slot.emitter;
        if (!differentChain || !differentEmitter) {
            // refresh the same origin's slot; still no callback
            slots[key] = Slot({
                ts: ts,
                price: isA ? price : slot.price,
                collateral: isA ? collateral : slot.collateral,
                debt: isA ? debt : slot.debt,
                chainId: log.chainId,
                emitter: log.contractAddress,
                filled: true
            });
            emit SingleOriginIgnored(key, log.chainId, log.contractAddress);
            return;
        }

        // ---- freshness window on both timestamps ----
        uint256 tsA = slot.ts;
        uint256 tsB = ts;
        uint256 d = tsA > tsB ? tsA - tsB : tsB - tsA; // |tsA - tsB|
        // each origin must itself be fresh vs this chain's clock, and not future-dated
        bool freshNow = !(tsB > block.timestamp + CLOCK_SKEW) && !(tsA > block.timestamp + CLOCK_SKEW)
            && !(block.timestamp > tsA + freshnessWindow + CLOCK_SKEW)
            && !(block.timestamp > tsB + freshnessWindow + CLOCK_SKEW);
        if (d > freshnessWindow || !freshNow) {
            // too late: reset to the fresher single origin, no callback
            delete slots[key];
            slots[key] = Slot({
                ts: ts,
                price: isA ? price : 0,
                collateral: isA ? collateral : 0,
                debt: isA ? debt : 0,
                chainId: log.chainId,
                emitter: log.contractAddress,
                filled: true
            });
            emit SingleOriginIgnored(key, log.chainId, log.contractAddress);
            return;
        }

        // ---- identify origin A slot (carries collateral/debt/price) ----
        // The slot that came from originAChain provides C,D,P.
        uint256 collateralA;
        uint256 debtA;
        uint256 priceA;
        uint256 tsOriginA;
        uint256 tsOriginB;
        if (slot.chainId == originAChain) {
            // slot is A, current is B
            collateralA = slot.collateral;
            debtA = slot.debt;
            priceA = slot.price;
            tsOriginA = slot.ts;
            tsOriginB = ts;
        } else {
            // slot is B, current is A
            collateralA = collateral;
            debtA = debt;
            priceA = price;
            tsOriginA = ts;
            tsOriginB = slot.ts;
        }

        // ---- amount = min(neededToReachTargetHF, cap) ----
        uint256 needed = _neededToReachTargetHF(collateralA, debtA, priceA);
        uint256 repayAmount = needed < repayCap ? needed : repayCap;

        emit AgreementReached(
            key,
            asset,
            positionId,
            slot.chainId == originAChain ? slot.chainId : log.chainId,
            slot.chainId == originAChain ? log.chainId : slot.chainId,
            tsOriginA,
            tsOriginB,
            repayAmount
        );

        // ---- authenticated callback payload ----
        // first arg `address` placeholder; system overwrites first 160 bits with this contract's address
        bytes memory payload = abi.encodeWithSelector(
            RESCUE_SELECTOR,
            address(0), // RVM sender placeholder (overwritten by system)
            positionId,
            repayAmount,
            tsOriginA,
            tsOriginB
        );

        // The system contract charges the callback fee from THIS contract's balance via
        // `pay()`, not through `msg.value` on the request. Sending value on
        // `requestCallbackV_1_0` makes the system revert immediately, which rolls the
        // whole reaction back and looks externally like the origin leg was never delivered.
        // Keep enough balance here for `callbackFeePerGas * callbackGasLimit` per dispatch.
        bytes memory callData = abi.encodeWithSelector(
            ISystemContract.requestCallbackV_1_0.selector,
            ISystemContract.CallbackConfiguration_V_1_0({
                chainId: destChain, recipient: destination, gasLimit: callbackGasLimit, payload: payload
            })
        );
        (bool ok,) = address(SYSTEM).call(callData);
        require(ok, "callback dispatch failed");

        emit CallbackRequested(key, positionId, destChain, destination, repayAmount);

        delete slots[key]; // clear correlation slot
    }

    function _neededToReachTargetHF(uint256 collateral, uint256 debt, uint256 price) internal view returns (uint256) {
        if (price == 0 || targetHealthFactor == 0 || debt == 0) return 0;
        uint256 pricedCollateral = (collateral * price) / WAD; // debt-token units, 1e18
        uint256 debtAfter = (pricedCollateral * WAD) / targetHealthFactor;
        if (debtAfter >= debt) return 0;
        return debt - debtAfter;
    }
}
