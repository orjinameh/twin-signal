# Verify the recorded run yourself

Fastest check, no wallet: `node scripts/judge-60s-check.mjs` (17 checks).

Two minutes, three public RPCs, no wallet, no API key, no `.env`. Every command below is read-only
`cast`: it fetches receipts, storage and return values and prints them. Nothing signs, sends or costs
anything.

The same commands appear on the in-app evidence page at `/evidence` (with explorer links for every
hash). Full address and transaction record: [`ONCHAIN.md`](ONCHAIN.md). Why 9 agreements produced
1 rescue on the cycle-6 gate, and why the relay — not our config — is the cause:
[`RELAY_FORENSICS.md`](RELAY_FORENSICS.md).

> **Which deployment.** Everything here targets the **current deployment (2026-12-03)**: the stack
> that sent the callback request with zero value and produced the one end-to-end rescue. Earlier
> stacks are history in `ONCHAIN.md`; none of their addresses appear below.

## 0. Point at the chains

```bash
export BASE=https://sepolia.base.org      # 84532
export UNI=https://sepolia.unichain.org   # 1301
export LASNA=https://lasna-rpc.rnk.dev/   # 5318007
```

```bash
cast chain-id --rpc-url $BASE; cast chain-id --rpc-url $UNI; cast chain-id --rpc-url $LASNA
# 84532
# 1301
# 5318007
```

## 1. The contracts have code at the published addresses

A line starting `0x6080…` is deployed bytecode; a bare `0x` would be an empty account.

```bash
cast code 0x401a136E339e44Bc9c888EccD5213785d9927645 --rpc-url $BASE    # PriceBeacon (origin A)
cast code 0x26c88042E636a399DC3569dcf8aa34D8Fba36d8E --rpc-url $BASE    # PositionVault
cast code 0x858c55308dF15eDf960faAe5dE25Fd5C76418616 --rpc-url $BASE    # RescueGate (destination)
cast code 0xE130317d7596166a10C21BECb6ffBE0C62BC8E83 --rpc-url $UNI     # PoolBeacon (origin B)
cast code 0x583d90e058f5947506E57e629457c29df207aeCb --rpc-url $LASNA   # DualOriginGate (reactive)
```

`RescueGate.reactiveContract()` must point at that same reactive gate, or the destination would
reject the callback as a bad sender. Some public Base Sepolia endpoints have answered a revert for
this getter (and for `callbackProxy()` in §2), so read the same value from storage instead. The gate
keeps it in slot 0, which reads cleanly at both `latest` and the recorded block:

```bash
cast storage 0x858c55308dF15eDf960faAe5dE25Fd5C76418616 0 --rpc-url $BASE
# 0x000000000000000000000000583d90e058f5947506e57e629457c29df207aecb
#   ^ last 20 bytes: 0x583d90e058f5947506E57e629457c29df207aeCb (the DualOriginGate on Lasna)
```

If `cast call … "reactiveContract()(address)"` happens to return
`0x583d90e058f5947506E57e629457c29df207aeCb`, that is the same answer. Treat a revert from it as
inconclusive, not as a broken deployment: the value is in slot 0, so the storage read above settles
it either way. The gate's numeric getters (`freshnessWindow`, `clockSkew`, `cooldown`, `repayCap`,
`dailyCap`) answer normally in §2.

`node scripts/judge-60s-check.mjs` checks the same wiring without `cast`: it reads the reactive
gate's `destination()` on Lasna and prints `PASS` when it equals this `RescueGate` (verified passing
at the time of writing, 17/17).

## 2. The stack's policy, read back from chain

These are the values the run used. The run happened because these were configured this way:

```bash
export GATE=0x858c55308dF15eDf960faAe5dE25Fd5C76418616
cast call $GATE "freshnessWindow()(uint256)" --rpc-url $BASE   # 5
cast call $GATE "clockSkew()(uint256)"       --rpc-url $BASE   # 30
cast call $GATE "cooldown()(uint256)"        --rpc-url $BASE   # 60
cast call $GATE "repayCap()(uint256)"        --rpc-url $BASE   # 5000000000000000000  (5 ETH)
cast call $GATE "dailyCap()(uint256)"        --rpc-url $BASE   # 20000000000000000000 (20 ETH)
```

The callback proxy is **not in storage**: the constructor bakes it into the deployed bytecode as an
immutable, and `callbackProxy()` returns that constant. Read it from the code:

