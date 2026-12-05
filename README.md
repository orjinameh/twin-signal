# twin-signal

<img src="app/icon.svg" alt="twin-signal mark: two rings joined by a line" width="56" align="right">

**Two independent chains must agree inside 5 s, or the gate refuses to repay a lending position.**

A single danger report is recorded and refused — `1/2 · NO ACTION`. Nothing is repaid until a Base Sepolia price report and a Unichain Sepolia pool report agree inside the 5 s window. One chain, one emitter, one stale report cannot authorize a callback.

[![The evidence page: origin A, the Lasna agreement, and the Base callback for the certified loop](docs/screenshot-evidence.png)](docs/screenshot-evidence.png)

**Three recorded loops:** each callback executed **1 s** after the later origin. The deployment of record is [`0x2139…7058a`](https://sepolia.basescan.org/tx/0x2139553964fd8930bc80aeed7c72044068ee99be4eaecca2f22a4abfd7a7058a) on Base Sepolia block **66861014**, health factor **0.5 → 1.2**, 1 s of a 35 s budget; two further loops on 2026-12-05 executed in the same 1 s. **n = 3** is small: this proves the mechanism repeats, not a rate. Verify the deployment of record with one command below; no wallet or key.

## The problem: one report is enough to lose a position

A thread in r/defi describes positions [liquidated by a wick that reverses minutes later](https://reddit.com/r/defi/comments/1wg0cda/whats_one_thing_youd_change_about_defi_lending). Another reports users who ["repaid... still got liquidated"](https://reddit.com/r/defi/comments/1vjk26p/87_of_wallets_that_tried_to_save_their_position) because the rescue arrived late or too small. An on-chain study of the largest wallets found that [8 of 11 did nothing](https://reddit.com/r/defi/comments/1vg6zq2/i_pulled_the_onchain_data_on_the_biggest_wallets) as their position fell.

The rescue path itself is broken in three places:

- **A contract cannot schedule its own next call.** The accepted Solidity answer is that it [takes two transactions](https://ethereum.stackexchange.com/questions/47070/can-i-make-wait-n-seconds-statement-in-solidity-function), so protection needs an external trigger.
- **Keeper automation adds a dependency that can disappear.** When Gelato's Web3 Functions shut down, ["Every task... stopped"](https://dev.to/thymelabs/gelato-web3-functions-shut-down-heres-how-to-port-yours-14i0).
- **A single feed is enough authority.** AegisDeleverage, Lien and Liquidation Guardian already ship automated partial deleveraging on one trigger. Second Witness gates a *borrow* on a second witness; Firebreak *halts* on a mismatch. None makes two-origin agreement the condition for a *repay*.

The remaining risk is concrete: one noisy or manipulated report can spend a borrower's rescue allowance before a human can react. A second origin costs up to 5 s of waiting. All three recorded loops used 1 s. A single source is faster but has no second opinion; this gate prefers a refusal.

## How it works: two origins or no repay

```mermaid
sequenceDiagram
    participant A as PriceBeacon · Base Sepolia
    participant G as DualOriginGate · Lasna
    participant B as PoolBeacon · Unichain Sepolia
    participant R as RescueGate · Base Sepolia
    A->>G: PriceUpdated (danger, tsA)
    Note over G: 1/2 — record only. No callback.
    B->>G: PoolDanger (danger, tsB)
    alt different chain + different emitter + |tsA − tsB| ≤ 5 s
        G->>R: requestCallbackV_1_0 (zero value)
        R->>R: proxy + sender + freshness + cooldown + caps
        R-->>G: RescueExecuted (amount, HF before/after)
    else same origin, stale, or only one report
        Note over G: SingleOriginIgnored. Slot reset. Fail closed.
    end
```

The gate is not a listener that forwards events. It keeps correlation state and makes the authorization decision:

1. **First danger report.** `OriginRecorded` plus `SingleOriginIgnored`; count `1/2`. No callback, no repay.
2. **Second report.** It must come from a **different chain and a different emitter** for the same `(asset, positionId)`, and `|tsA − tsB| ≤ 5`. A repeat from the same chain or emitter refreshes the slot and is still refused. A missed window deletes the slot and starts over.
3. **Agreement.** `AgreementReached` computes `amount = min(neededToReachTargetHF, repayCap)` and calls `requestCallbackV_1_0` with **zero value**. The system bills `pay()` from the gate's own lREACT balance.
4. **Destination checks.** `RescueGate` requires `msg.sender == 0x476F…3585` (the Base callback proxy) and the injected sender to be `0x583d…aeCb` (this gate). It re-checks both timestamps against Base time, the 5 s pair window, a 30 s clock-skew tolerance, a 60 s cooldown, the 5 ETH per-rescue cap, the 20 ETH daily cap, the pre-funded allowance, and the debt.
5. **Capped repay.** Only `min(needed, allowance, cap, debt)` moves. Collateral is never pulled; there is no unlimited approval and no keeper key.

The live policy is readable from chain: `freshnessWindow() = 5`, `clockSkew() = 30`, `cooldown() = 60`, `repayCap() = 5e18`, `dailyCap() = 2e19`.

### Why 5 s, and why not wider

The window bounds the **agreement** between the two emitted timestamps, not the whole relay path. Concurrent sends carried origin timestamps **0–2 s** apart; a sequential send **9 s** apart fell outside it. 5 s covers that spread and still refuses a pair that was not concurrent. A 10 s window would admit two emits run back to back through a slow RPC, which weakens the property the gate exists to enforce. The destination adds 30 s of clock-skew tolerance, so the maximum callback age is **5 + 30 = 35 s**. All three loops executed 1 s after their origins; the deployment of record used 1 s of that budget. The two 2026-12-05 retries were deployed with 120 s and 600 s windows to take the pairing race out of the delivery test; both pairs still carried the same source second (0 s delta), so the agreement actually observed is well inside 5 s. The wider settings are test scaffolding, not the recommended policy. The window is owner-tunable and readable on-chain.

## Three recorded loops

“Certified” means every leg below is a mined transaction re-read from its receipt. No value is estimated. The deployment of record is shown leg by leg; the two 2026-12-05 loops are linked by their `RescueExecuted` receipts.

| Leg | Chain | Transaction | Block | Block ts |
|---|---|---|---|---|
| Origin A · `PriceUpdated` | Base Sepolia 84532 | [`0x0cb05b7a…9cf177`](https://sepolia.basescan.org/tx/0x0cb05b7a3001e6d8115a03973b6feeb466ba212f1eca63a87ce53d156f9cf177) | 66861009 | 1796294070 |
| Origin B · `PoolDanger` | Unichain Sepolia 1301 | [`0x783172f2…6a72c9`](https://sepolia.uniscan.xyz/tx/0x783172f21d30b1f86855cfa965abf6db5bb42ffe07a3b0bff899259d746a72c9) | 69441642 | 1796294070 |
| Reaction · `AgreementReached` + `CallbackRequested` | Reactive Lasna 5318007 | [`0xfac76383…5fb59f`](https://lasna.reactscan.net/tx/0xfac76383351c5fca18df04d812e1ebad660bedd97f1019f9e7012ccc445fb59f) | 9847755 | 1796294069 |
| Callback · `RescueExecuted` | Base Sepolia 84532 | [`0x21395539…7a7058a`](https://sepolia.basescan.org/tx/0x2139553964fd8930bc80aeed7c72044068ee99be4eaecca2f22a4abfd7a7058a) | 66861014 | 1796294071 |

The `RescueExecuted` log in block 66861014 decodes as follows:

| Field | Value |
|---|---|
| amount | `2333333333333334` wei = `min(needed 0.002333333333333334, allowance 0.0024, cap 5)` |
| health factor | `0.5` before → `1.2` after (target `1.2`) |
| timestamps | `tsA = tsB = 1796294070`, `executedAt = 1796294071` |
| reactive sender | `0x583d90e058f5947506E57e629457c29df207aeCb` |

**Latency** is `executedAt − max(tsA, tsB) = 1 s` of the deployment's 35 s budget. The same subtraction gives 1 s on the other two loops, and all three pairs carry the same source second. The two origins landed in the same source second; the reaction block's own timestamp is 1 s behind them, because freshness is judged on the timestamps the origins emit, not on arrival time. Timestamps are whole seconds, so 1 s is the measurement floor here.

**The callback was not sent by this project's wallet.** On all three loops the receipt's `from` is `0xF9F6…14B0`, a third-party relayer; `to` is the Base callback proxy `0x476F44b11F5C942c58f4c8E3d0300E5710743585`. For the deployment of record, gas used was 199,152 of the 1,000,000 limit. The proxy and the injected sender are exactly what `RescueGate` authenticates.

### All three receipts

| Loop | `RescueExecuted` | Base block | Health factor | Amount (wei) | Latency |
|---|---|---|---|---|---|
| 1 · deployment of record, 2026-12-03 | [`0x2139…7058a`](https://sepolia.basescan.org/tx/0x2139553964fd8930bc80aeed7c72044068ee99be4eaecca2f22a4abfd7a7058a) | 66861014 | 0.5 → 1.2 | 2333333333333334 | 1 s |
| 2 · 2026-12-05 | [`0x81473d…331a14`](https://sepolia.basescan.org/tx/0x81473d9cafb01e5af4b2efa0ba71ff575cf81daa852fb7564aa8298375331a14) | 67740242 | 0.666 → 1.2 | 1333333333333334 | 1 s |
| 3 · 2026-12-05 | [`0x796b9e…0ea41f`](https://sepolia.basescan.org/tx/0x796b9e97897abb3ed70dd633f317984da4d3f25ba49d01c418017207c60ea41f) | 67742980 | 0.666 → 1.2 | 1333333333333334 | 1 s |

Loops 2 and 3 ran on separate stacks deployed on 2026-12-05 (`0xB3FD…34E3` and `0xF89D…B5C0`); loop 1 is the deployment of record. Three loops at 1 s are a repeat, not a distribution and not a success rate.

## What we saw on a live platform

On 2026-12-05 the first retry redeployed the same stack (`DualOriginGate` `0xCBa2…1191`, `RescueGate` `0x34fd…F3Da`, `PositionVault` `0x9100…477D`) to test how long a fresh gate is served. It produced **0** loops. Later retries also produced 0, for a second reason that was ours. The causes are now identified; one was ours and is fixed.

**A fresh gate is served, then stopped.** Both Lasna filters read `Active: true` at registration and were served for about **12 minutes** before both flipped to `Active: false`. Across the 2026-12-05 fresh gates the service window was **5–12 minutes**. The deployment-of-record gate had a longer window (about 37 min). The cutoff is on the platform side and is not something the contracts control.

**Three real origin legs reached the gate, and it refused all three.** Origin timestamps were 10 s apart (`tsA 1796467512`, `tsB 1796467502`, then `1796467522`), against the shipped 5 s window. Each produced `SingleOriginIgnored`, and none produced `AgreementReached`, `CallbackRequested` or `RescueExecuted`:

| Lasna tx | what happened |
|---|---|
| [`0x3d696879…e8ceb`](https://lasna.reactscan.net/tx/0x3d69687916cfbc92a35f1d75cafe5522774e8c7beded5733ca648655762e8ceb) | origin B (`ts` 1796467502) recorded as the first leg |
| [`0xced2f762…a8e0b`](https://lasna.reactscan.net/tx/0xced2f762120cc77d04f287569fc0589945eda85a47e1eb40908c0fe78c6a8e0b) | origin A (`ts` 1796467512) arrived 10 s after B — refused |
| [`0x340e0543…44e2d9`](https://lasna.reactscan.net/tx/0x340e054358786e118cba1b4b20f094c36848716ef025a75c1cf7b29a244e2ed9) | origin B (`ts` 1796467522) arrived 10 s after A — refused |

This is the failure mode working as designed: the pair did not agree inside the window, so the gate declined to spend the borrower's allowance. Those two legs were 10 s apart, and the gate compares the timestamps inside the origin events, not arrival time.

**A wiring bug of ours blocked the next retries.** Each early 2026-12-05 retry deployed a `DualOriginGate` whose immutable destination was an older `RescueGate`, and that `RescueGate`'s `reactiveContract` pointed at a *different* gate. Callbacks authenticated against the wrong reactive contract and were rejected, so `AgreementReached` never became `RescueExecuted`. This was a deployment error, not a defect in the gate. A fresh `RescueGate` plus `setReactiveContract` to the new gate fixed it; loops 2 and 3 above are the result.

**The relay is now the dominant loss, and it is external.** On the 2026-12-05 gate `0xF89D…B5C0`, **9** `AgreementReached` produced **1** `RescueExecuted`. All nine were paid (0.147 lREACT of 0.3 funded) and accepted by the system at a 1 M gas limit and a 630 s window. Base Sepolia shows 49 relayer transactions in that window and exactly one encoding this gate; the other eight never became a transaction at all. The loss is contiguous after the first success, so it is not a fee, gas, window or funding shortfall on our side — an under-funded dispatch would have reverted and emitted no `CallbackRequested`. See [`docs/RELAY_FORENSICS.md`](docs/RELAY_FORENSICS.md) for the per-request evidence.

The retries are separate attempts, not the deployment of record. They are counted as loops 2 and 3 above; three loops are still not a rate.

## Trust model: what the gate guarantees, and what it does not

| Question | Enforced by the contracts | Not guaranteed; assumed or external |
|---|---|---|
| Who can trigger a repay? | Only a callback from the Base proxy whose injected sender is the gate. A single origin, or a repeat from the same chain/emitter, cannot produce a callback. | That the Reactive platform and callback proxy behave honestly. They are trusted infrastructure, not part of the trust-minimised claim. |
| How fresh must the pair be? | The two emitted timestamps must be within the configured window (5 s on the deployment of record); on that deployment each must be no more than 35 s old at the destination; future-dated reports are rejected. | That a relayer picks the request up before it expires. Agreement is not execution: on one 2026-12-05 gate, 9 `AgreementReached` produced 1 execution — all nine paid and accepted on Lasna, eight dropped by the external relay before broadcast. That is a loss count, not a success rate. |
| How much can move? | `min(needed, allowance, 5 ETH per rescue, 20 ETH per day, debt)`, with a 60 s cooldown. Only the pre-funded allowance; never collateral. | That the allowance is small. The borrower sets it; a convincing false pair can spend up to the cap. The cap is the bound, not a proof of truth. |
| Are the origins independent? | Different chain, different emitter, different event shape; the same origin cannot complete agreement. | **Origin independence is by provenance, not economics.** Both beacons share one deployer in this demo. A correlated stale feed can make both wrong together; agreement is not an oracle. |
| Will it keep running? | The gate can re-register both filters; no admin key can move a position's collateral or repay beyond the pre-funded allowance. | **Platform liveness is external.** The 2026-12-05 gates' subscriptions read `Active: true` at registration and `false` within about 5–12 minutes; the 2026-12-03 stack ran roughly 37 minutes. `restoreSubscriptions()` reported success without reopening them. |
| What can the UI do? | Read public RPCs, render receipts, and label recorded or cached states. | That a screenshot is live. The evidence page renders a static JSON record shipped with the app; the dashboard labels any cached/recorded fallback. |

## Honest limits: what we refuse to claim

- **A latency distribution or a success rate.** 1 s on all three recorded loops. `n = 3` is small; it shows the mechanism repeats, not how often it wins.
- **Relay completion.** Agreement is not execution: 9 agreements produced 1 execution on one 2026-12-05 gate. The remaining loss is the external relayer dropping already-paid requests before broadcast, not the two-origin check. Our fee, gas limit, 630 s window and funding are identical to the dispatch that executed.
- **No hosted site.** The app runs locally against public testnet RPCs. There is no public URL, and the recorded run is what a judge re-reads.
- **A minimal lending adapter.** This is one asset (`keccak("ETH")`), one position, a toy collateral/debt model, not a fork of Aave or Compound.
- **Controlled emitters.** Both beacons are contracts this project deployed. The demo proves provenance independence, not economic independence.
- **Testnet only.** Base Sepolia, Unichain Sepolia and Reactive Lasna. No mainnet, no real funds, no audit.
- **Sub-second latency is not measurable here.** Timestamps are whole seconds.

## Verify it yourself in one command

Read-only: no wallet, no key, no `.env`, no Foundry. It reads public RPCs and prints a PASS/FAIL line per check.

```bash
node scripts/judge-60s-check.mjs
```

It checks the deployment-of-record callback receipt, the policy that run used, the gate wiring, the three 2026-12-05 refusals, and both origin legs — 17 checks. If any fails it exits 1. Its closing line reports `n = 3`: three verified loops, 1 s each, and says explicitly that this proves the mechanism repeats rather than a rate.

Prefer `cast`? The same calls are in [`docs/VERIFY.md`](docs/VERIFY.md), and every address and deploy transaction is in [`docs/ONCHAIN.md`](docs/ONCHAIN.md).

## Run it locally

```bash
npm install
forge build && forge test        # 57 passed, 0 failed at the last recorded run
cp .env.example .env.local       # public testnet addresses; no key needed for reads
npm run dev                      # http://localhost:3000
```

Open **`/`** for the two-origin meter (`1/2` vs `2/2`), health factor, caps, hashes, and measured latency. **`/evidence`** is the walletless record of all three verified loops and the 2026-12-05 refusals. **`/replay`** is a deterministic single-origin → dual-origin replay, labeled recorded. **`/setup`** lists every address and the honest scope.

[![The dashboard reading the certified loop: both origins in DANGER, 2/2 RESCUED, health factor 0.5 → 1.2, and the measured 1000 ms latency](docs/dashboard.png)](docs/dashboard.png)

No database is required. `.env.example` ships the current public addresses. Live writes are off by default (`DEMO_TRIGGER_ENABLED=0`); `npm run build`, `npm run lint`, and `npm run typecheck` are the other checks.

Because the platform's subscription window for the gate is closed, a new wick does not currently produce a rescue. The dashboard and `/evidence` read the recorded block anchors, so the three recorded loops still render. That is a delivery limitation, not a fabricated state.

## Design notes

### Architecture

```mermaid
flowchart LR
    A["PriceBeacon<br/>Base Sepolia 84532"] -->|PriceUpdated| G["DualOriginGate<br/>Reactive Lasna 5318007"]
    B["PoolBeacon<br/>Unichain Sepolia 1301"] -->|PoolDanger| G
    G -->|"1/2 — no action"| X["Refused"]
    G -->|"2/2 inside 5 s"| P["Callback proxy<br/>0x476F…3585"]
    P --> R["RescueGate<br/>Base Sepolia"]
    R --> V["PositionVault<br/>Base Sepolia"]
    V -->|"min(needed, allowance, cap)"| D["Debt reduced<br/>HF 0.5 → 1.2"]
```

| Contract | Chain | Address |
|---|---|---|
| `PriceBeacon` (origin A) | Base Sepolia 84532 | `0x401a136E339e44Bc9c888EccD5213785d9927645` |
| `PoolBeacon` (origin B) | Unichain Sepolia 1301 | `0xE130317d7596166a10C21BECb6ffBE0C62BC8E83` |
| `PositionVault` | Base Sepolia 84532 | `0x26c88042E636a399DC3569dcf8aa34D8Fba36d8E` |
| `RescueGate` (destination) | Base Sepolia 84532 | `0x858c55308dF15eDf960faAe5dE25Fd5C76418616` |
| `DualOriginGate` (reactive) | Reactive Lasna 5318007 | `0x583d90e058f5947506E57e629457c29df207aeCb` |

**Stack:** Solidity 0.8.29 with Foundry, `reactive-lib-omni` vendored in `lib/`, Reactive Lasna for the gate, Base Sepolia and Unichain Sepolia for origins and destination, and Next.js 16 + TypeScript + viem for the UI with no database. Sources: [`contracts/DualOriginGate.sol`](contracts/DualOriginGate.sol), [`contracts/RescueGate.sol`](contracts/RescueGate.sol), [`contracts/PositionVault.sol`](contracts/PositionVault.sol); tests in [`test/`](test).

### Original logo

The mark (top right) is two rings joined by a line: two signals that must meet. It is drawn as SVG in [`app/icon.svg`](app/icon.svg) and reused by [`components/Logo.tsx`](components/Logo.tsx), so it scales with no image assets.

### How it meets the judging criteria

| Criterion | Where it is answered |
|---|---|
| **Execution** — reactive transactions and callbacks on-chain | Reaction `0xfac76383…5fb59f` on Lasna and callback `0x21395539…7a7058a` on Base, plus two more executed callbacks on 2026-12-05 (`0x81473d…331a14`, `0x796b9e…0ea41f`); the deployment of record is re-read by `node scripts/judge-60s-check.mjs`. |
| **Integration** — the reactive contract does real work | The gate holds per-`(asset, positionId)` correlation state, subscribes natively to two chains, refuses one origin, and calls `requestCallbackV_1_0` itself. The 2026-12-05 refusals show the state machine running live; the two later loops show the same code executing once its destination was wired correctly. |
| **Usefulness** — a problem real users have | The cited borrower complaints; the refusal and the allowance cap are the two protections a single-source bot cannot express. |
| **Craft** — code, demo, documentation | 57 Foundry tests, a one-command walletless check, three recorded loops across three chains, [`docs/VERIFY.md`](docs/VERIFY.md), and a deterministic replay. |

Track: **Every Second Counts**. All three recorded loops are measured end to end at 1 s. The deployment of record ships a 5 s window plus 30 s skew, making the timing budget explicit rather than implied.

### Notation: `1/2` and `2/2` count origins, not rescues

`1/2 — NO ACTION` means one of the two origins reported danger. `2/2 — RESCUED` means both did, inside the window, and the callback executed. They are a count of **agreeing sources**, never a count of loops or a success rate. The project has three recorded loops, listed in [`public/evidence/loops.json`](public/evidence/loops.json).

### Roadmap: what is not built, and what the evidence says about each

| Gap | What our own measurements show | What we would do next | Effort |
|---|---|---|---|
| **Relay completion** — agreements that never become a Base transaction | On gate `0xF89D…B5C0`, 9 `CallbackRequested` were **paid** (0.147 lREACT of 0.3 funded) and accepted by the system; 8 never became a Base transaction. The loss is contiguous after the first success, across three bursts. Fee, 1 M gas limit, the 630 s window and callback auth were **identical** to the one that executed, so our configuration is excluded as the cause: the external relayer dropped them before broadcast. | Confirm rate-limit/dedupe behaviour with the Reactive operator, then throttle to one request per gate deployment and space bursts. Chain data cannot see the relayer queue, so this needs operator input rather than a contract change. | Operator input; throttling testable in ~1 h |
| **Sample size** — `n = 3`, not a distribution | The faucet-funded testnet wallet reached 0.049 lREACT and 0.0000875 ETH after six deploy cycles. That is why testing stopped; it is **not** why callbacks failed — every lost request had already been paid for, and an under-funded gate reverts the dispatch and emits no `CallbackRequested` at all. | Fund one gate for 30+ requests and run them inside a single 10-minute subscription window. | Funding + ~1 h |
| **Origin independence** — provenance, not economics | Both beacons are deployed by one address. Agreement is not an oracle. | Two independent operators with different infrastructure, and one non-EVM-shaped source so the failure modes genuinely differ. | Days |
| **Platform liveness** — subscription windows close | `Active: true` at registration, `false` within 5–12 minutes; `restoreSubscriptions()` reports success and does not reopen. | A watchdog that polls `rnk_getFilters` and re-registers before the window closes, plus a second gate deployed in parallel so one window can fail without stopping delivery. | ~1 day |
| **Production readiness** | Testnet only, one asset, a minimal lending adapter, no audit, no hosted deployment. | An audit, a real lending integration, mainnet deployment, and a hosted read-only UI. | Weeks |

## Evidence and sources

- Problem evidence: [r/defi wick thread](https://reddit.com/r/defi/comments/1wg0cda/whats_one_thing_youd_change_about_defi_lending) · [wallets that did nothing](https://reddit.com/r/defi/comments/1vg6zq2/i_pulled_the_onchain_data_on_the_biggest_wallets) · [tried to save, liquidated](https://reddit.com/r/defi/comments/1vjk26p/87_of_wallets_that_tried_to_save_their_position) · [Solidity scheduling](https://ethereum.stackexchange.com/questions/47070/can-i-make-wait-n-seconds-statement-in-solidity-function) · [Gelato shutdown](https://dev.to/thymelabs/gelato-web3-functions-shut-down-heres-how-to-port-yours-14i0)
- Prior art credited: [AegisDeleverage](https://dorahacks.io/build/51313) · [Lien](https://dorahacks.io/build/51332) · [Liquidation Guardian](https://github.com/alchemist199/liquidation-guardian) · [Second Witness](https://dorahacks.io/build/51666) · [Firebreak](https://dorahacks.io/build/51294)
- Reactive references: [origins and destinations](https://dev.reactive.network/origins-and-destinations) · [debugging callbacks](https://dev.reactive.network/debugging)

MIT licensed. See [`LICENSE`](LICENSE).
