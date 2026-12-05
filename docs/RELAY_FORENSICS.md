# Relay forensics — why 9 agreements produced 1 rescue

Read-only investigation, 2026-12-05. No transactions sent by us. Sources: Reactive Lasna
`https://lasna-rpc.rnk.dev/`, Base Sepolia `https://sepolia.base.org`.

Gate under test: `0xF89D76F7a532FD68cc51a9B5603b02209AFBb5c0` (Lasna)
RescueGate: `0x66A35A72313746dbD37972fCA419707757D73De6` (Base Sepolia)
Callback proxy: `0x476F44b11F5C942c58f4c8E3d0300E5710743585`
Relayer EOA: `0xF9F61C1D3325e2d4aBb55dd9e0Db84F7A0D914B0`

**Short answer:** all nine requests were paid for and accepted; eight never became a Base
transaction at all. The gate and its configuration are excluded as the cause. The external relay
dropped them before broadcast. We can prove the drop but not the off-chain reason for it.

## 0. Configuration live on the destination (read on chain)

| getter | value |
|---|---|
| `callbackProxy()` | `0x476f44b11f5c942c58f4c8e3d0300e5710743585` (bytecode `PUSH32` at `0x955` — an immutable, not storage) |
| `reactiveContract()` | `0xf89d76f7a532fd68cc51a9b5603b02209afbb5c0` (this gate) |
| `freshnessWindow()` | **600** |
| `clockSkew()` | **30** |
| `cooldown()` | 60 s (per position) |
| `repayCap()` / `dailyCap()` | 5e18 / 20e18 |

The expiry ceiling on this stack was `min(tsA,tsB) + 630 s`, not the 35 s budget of the deployment
of record. Every lost request therefore had a **630 s** delivery budget and still never landed.

## 1. The nine requests (Lasna, all mined, all `status 0x1`)

All nine share one shape: `AgreementReached` + the system `Callback` acceptance log
(`0xef94dbc6…`, chainId 84532, recipient `0x66a35a…`, gasLimit 1,000,000, payload
`rescue(address,uint256,uint256,uint256,uint256)` with the injected RVM `0xf89d76f7…`) +
`CallbackRequested`. Gas used 115,111–115,120 every time.

| # | Lasna blk | Lasna tx | Lasna ts | pos | tsA / tsB | deadline | Base outcome |
|---|---|---|---|---|---|---|---|
| 1 | 10009864 | `0x2fed9bef…5052` | 1796470463 | 1 | 1796470463 / 1796470463 | 1796471093 | **RescueExecuted** `0x796b9e97…a41f` @ blk 67742980 |
| 2 | 10009866 | `0xc9701793…2495` | 1796470465 | 3 | 1796470465 / 1796470466 | 1796471096 | none |
| 3 | 10009869 | `0x58b6175c…a58b` | 1796470468 | 6 | 1796470469 / 1796470469 | 1796471099 | none |
| 4 | 10009872 | `0xcc985b65…ae50` | 1796470471 | 8 | 1796470471 / 1796470472 | 1796471102 | none |
| 5 | 10009949 | `0x64786d8d…a90a` | 1796470554 | 2 | 1796470553 / 1796470554 | 1796471184 | none |
| 6 | 10009952 | `0xdf0f5f45…7fab` | 1796470557 | 4 | 1796470558 / 1796470558 | 1796471188 | none |
| 7 | 10009957 | `0x7f74db6a…1f04` | 1796470562 | 6 | 1796470562 / 1796470563 | 1796471193 | none |
| 8 | 10009961 | `0xc95f31cb…f8b9` | 1796470566 | 8 | 1796470567 / 1796470567 | 1796471197 | none |
| 9 | 10010054 | `0x936f6bd2…8c9d` | 1796470667 | 2 | 1796470667 / 1796470668 | 1796471298 | none |

The losses are **contiguous**, not scattered: the first request executed and every request issued
after it was lost, across three separate bursts (`463–471`, `554–566`, `667`) spanning 204 s. A
contiguous cutoff is the signature of a queue or quota boundary, not of a stale or malformed pair.

## 2. Did the callbacks reach Base at all? No.

Scan of Base blocks **67742960 → 67747160** (4,200 blocks, covering the full deadline window of
requests 1–8 and all but 5 s of request 9), fetching every block with full transactions and
filtering `to == 0x476f44b1…`:

- **49 transactions** from the relayer to the proxy, nonces **23654 → 23702 with no gaps**.
- **Exactly one** encodes our destination `0x66a35a…`: nonce 23654, tx `0x796b9e97…a41f`,
  status `0x1` — the single success.
- The other **48 all target different recipients**.
- Proxy log scan over the same range returns only that one transaction's two logs.

So the eight did not arrive and revert, and did not arrive and run out of gas. **No transaction for
them ever existed on Base Sepolia.** No nonce was left unused: this is not a stuck queue.

