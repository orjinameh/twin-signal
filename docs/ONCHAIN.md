# Live testnet deployment

Real, funded run on 2026-12-01. Signer (public): `0xa451524f63fc3f8a373414140d4D6a756430f305`.
Nothing here is simulated: every hash below is a mined transaction you can open in the listed explorer.

## Deployed contracts

| Contract | Chain | Address | Deploy tx |
|---|---|---|---|
| PriceBeacon (origin A) | Base Sepolia (84532) | `0x401a136E339e44Bc9c888EccD5213785d9927645` | [`0x518e5497…2f0a`](https://sepolia.basescan.org/tx/0x518e5497284fdbf5aae2861423580cfa7612216a2e04c924958f9cc80fcf2f0a) |
| PositionVault | Base Sepolia (84532) | `0xCBa2c6dC094F9fc2161ec2d7ffA5a78cE16f1191` | [`0x0791e1e3…f9e3`](https://sepolia.basescan.org/tx/0x0791e1e30f3b2c45ed228b4c633bf09c1a81aa6a444ca0fb15bd651cb00ef9e3) |
| RescueGate (destination) | Base Sepolia (84532) | `0xc199E6946B482879EE5f02878F2B67d3D1A30a21` | [`0x345cf0cc…c4d8`](https://sepolia.basescan.org/tx/0x345cf0cc97707f5eb16905247eb852e094a1c33559e74aad0f57cffe7004c4d8) |
| PoolBeacon (origin B) | Unichain Sepolia (1301) | `0xE130317d7596166a10C21BECb6ffBE0C62BC8E83` | [`0xd0f456eb…55ea`](https://sepolia.uniscan.xyz/tx/0xd0f456ebb0bd9ad2d399cade91dc6bbc4e1b9ba349a2b9f0679a71fda5bd55ea) |
| DualOriginGate (reactive) | Lasna (5318007) | `0xFB1007c9aE4e02066fD7A4bf1a22E8f83CCA0e2C` | [`0x388f76be…b37e`](https://lasna.reactscan.net/tx/0x388f76be37f6ddd8c94e9160c6fb91115473a9bde823d6a22bea1bdbca4ab37e) |

The reactive gate subscribes to both origins inside its constructor, so the deploy tx also carries the two
`subscribe` calls. `RescueGate.setReactiveContract` is separate (below).

## Wiring + funding

| Step | Tx | Explorer |
|---|---|---|
| `PositionVault.setRescueGate(gate)` (in deploy script) | `0xfcb0e1bb…8351` | [BaseScan](https://sepolia.basescan.org/tx/0xfcb0e1bba2cb481a66768bd310d6df26e0bf88aabb91996b4a671442af978351) |
| `RescueGate.setReactiveContract(gate)` | `0xe4ff1234…56f8` | [BaseScan](https://sepolia.basescan.org/tx/0xe4ff123412000575b8f4850d995ecc46df8994bbf8463208bebebe76247256f8) |
| Fund reactive gate with 0.1 lREACT | `0x999cb587…08a2` | [Reactscan](https://lasna.reactscan.net/tx/0x999cb587a12eb9b51fd3e95032c745e1d26a98c1bf373814c7bb59789b3208a2) |

The gate's on-chain `debt` against the Reactive system contract (`0x8888…8888`) is **0**.

## lREACT faucet

Sent **0.005 ETH** from the signer to the Base Sepolia faucet `0x2afaFD298b23b62760711756088F75B7409f5967`
(plain value transfer, no selector needed):

- tx: [`0x2a18d8d5…3ba0`](https://sepolia.basescan.org/tx/0x2a18d8d576940b035eecc7997e4b617aaf260f330388b18f7abe4aef103b3ba0)
- credited **+0.5 lREACT** on Lasna (Lasna balance 0.129482 → 0.629482), i.e. the documented 100:1 ratio.
- There is **no 1-ETH minimum**: a 0.005 ETH send converts fine. Both faucet endpoints also accept
  `request(address)`; the Ethereum Sepolia one (`0x9b9BB25f…Cf434`) reports `max_payout()` = 50 ETH, the Base
  Sepolia one reports 1 ETH. A larger-value estimate reverting means "send less", not "minimum is 1 ETH".

## Position setup (Base Sepolia)

| Step | Tx |
|---|---|
| `PriceBeacon.setPrice(ETH, 1.0e18)` | [`0x23b63598…3d9b`](https://sepolia.basescan.org/tx/0x23b635988bdbdf9aa37212f35cb4290a2744072e9dd06596cf253a42be283d9b) |
| `openPosition(ETH, debt=0.03e18)` with `value=0.04e18` | [`0xe9f6c45c…e2b6`](https://sepolia.basescan.org/tx/0xe9f6c45c71b277aa5ce4290565a202de6647a2a80ba4f5938e9140a36b28e2b6) |
| `fundRescue(1)` with `value=0.02e18` | [`0xec417a19…c2dd`](https://sepolia.basescan.org/tx/0xec417a1997f258b30f2502a9df9bbf3fe364b2f02be4724e7f222144b738c2dd) |
| `PriceBeacon.setPrice(ETH, 0.6e18)` (wick) | [`0x841237df…260d`](https://sepolia.basescan.org/tx/0x841237df73087f097a13b866f405304fcad4644fe1315ad46ea3cf8d3186260d) |

After the wick: HF = **0.8** (liquidatable), and the position needs **0.01** repaid to reach the 1.2 target.

## The loop — negative case first

**Origin A alone** (`PriceBeacon.emitPrice`, danger=true, base block ts `1796120177`):

- tx: [`0x16ee2326…eb3b`](https://sepolia.basescan.org/tx/0x16ee23260bf5928414e8564851246a85c0a3b8839dad3c2fbb2eac7e28b6eb3b)
- Lasna reaction: [`0xdb8db453…3013`](https://lasna.reactscan.net/tx/0xdb8db453d4d1ed203795301a9507c18258d1fd3a8562dbee22ce3de66baa3013)
  - logs = exactly **2**: `OriginRecorded(count=1)` + `SingleOriginIgnored`
  - **no `CallbackRequested`**
- Base Sepolia: **0** `RescueExecuted` logs. HF unchanged.

A later A→B pair 42 s apart also refused (same fail-closed path): Lasna reactions
[`0xb4cc48e1…005f`](https://lasna.reactscan.net/tx/0xb4cc48e108ab0664108d34908b21c3a58fcf2d7915b37bb9f8d0ffe88823005f) and
[`0x3cd64eec…9ef4`](https://lasna.reactscan.net/tx/0x3cd64eec776acba167d86cd3fbae338a86b4ca094110e64bac96f7236d209ef4)
each emitted only `SingleOriginIgnored` (A ts 1796120230 vs B ts 1796120272 → Δ42 s > 3 s window). No callback.

## The loop — positive case

Origin A and origin B fired on separate chains one second apart:

| Origin | Tx | Block ts |
|---|---|---|
| A (Base) `emitPrice` | [`0xde3185e1…e93e`](https://sepolia.basescan.org/tx/0xde3185e1b6ac74e4f71f780f21d3293c9b11ca757188bc5e99ab9b3823c8e93e) | 1796120280 |
| B (Unichain) `emitPoolDanger` | [`0xaae1c0a6…1b50`](https://sepolia.uniscan.xyz/tx/0xaae1c0a63e0409a92a5c80fd898f6c21b2762e195bf68e10700fc2e8258d1b50) | 1796120281 |

Lasna reaction [`0x3a916c70…4b0d`](https://lasna.reactscan.net/tx/0x3a916c701c0a11015ecb3d35e94df1a005fa4520b4e017a12b99c655cc604b0d):
`SingleOriginIgnored` (first A pass), then `AgreementReached` + `CallbackRequested`.

Authenticated callback delivered on Base via the callback proxy `0x476f44b11F5C942c58f4c8E3d0300E5710743585`:

- tx: [`0xca4411c1…f9e9`](https://sepolia.basescan.org/tx/0xca4411c193baeb16a7571b1c1cfdadfc617d4f25a09da4c42b7de4d8bec2f9e9)
- `RescueExecuted(1, amount=0.01e18, hfBefore=0.8e18, hfAfter=1.2e18, tsA=1796120280, tsB=1796120281, executedAt=1796120282, reactive=0xFB1007…)`

Measured latency `executedAt − max(tsA, tsB)` = **1 s**. Vault after: debt `0.03 → 0.02`, allowance `0.02 → 0.01`,
HF **1.2**, `liquidatable=false`. Exactly **one** rescue; `dailySpent(1)` = 0.01, under the 0.20 daily cap.

## Balances before / after

| Chain | Before | After |
|---|---|---|
| Ethereum Sepolia | 0.0419999999970234 ETH | 0.0419999999970234 ETH (untouched) |
| Base Sepolia | 0.0849784411067008 ETH | 0.019963664230475642 ETH |
| Unichain Sepolia | 0.000799350990630931 ETH | 0.000798565028645135 ETH |
| Reactive Lasna | 0.129482399997544824 lREACT | 0.411188499996361885 lREACT |

Reactive gate balance on Lasna: 0.0111168 lREACT, `debt` = 0.

## Block-scan note

Base Sepolia's default RPC caps `eth_getLogs` at 200 blocks, so `/api/loop` scans backwards in chunks
(halving the range if a provider rejects it) and stops at the first chunk with results. That keeps the live
dashboard honest (real hashes, `cached:false`) without asking a public RPC for `fromBlock: earliest`.

