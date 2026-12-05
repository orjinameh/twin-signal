# Judge it in 60 seconds

Read-only. No wallet, no key, no `.env`, no `cast`. Just Node 20+ (built-in `fetch`) and a network
connection. Nothing is signed, sent or spent.

```bash
node scripts/judge-60s-check.mjs
```

It reads three public testnets (Base Sepolia 84532, Unichain Sepolia 1301, Reactive Lasna 5318007)
and prints `PASS`/`FAIL` per check; exit code is 0 only if all pass.

## What it checks

| # | check | why it matters |
|---|---|---|
| 1 | the 2026-12-03 callback receipt is mined (`0x2139…058a`, block 66861014) and was delivered through the Base proxy `0x476f…3585` | the destination only accepts the authenticated relay path |
| 2 | its `RescueExecuted` words: repay `2333333333333334` wei, HF `0.5 → 1.2`, `tsA = tsB`, latency 1 s | the rescue happened, and it happened inside the window |
| 3 | the run's policy read live: window 5 s, skew 30 s, cooldown 60 s, cap 5 ETH | these are the same values the certified run used |
| 4 | the Lasna gate `0x583d…aeCb` points at that `RescueGate`, `PriceBeacon` and `PoolBeacon` | the two origins are independent chains/emitters, and the callback returns to the bound destination |
| 5 | the three 2026-12-05 receipts (`0x3d69…`, `0xced2…`, `0x340e…`) are mined, each contains `SingleOriginIgnored`, none contains `CallbackRequested` | the gate refuses a pair that is 10 s apart against a 5 s window — the mechanism still runs |

## The addresses

| role | address | chain |
|---|---|---|
| DualOriginGate (certified loop) | `0x583d90e058f5947506E57e629457c29df207aeCb` | Lasna |
| PositionVault (certified loop) | `0x26c88042E636a399DC3569dcf8aa34D8Fba36d8E` | Base Sepolia |
| RescueGate (certified loop) | `0x858c55308dF15eDf960faAe5dE25Fd5C76418616` | Base Sepolia |
| DualOriginGate (2026-12-05 retry) | `0xCBa2c6dC094F9fc2161ec2d7ffA5a78cE16f1191` | Lasna |
| PositionVault (retry) | `0x9100114a88A06747bD3076C40E592A248245477D` | Base Sepolia |
| RescueGate (retry) | `0x34fdf05CEF30AC15596A0321e118D0b9b470F3Da` | Base Sepolia |

## What is and is not claimed

- **n = 3 (small).** Three verified end-to-end loops, 1 s each (tsA = tsB on all three). This proves
  the mechanism, not a rate or distribution. The certified loop is on the 2026-12-03 deployment of
  record; the other two were mined on 2026-12-05 on a separate stack.
- **The 2026-12-05 retry produced 0 loops (on that attempt)**, and that is recorded plainly. Both
  filters read `Active: true` at registration and `Active: false` about 12 minutes later; before that
  the gate correctly refused a pair whose legs landed 10 s apart. The refusals are the gate enforcing
  its window; the live-delivery limit is the platform's subscription service, not these contracts.
- **Provenance independence, not economic independence.** Both emitters are contracts the same
  deployer owns. What is shown is two chains, two emitters.
- Full record: [`ONCHAIN.md`](ONCHAIN.md). Longer manual verification: [`VERIFY.md`](VERIFY.md).
