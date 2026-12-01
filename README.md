# twin-signal

**Problem:** borrowers get liquidated by short price wicks, while native contracts cannot self-trigger and keeper automation adds trust/infra that can be switched off.
**Mechanism:** two independent origin chains must agree inside a freshness window before an authenticated Reactive callback may make a capped partial repay.
**Precise claim:** one chain alone cannot trigger a repay; any repay is capped on-chain by per-rescue and daily caps and spends only a borrower-pre-funded rescue allowance.

> Evidence in this repo: Foundry tests plus a labeled recorded replay. Public testnet tx hashes are shown only when env-configured deployments exist; otherwise the UI says recorded/not live and does not fabricate hashes.

## What is new

Existing rescue bots are faster single-source watchers, keepers, or same-chain confirmation. twin-signal makes **two-origin agreement the authorization condition**: `DualOriginGate` on Reactive Lasna records the first danger report as `1/2 — NO ACTION` and requests a callback only when a **different chain and different emitter** report danger for the same `(asset, positionId)` inside the window.

- **Origin A:** `PriceBeacon.PriceUpdated` on Base Sepolia `84532` — oracle-style danger report.
- **Origin B:** `PoolBeacon.PoolDanger` on Unichain Sepolia `1301` — AMM-spot danger report.
- **Destination:** `RescueGate` on Base Sepolia verifies callback proxy + injected RVM sender + both timestamps, then calls `PositionVault.repayFromRescue` with `amount = min(neededToReachTargetHF, cap)`.

## Freshness window: why 3s and what happens on a miss

The window is tunable. The default `3s` is one Base Sepolia block (~2s) plus a small relay margin; the second origin is configured on a faster chain. It is not the only safety check: Lasna requires `|tsA − tsB| ≤ window`, and the destination re-checks both timestamps against Base time.

If the window is missed, the system **fails closed**: no callback, no repay, UI reads `STALE`, and only a new fresh pair can retry after cooldown.

## Independence and residual risk

In this demo both emitters are controlled testnet contracts, so they can share economic risk. What is proven is **provenance independence**: different chain, different emitter, different failure mode. It is not proof of uncorrelated production oracle data. A production version should use independent oracle/liquidity sources and disclose any shared infrastructure.

## Trust model

| component | who controls it | what it can do | what it cannot do |
|---|---|---|---|
| Borrower / position owner | wallet that opened the position | open position; pre-fund capped rescue allowance | force a callback or bypass two-origin agreement |
| Origin A `PriceBeacon` | controlled testnet deployer in demo | emit oracle-style danger report on Base Sepolia | move funds or trigger repay alone |
| Origin B `PoolBeacon` | controlled testnet deployer in demo | emit AMM-spot danger report on Unichain Sepolia | move funds or trigger repay alone |
| `DualOriginGate` on Lasna | Reactive subscriptions + contract logic | request one callback after two fresh independent danger reports | hold user funds or spend allowance directly |
| `RescueGate` on Base Sepolia | authenticated callback delivery | capped partial repay after proxy/RVM/freshness/cooldown/cap checks | pull collateral, exceed caps, accept UI calls |
| Reactive Network + callback proxy | Reactive protocol infrastructure | deliver origin events and callback | forge destination auth; proxy + RVM sender are checked |
| This UI | public RPC reads | show state, receipts, labeled replay | authorize rescue or fabricate callbacks |

## Hard questions

- **Relay stalls?** Fail closed. No fresh agreement inside the window means no callback; stale delivery is rejected on-chain.
- **Both origins wrong simultaneously?** Possible in any multi-source design. Demo emitters are controlled; production needs independent sources. Caps, cooldown, daily limit, and allowance bound the damage.
- **Who pays gas?** The reactive contract must be funded with lREACT and not be in debt; the borrower pre-funds the rescue allowance repaid on Base. The UI never auto-refills.
- **Why partial repay?** It spends only `min(neededToReachTargetHF, cap)` — enough to restore target health factor, not a blank check.

## Run

```bash
npm install
forge install Reactive-Network/reactive-lib-omni --no-commit   # vendored in lib/; safe to re-run
forge build && forge test
npm run dev      # http://localhost:3000
npm run build && npm run lint && npm run typecheck
```

No DB. No env is required for the labeled recorded replay. Set `.env.local` / shell env from `.env.example` for live reads. Never commit real keys.

### Live testnet deployment (already running)

This repo ships with a real, funded testnet deployment — see **[`docs/ONCHAIN.md`](docs/ONCHAIN.md)** for every
deploy tx, faucet tx, the full loop's hashes and the measured latency. Set the five addresses from `.env.example`
(the reference values are already filled in) and `npm run dev` reads the live chain state.

### Redeploying to a fresh testnet

```bash
forge script script/DeployBase.s.sol     --rpc-url $BASE_SEPOLIA_RPC_URL --broadcast --private-key $DEPLOYER_KEY
forge script script/DeployUnichain.s.sol --rpc-url $UNICHAIN_SEPOLIA_RPC_URL --broadcast --private-key $DEPLOYER_KEY \
  --priority-gas-price 0.000001gwei --gas-estimate-multiplier 130    # Unichain gas is tight; send a low priority fee
PRICE_BEACON_ADDRESS=.. POOL_BEACON_ADDRESS=.. RESCUE_GATE_ADDRESS=.. \
  forge script script/DeployReactive.s.sol --rpc-url $LASNA_RPC_URL --broadcast --private-key $REACTIVE_KEY
# then: cast send $RESCUE_GATE "setReactiveContract(address)" $REACTIVE_CONTRACT_ADDRESS --rpc-url $BASE_SEPOLIA_RPC_URL ...
# fund the reactive contract with lREACT; open a position + fund rescue; run script/TriggerWick.s.sol (A on Base, B on Unichain)
```

If only `DEPLOYER_KEY` is set locally, use it as the testnet signer for the other roles in your shell (`REACTIVE_KEY="$DEPLOYER_KEY"`, `DEMO_PRIVATE_KEY="$DEPLOYER_KEY"`) without printing it.

**lREACT faucet:** send Sepolia ETH to the faucet — `0x2afaFD298b23b62760711756088F75B7409f5967` on Base Sepolia
or `0x9b9BB25f1A81078C544C829c5EB7822d747Cf434` on Ethereum Sepolia. The rate is **100 lREACT per 1 ETH**, max
5 ETH per tx, **no minimum** (a 0.005 ETH send works and converts to 0.5 lREACT). A value-transfer is enough; a
selector call via `request(address)` also works.

## Honest limits

Controlled emitters; minimal lending adapter; testnet only; no mainnet; no production oracle independence; no auto-refill; no unlimited approval. Cached/recorded UI states are labeled and never presented as live.
