# Live testnet deployment

> **This file is a record, not a live dashboard.** The sections are ordered newest first. Only the
> first section is current; everything under **Superseded deployments (history)** is kept because the
> hashes are real and the history is honest, but those addresses are not the ones the app reads now.
> Signer (public) throughout: `0xa451524f63fc3f8a373414140d4D6a756430f305`.

## 2026-12-05 retry — 0 loops, gate refused both legs correctly

> **This was a retry attempt, not a new certified loop.** It produced **0** `RescueExecuted`. It
> is kept because the refusals are real mined transactions and show the 5 s window being enforced.
> The certified loop remains the 2026-12-03 one below.

Retry stack: `DualOriginGate` `0xCBa2c6dC094F9fc2161ec2d7ffA5a78cE16f1191` (Lasna),
`PositionVault` `0x9100114a88A06747bD3076C40E592A248245477D` and `RescueGate`
`0x34fdf05CEF30AC15596A0321e118D0b9b470F3Da` (Base Sepolia). Both filters read `Active: true` at
registration and `Active: false` about 12 minutes later.

Three origin legs reached the gate; each produced `SingleOriginIgnored`, no `AgreementReached`, no
`CallbackRequested`:

| Lasna tx | what happened |
|---|---|
| `0x3d69687916cfbc92a35f1d75cafe5522774e8c7beded5733ca648655762e8ceb` | origin B (`ts` 1796467502) recorded as first leg |
| `0xced2f762120cc77d04f287569fc0589945eda85a47e1eb40908c0fe78c6a8e0b` | origin A (`ts` 1796467512) arrived 10 s after B — outside the 5 s window, refused |
| `0x340e054358786e118cba1b4b20f094c36848716ef025a75c1cf7b29a244e2ed9` | origin B (`ts` 1796467522) arrived 10 s after A — refused |

Δ(source) 10 s > `freshnessWindow` 5 s, so the refusal is the designed outcome. Latency sample
count: **n = 3** verified loops (all 1 s, tsA = tsB); this retry added 0 executed. Full log: `out/44_live_window.md`.

## Current deployment (2026-12-03)

The stack that proved the mechanism end to end: the `DualOriginGate` was deployed with the corrected
dispatch (zero value on `requestCallbackV_1_0`), the system charged the callback fee from the gate's
own balance, and one callback executed on Base Sepolia **1 s** after the second origin. Every number
below was read from a receipt or a block header.

| Contract | Chain | Address |
|---|---|---|
| PriceBeacon (origin A) | Base Sepolia (84532) | `0x401a136E339e44Bc9c888EccD5213785d9927645` |
| PoolBeacon (origin B) | Unichain Sepolia (1301) | `0xE130317d7596166a10C21BECb6ffBE0C62BC8E83` |
| PositionVault | Base Sepolia (84532) | `0x26c88042E636a399DC3569dcf8aa34D8Fba36d8E` |
| RescueGate (destination) | Base Sepolia (84532) | `0x858c55308dF15eDf960faAe5dE25Fd5C76418616` |
| DualOriginGate (reactive) | Lasna (5318007) | `0x583d90e058f5947506E57e629457c29df207aeCb` |

Both origin beacons are **unchanged since their first deploy** and are shared by every stack below.
The vault, rescue gate and reactive gate were redeployed together because `setRescueGate` and
`setReactiveContract` are one-shot bindings.

### Deploy transactions (Base Sepolia)

