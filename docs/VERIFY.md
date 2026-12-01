# Verify the recorded run yourself

Two minutes, three public RPCs, no wallet, no API key, no `.env`. Everything below is read-only `cast`:
it fetches receipts and bytecode and prints them. Nothing signs, sends or costs anything.

The same block appears on the in-app evidence page at `/evidence` (with explorer links for every hash).
Full address and transaction record: [`ONCHAIN.md`](ONCHAIN.md).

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
cast code 0xCBa2c6dC094F9fc2161ec2d7ffA5a78cE16f1191 --rpc-url $BASE    # PositionVault
cast code 0xc199E6946B482879EE5f02878F2B67d3D1A30a21 --rpc-url $BASE    # RescueGate (destination)
cast code 0xE130317d7596166a10C21BECb6ffBE0C62BC8E83 --rpc-url $UNI     # PoolBeacon (origin B)
cast code 0xFB1007c9aE4e02066fD7A4bf1a22E8f83CCA0e2C --rpc-url $LASNA   # DualOriginGate (reactive)
```

## 2. The callback exists on Base Sepolia and emitted the rescue

```bash
cast receipt 0xca4411c193baeb16a7571b1c1cfdadfc617d4f25a09da4c42b7de4d8bec2f9e9 --rpc-url $BASE \
  | grep -E '^(from|to|gasUsed|status) '
# from                 0xF9F61C1D3325e2d4aBb55dd9e0Db84F7A0D914B0   <- Base Sepolia's callback proxy
# gasUsed              199128
# status               1 (success)
# to                   0x476F44b11F5C942c58f4c8E3d0300E5710743585   <- same proxy, not this page
```

The repay comes from the event, not from this page. One block, so no scan window:

```bash
cast logs --address 0xc199E6946B482879EE5f02878F2B67d3D1A30a21 \
  --from-block 65992066 --to-block 65992066 --rpc-url $BASE
```

`RescueExecuted` has topic0 `0x755e74ff…8108`, topic1 = position `1`, and seven words:

| word | field | value |
|---|---|---|
| 0 | amount | `0x2386f26fc10000` = 0.01 ETH (`min(needed, cap)`) |
| 1 | healthFactorBefore | `0x0b1a2bc2ec500000` = 0.8 |
| 2 | healthFactorAfter | `0x10a741a462780000` = 1.2 |
| 3 | tsA | `0x6b0e9ed8` = 1796120280 |
| 4 | tsB | `0x6b0e9ed9` = 1796120281 |
| 5 | executedAt | `0x6b0e9eda` = 1796120282 |
| 6 | reactive | `0x…fb1007c9aE4e02066fD7A4bf1a22E8f83CCA0e2C` |

Latency, defined as `executedAt − max(tsA, tsB)` = 1796120282 − 1796120281 = **1 s**, from one recorded
loop. Below 1 s cannot be resolved: the timestamps are whole seconds.

The state the callback left is in `PositionVault` and does not move:

```bash
cast call 0xCBa2c6dC094F9fc2161ec2d7ffA5a78cE16f1191 "debtOf(uint256)(uint256)" 1 --rpc-url $BASE
# 20000000000000000 = 0.02 ETH (was 0.03; the rescue moved 0.01)
cast call 0xCBa2c6dC094F9fc2161ec2d7ffA5a78cE16f1191 "rescueAllowanceOf(uint256)(uint256)" 1 --rpc-url $BASE
# 10000000000000000 = 0.01 ETH (was 0.02)
```

`PositionVault.healthFactor(1)` is a live read of collateral × `PriceBeacon.lastPrice` ÷ debt, and
`lastPrice` is a controlled testnet emitter that later scripted rounds overwrite. Read it if you like, but
it is not the historical value: use the `RescueExecuted` words above for what happened at that block.

## 3. The refusal: one origin alone emitted no callback

```bash
# origin A emits a danger report on Base Sepolia
cast receipt 0x16ee23260bf5928414e8564851246a85c0a3b8839dad3c2fbb2eac7e28b6eb3b --rpc-url $BASE \
  | grep -E '^(status|blockNumber) '
# blockNumber          65991545
# status               1 (success)

# the gate's reaction on Lasna
cast receipt 0xdb8db453d4d1ed203795301a9507c18258d1fd3a8562dbee22ce3de66baa3013 --rpc-url $LASNA \
  | grep -E '^(status|logs) '
# status               1 (success)
# logs                 [ two entries, both address 0xfb1007c9… ]
#                      ^ OriginRecorded       topic0 0x141bfc216461a296…a9a3  (count = 1)
#                        SingleOriginIgnored  topic0 0x18f0133035f44de4…bf74
# CallbackRequested (topic0 0xeb22247276e7a76f…2d67b) is absent, so nothing crossed to Base.
```

The same refusal when the second origin is merely late. One `SingleOriginIgnored` log each:

```bash
cast receipt 0xb4cc48e108ab0664108d34908b21c3a58fcf2d7915b37bb9f8d0ffe88823005f --rpc-url $LASNA \
  | grep -E '^(status|logs) ' | cut -c1-120
cast receipt 0x3cd64eec776acba167d86cd3fbae338a86b4ca094110e64bac96f7236d209ef4 --rpc-url $LASNA \
  | grep -E '^(status|logs) ' | cut -c1-120
# both status 1 (success), logs start with the gate address and topic0 0x18f01330…
# origin A ts 1796120230 vs origin B ts 1796120272: Δ42 s against a 3 s window, so the gate fails closed.
```

## What these commands cannot prove

- They do not prove the two origins are economically independent: both emitters are contracts the same
  deployer owns. What is proven is provenance independence — different chain, different emitter.
- They do not prove liveness on a fresh pair. The gate's `debt` against the system contract
  (`0x8888…8888`) was 0 at the run; check it before expecting a new callback. A contract in debt receives
  nothing.
- They do not validate latency below 1 s (whole-second timestamps).