```bash
cast code $GATE --rpc-url $BASE \
  | grep -oE '7f0{24}476f44b11f5c942c58f4c8e3d0300e5710743585' \
  | sed 's/^7f0\{24\}/0x/' | sort -u
# 0x476f44b11f5c942c58f4c8e3d0300e5710743585
```

That is the Base Sepolia callback proxy, `0x476F44b11F5C942c58f4c8E3d0300E5710743585`. The word
appears twice (the getter's sender guard and its return value); `sort -u` collapses them.

`cast call $GATE "callbackProxy()(address)" --rpc-url $BASE` should print the same address. A revert
from it is **inconclusive, not a deployment fault**: the value is a constant in this bytecode, so
the code check above settles it either way. The same holds for `reactiveContract()` in §1, which is
why that section reads the gate's slot 0 instead.

The reactive gate on Lasna is bound to the same destination and the same two beacons:

```bash
cast call 0x583d90e058f5947506E57e629457c29df207aeCb "destination()(address)"    --rpc-url $LASNA
# 0x858c55308dF15eDf960faAe5dE25Fd5C76418616
cast call 0x583d90e058f5947506E57e629457c29df207aeCb "originA()(address)"        --rpc-url $LASNA
# 0x401a136E339e44Bc9c888EccD5213785d9927645  (Base)
cast call 0x583d90e058f5947506E57e629457c29df207aeCb "originB()(address)"        --rpc-url $LASNA
# 0xE130317d7596166a10C21BECb6ffBE0C62BC8E83  (Unichain)
```

These three, the five policy getters above and the four state reads in §3 were all answered
normally by the public endpoints when this page was last checked. Only the two address constants
(`reactiveContract()` in §1, `callbackProxy()` above) have been seen to revert, which is why each
has a non-`cast call` route here.

## 3. The callback exists on Base Sepolia and emitted the rescue

A verified loop (the 2026-12-03 certified one; 3 verified loops total, 1 s each). The destination
transaction was delivered through the callback proxy by an external relayer, not by our wallet:

```bash
cast receipt 0x2139553964fd8930bc80aeed7c72044068ee99be4eaecca2f22a4abfd7a7058a --rpc-url $BASE \
  | grep -E '^(from|to|blockNumber|gasUsed|status) '
# from                 0xF9F61C1D3325e2d4aBb55dd9e0Db84F7A0D914B0   <- relayer
# to                   0x476F44b11F5C942c58f4c8E3d0300E5710743585   <- callback proxy
# blockNumber          66861014
# gasUsed              199152      (of a 1,000,000 callback gas limit)
# status               1 (success)
```

The repay comes from the event, not from this page. Restrict the log scan to the one block the
receipt reports:

```bash
cast logs --address $GATE --from-block 66861014 --to-block 66861014 --rpc-url $BASE
```

`RescueExecuted` has topic0 `0x755e74ff…8108`, topic1 = position `1`, and seven words:

| word | field | value |
|---|---|---|
| 0 | amount | `0x84a278079d556` = 2333333333333334 wei (`min(needed, allowance, cap)`) |
| 1 | healthFactorBefore | `0x6f05b59d3b200000` = 0.5 |
| 2 | healthFactorAfter | `0x10a741a4627801e0` = 1200000000000000480 (1.20000000000000048, ≈1.2) |
| 3 | tsA | `0x6b1145b6` = 1796294070 |
| 4 | tsB | `0x6b1145b6` = 1796294070 |
| 5 | executedAt | `0x6b1145b7` = 1796294071 |
| 6 | reactive | `0x583d90e058f5947506E57e629457c29df207aeCb` |

Latency, defined as `executedAt − max(tsA, tsB)` = 1796294071 − 1796294070 = **1 s**. Below 1 s
cannot be resolved: the timestamps are whole seconds. The two origins landed in the **same source
second** (Δ = 0 s). The closing health factor is the exact on-chain word `1200000000000000480`
(1.20000000000000048, ≈1.2): the rescue repays up to the vault's target of 1.2, and the closing
value is accurate to the wei, so it sits a rounding step above. Reports elsewhere round it to 1.2.

The state the callback left is in `PositionVault` and does not move:

```bash
export VAULT=0x26c88042E636a399DC3569dcf8aa34D8Fba36d8E
cast call $VAULT "debtOf(uint256)(uint256)" 1 --rpc-url $BASE
# 1666666666666666   (what remains after the rescue repaid 2333333333333334)
cast call $VAULT "rescueAllowanceOf(uint256)(uint256)" 1 --rpc-url $BASE
# 66666666666666     (the rest of the position's pre-funded allowance)
cast call $GATE "lastRescueAt(uint256)(uint256)" 1 --rpc-url $BASE
# 0x6b1145b7 = 1796294071  (block ts of the rescue; equals executedAt)
cast call $GATE "dailySpent(uint256)(uint256)" 1 --rpc-url $BASE
# 2333333333333334   (under the 20 ETH daily cap)
```

`PositionVault.healthFactor(1)` is a live read of collateral × `PriceBeacon.lastPrice` ÷ debt, and
`lastPrice` is a controlled testnet emitter that later scripted rounds overwrite. Read it if you
like, but it is not the historical value: use the `RescueExecuted` words above for what happened at
that block.

## 4. The origin legs exist on their own chains

```bash
# origin A, PriceBeacon.PriceUpdated, danger report on Base Sepolia
cast receipt 0x0cb05b7a3001e6d8115a03973b6feeb466ba212f1eca63a87ce53d156f9cf177 --rpc-url $BASE \
  | grep -E '^(blockNumber|status) '
# blockNumber          66861009
# status               1 (success)

# origin B, PoolBeacon.PoolDanger, danger report on Unichain Sepolia
cast receipt 0x783172f21d30b1f86855cfa965abf6db5bb42ffe07a3b0bff899259d746a72c9 --rpc-url $UNI \
  | grep -E '^(blockNumber|status) '
# blockNumber          69441642
# status               1 (success)
```

Both blocks carry `block.timestamp` 1796294070, inside the 5 s window.

## 5. The reaction that agreed and dispatched, with zero value

```bash
cast receipt 0xfac76383351c5fca18df04d812e1ebad660bedd97f1019f9e7012ccc445fb59f --rpc-url $LASNA \
  | grep -E '^(blockNumber|status|logs) '
# blockNumber          9847755
# status               1 (success)
# logs                 [ AgreementReached · system Callback · CallbackRequested ]
```

The request was sent to the system contract `0x8888…8888` with **no ETH value**; the system bills the
fee from the gate's own lREACT balance. Re-playing the transaction is not needed to see this — the
system's own log (`topic0 0xef94dbc6…`) and `CallbackRequested` (`topic0 0xeb222472…`) are both in the
receipt above, which is what a correct dispatch leaves behind.

## What these commands can prove, and what they cannot

- **n = 3 (small).** Three verified end-to-end loops, 1 s each (tsA = tsB on all three). This proves
  the mechanism, not a rate or distribution. The certified loop is on the 2026-12-03 deployment of
  record; the other two were mined on 2026-12-05 on a separate stack. More loops were not reliably
  obtainable because the platform deactivated the gate's subscriptions: see §6.
- **Provenance independence, not economic independence.** The two emitters are contracts the same
  deployer owns. What is shown is different chain, different emitter, different failure mode.
- **The mechanism is proven; durable delivery is not.** The relay took 1 s of a 35 s destination
  budget (`freshnessWindow 5 + clockSkew 30`). The remaining loss was at the platform's subscription
  delivery layer, not in these contracts or the window.
- **Latency below 1 s is not measurable here** because the timestamps are whole seconds.

## 6. Current subscription liveness (checked at the time of writing)

The gate's two Lasna subscriptions are `Active: false` **now**. More loops were not obtainable,
because each gate's subscriptions read `Active: true` at registration and `false` within about
5–12 minutes on 2026-12-05 (an earlier 2026-12-03 stack ran roughly 37 minutes). Check it before
expecting a new rescue on the live stack:

```bash
curl -s $LASNA -H 'content-type: application/json' \
  --data '{"jsonrpc":"2.0","id":1,"method":"rnk_getFilters","params":[]}' \
  | grep -o '"Contract": *"0x583d90e058f5947506e57e629457c29df207aecb"[^}]*'
# "Contract":"0x583d90e058f5947506e57e629457c29df207aecb","RvmId":"0x0000…0000","Active":false   (x2, one per chain)
```

`restoreSubscriptions()` re-registers both filters but does not flip `Active` back. A fresh
deployment buys roughly 5–12 minutes of service by the same policy. Every recorded loop above was
mined while the subscription was live and remains valid regardless of the platform's current state.