## 3. The relayer was healthy at exactly the wrong moment

- Request 1 → Base tx in 1 s (nonce 23654).
- The relayer is then silent towards the proxy for **148 s** while requests 2, 3 and 4 sit inside
  their 630 s budgets.
- At 1796470612–1796470622 it flushes **41 transactions in 10 s** (nonces 23655–23695) — a backlog
  drain, **none of them for our gate**. More follow later; six carry a 1,000,000 gas limit, the same
  as ours, so gas limit is not what excluded us. Others carry 380k–7M, i.e. other customers' limits.

During our requests' entire budget the relay pipeline was continuously executing callbacks for other
destinations. Ours were dropped, not queued-too-long.

## 4. The "we ran out of lREACT" hypothesis: ruled out by mechanism

`DualOriginGate.react()` emits `AgreementReached` **before** dispatch and `CallbackRequested` **only
after** `require(ok)` on `requestCallbackV_1_0`. If the gate could not pay, the dispatch reverts, the
reaction reverts, and **no log survives**. All nine reaction txs are `status 0x1` with the acceptance
log present, so all nine were accepted and paid at request time.

Per-callback debit: `callbackFeePerGas` 16,362,000,000 wei/gas × 1,000,000 gas ≈ **0.016362 lREACT**.
Nine dispatches ≈ **0.147 lREACT against 0.3 funded** — the burst fits with room to spare. The debit
is taken on Lasna at dispatch; Base gas is paid by the relayer EOA, not by us.

*Not obtained:* a live balance snapshot of the gate (the lREACT token address is not recorded in the
repo, and unfiltered `eth_getLogs` is rejected by the public RPC). The conclusion does not depend on
it — it rests on the success/revert mechanism.

## 5. Every candidate cause on our side, excluded

| candidate | evidence against |
|---|---|
| gas limit too low | all nine requested 1,000,000; the one that executed used 199,152 |
| expiry / late delivery | 630 s budget; the relayer delivered other traffic at +141 s and +200 s; nothing for us arrived in 829 s |
| auth (`BadReactiveSender`) | `reactiveContract()` is this gate; the successful callback proves the path; all nine payloads are byte-identical in shape |
| cooldown | positions 2, 6, 8 repeat, but each one's *first* request also failed |
| amount / allowance | identical `repayAmount` 1,333,333,333,333,334 on all nine; position 1 paid it successfully |
| funding shortfall | see §4: a shortfall reverts the dispatch and emits no `CallbackRequested` |
| relayer busy with others | it was busy with 48 other callbacks and emitted nothing for ours |

## 6. Conclusion

**Dominant cause: the external relay dropped requests 2–9 before broadcast.** All nine were paid,
accepted and logged on Lasna, each with a 1,000,000 gas budget and a 630 s window against a
correctly wired destination. Nothing on our side distinguishes request 1 from requests 2–9.

**Fixable by our contract or config: no** — for fee, gas limit, freshness window, funding and
wiring. The failure happens upstream of the destination.

*Residual uncertainty, stated honestly:* we can prove the requests were never broadcast, not *why*
the off-chain queue skipped them. Candidates consistent with the evidence: a per-subscriber relay
rate limit or quota (9 requests in 204 s), or a de-duplication key collapsing requests that share
`(destChain, recipient, gasLimit)` after the first is in flight. Pure de-duplication is weakened by
the fact that requests 3, 6 and 8 were distinct positions and were also dropped.

What would settle it: the platform's relay logs keyed by RVM; or a controlled run of one request per
gate deployment to test whether "first callback per subscriber lands, later ones never do" holds.

## 7. Did lack of testnet funds cause these losses?

**No.** Two different things were conflated in our own notes:

- *Funds ran out, so we stopped testing.* **True.** The Lasna signer fell to 0.0494 lREACT at about
  11:18 UTC, which ended further gate deploys at 0.1 lREACT each. That is why the sample is `n = 3`
  rather than `n = 20`.
- *Funds were insufficient, so callbacks failed.* **False.** Every lost request was paid for and
  accepted on Lasna. A funding shortfall on this path produces a reverted dispatch with no
  `CallbackRequested` log at all — the opposite of what the chain shows.

The eight requests died after leaving our contract and before reaching Base. Our balance had nothing
to do with it.

## 8. Method and limits

- `cast`/`forge` were not available in the analysis environment; all calls were raw JSON-RPC.
- Base `eth_getLogs` over wide ranges returns HTTP 413, so 25-block chunks were used. Full-block
  scanning with a `to == proxy` filter is what proves "no transaction existed".
- The final request's deadline is 1796471298; the scan ends at 1796471293. The 5 s gap is immaterial
  because zero relayer traffic for this gate appears anywhere in the other 829 s.
- The project's all-time total is 4 `RescueExecuted` receipts; one belongs to a superseded gate
  (`0x48B39Bf6…`, block 66052632) and is not part of the three loops cited elsewhere.