| Step | Tx | Explorer |
|---|---|---|
| `PositionVault` deploy | `0xc38f8c819d21be05c63528114935d6b234c5d01df725e07391c53166f5801964` | [BaseScan](https://sepolia.basescan.org/tx/0xc38f8c819d21be05c63528114935d6b234c5d01df725e07391c53166f5801964) |
| `RescueGate` deploy | `0xd304ef02aaa0707d4fbd24ece1251650797dd9cc0520cffebe9b2d74a30bfbf7` | [BaseScan](https://sepolia.basescan.org/tx/0xd304ef02aaa0707d4fbd24ece1251650797dd9cc0520cffebe9b2d74a30bfbf7) |
| `PositionVault.setRescueGate(gate)` | `0x83e9eb4b88e92895ac9737be92140a1d056a4f3c65efd4901236e9e2c34b8e1f` | [BaseScan](https://sepolia.basescan.org/tx/0x83e9eb4b88e92895ac9737be92140a1d056a4f3c65efd4901236e9e2c34b8e1f) |
| `RescueGate.setReactiveContract(gate)` | `0xa293ebc209eda857271f5928f73ee83e39f157dcea1eda4d82c9908c63ac3d6e` | [BaseScan](https://sepolia.basescan.org/tx/0xa293ebc209eda857271f5928f73ee83e39f157dcea1eda4d82c9908c63ac3d6e) |

### Deploy + funding on Lasna

| Step | Tx | Explorer |
|---|---|---|
| `DualOriginGate` deploy (carries both `subscribe` calls) | `0xb1001e54c003bb2dd6a8c4408067f3b5a4ecc7e0375288320cc96c54fdff9b23` | [Reactscan](https://lasna.reactscan.net/tx/0xb1001e54c003bb2dd6a8c4408067f3b5a4ecc7e0375288320cc96c54fdff9b23) |
| Fund gate with 0.98 lREACT for `pay()` | `0x8b2991841dca60d4daef19d53a2448bcc941aee326b4daffdf2ee8509efe8cf8` | [Reactscan](https://lasna.reactscan.net/tx/0x8b2991841dca60d4daef19d53a2448bcc941aee326b4daffdf2ee8509efe8cf8) |

### Policy read back on-chain

| Contract | Field | Value |
|---|---|---|
| `DualOriginGate` | `freshnessWindow` | `5` s |
| `DualOriginGate` | `callbackFeePerGas` | `16362000000` wei/gas |
| `DualOriginGate` | `callbackGasLimit` | `1000000` |
| `RescueGate` | `freshnessWindow` / `clockSkew` | `5` / `30` s |
| `RescueGate` | `cooldown` / `repayCap` / `dailyCap` | `60` s / `5e18` / `2e19` |
| `RescueGate` | `callbackProxy` | `0x476F44b11F5C942c58f4c8E3d0300E5710743585` |

Both subscriptions were confirmed `Active: true` in `rnk_getFilters` **before** any spend on loops.

### The certified loop (2026-12-03, deployment of record)

Position 1 was wick-poked to HF 0.5. Origin B and origin A landed in the same source second (Δ 0 s).
The gate reached agreement, dispatched with zero value, the system billed `pay()` from the gate
balance, and the callback executed on the next Base block. This is 1 of 3 verified loops (all 1 s).

| Leg | Chain | Tx | Block | Block ts |
|---|---|---|---|---|
| Origin A `PriceUpdated` | Base Sepolia | `0x0cb05b7a3001e6d8115a03973b6feeb466ba212f1eca63a87ce53d156f9cf177` | 66861009 | 1796294070 |
| Origin B `PoolDanger` | Unichain Sepolia | `0x783172f21d30b1f86855cfa965abf6db5bb42ffe07a3b0bff899259d746a72c9` | 69441642 | 1796294070 |
| Reaction (Agreement + dispatch) | Lasna | `0xfac76383351c5fca18df04d812e1ebad660bedd97f1019f9e7012ccc445fb59f` | 9847755 | 1796294069 |
| Callback `RescueExecuted` | Base Sepolia | `0x2139553964fd8930bc80aeed7c72044068ee99be4eaecca2f22a4abfd7a7058a` | 66861014 | 1796294071 |

`RescueExecuted`: position 1, amount `2333333333333334` wei (`min(needed, allowance, cap)`),
HF `0.5 → 1.2`, tsA `1796294070`, tsB `1796294070`, executedAt `1796294071`, reactive
`0x583d90e058f5947506E57e629457c29df207aeCb`.

**Latency `executedAt − max(tsA, tsB)` = 1 s**, which is 2.9 % of the 35 s destination budget
(`freshnessWindow 5 + clockSkew 30`).

### More loops were not reliably obtainable

Past this point the gate kept receiving and dispatching for a while, then the platform stopped
serving it. Requests after the subscription went inactive had no reaction at all. Measured over the
whole deployment: the gate emitted **22** `CallbackRequested` on Lasna and **1** executed on this
stack; the subscription was live for about **37 min** (first reaction Lasna 9847712, last Lasna
9849750, ts 1796296240) and dead after that. `restoreSubscriptions()` re-registers both filters but
does not flip `Active` back. Two further verified loops were mined on 2026-12-05 on a separate stack
(see `public/evidence/loops.json`), giving n=3 total (all 1 s, small) — not a distribution.

## Superseded deployments (history)

> Every address and hash below is real and mined. None of them is current. The origin beacons
> (`PriceBeacon 0x401a136E…`, `PoolBeacon 0xE130317d…`) are the only contracts that carry through
> every stack unchanged.

### Stack 3 — fee-fix redeploy (2026-12-03, superseded)

The first attempt at fixing the callback dispatch. It attached the fee as `msg.value` on
`requestCallbackV_1_0`, which the system contract reverts; the corrected stack above sends zero value
and lets the system bill `pay()`. Archived because that attribution error is part of the record.

| Contract | Chain | Address |
|---|---|---|
| PositionVault | Base Sepolia | `0x765B72b601F24e119A937A9573c5a7Ab6570bc78` |
| RescueGate | Base Sepolia | `0x9de42E072b0731c3f86F4F5adb8350DC060D236a` |
| DualOriginGate | Lasna | `0xF3FBDDd16A8557cb8B5C463929282C6149cA441f` |

### Stack 2 — rebuilt after subscription loss (2026-12-01, superseded)

The whole destination stack was redeployed after the Stack 1 subscription was found `Active: false`,
and the gate gained owner-only `restoreSubscriptions()`. It completed an end-to-end loop
(latency 1 s). It was then redeployed once more to change the callback fee shape (Stack 3), which
introduced the `{value}` regression the current stack fixes. Its own hashes are preserved:

- Deploy txs: vault `0xdd8eec4e…1e644`, rescue gate `0x3bc95e9e…92ee`, gate `0xb4f43159…5cf7`,
  `setReactiveContract` `0x09e53cb3…523c`, fund `0x265aa12f…6f7f`.
- Verified loop: origin A `0x9fa21087…2c77`, origin B `0x6c5093bf…29b0`, reaction
  `0x786470c2…0a22`, callback `0x7772666b…2415`. Latency 1 s.

| Contract | Chain | Address |
|---|---|---|
| PositionVault | Base Sepolia | `0x1cf30C0186Fae395c9025dFd3Cb8d86Bd36f9f23` |
| RescueGate | Base Sepolia | `0x48b39BF618476Ad62836779FAC2718F07e22409B` |
| DualOriginGate | Lasna | `0x937706E61A0e8D3B5FdEd7CF4959aa3012D61543` |

### Stack 1 — first deployment (2026-12-01, superseded)

The original deploy. It produced one completed loop before its Lasna subscriptions were deactivated
(`rnk_getFilters` reported both `Active: false`), which started the rebuild chain. Its hashes are real
and kept as history.

| Contract | Chain | Address | Deploy tx |
|---|---|---|---|
| PositionVault | Base Sepolia | `0xCBa2c6dC094F9fc2161ec2d7ffA5a78cE16f1191` | `0x0791e1e3…f9e3` |
| RescueGate | Base Sepolia | `0xc199E6946B482879EE5f02878F2B67d3D1A30a21` | `0x345cf0cc…c4d8` |
| DualOriginGate | Lasna | `0xFB1007c9aE4e02066fD7A4bf1a22E8f83CCA0e2C` | `0x388f76be…b37e` |

Its verified loop: origin A `0xde3185e1…e93e`, origin B `0xaae1c0a6…1b50`, reaction
`0x3a916c70…4b0d`, callback `0xca4411c1…f9e9`. Latency 1 s. The single-origin refusal was proven on
this stack (reaction `0xdb8db453…3013`, exactly two logs, no `CallbackRequested`).

### Shared constants across the current stack

- Reactive system contract on Lasna: `0x8888888888888888888888888888888888888888`.
- Base Sepolia callback proxy: `0x476F44b11F5C942c58f4c8E3d0300E5710743585`.
- lREACT faucet (Base Sepolia): `0x2afaFD298b23b62760711756088F75B7409f5967`, 100 lREACT per 1 ETH,
  no minimum (0.005 ETH converts to 0.5 lREACT).

## Block-scan note

Base Sepolia's default RPC caps `eth_getLogs` at 200 blocks, so `/api/loop` scans backwards in chunks
(halving the range if a provider rejects it) and stops at the first chunk with results. That keeps the
live dashboard honest (real hashes, `cached:false`) without asking a public RPC for `fromBlock: earliest`.
