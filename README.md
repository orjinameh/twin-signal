# twin-signal

**Two independent chains must agree before an authenticated callback can rescue a lending position from a price wick. One chain lying cannot spend your money.**

> First-draft README (the final pitch is written at a later stage).

## The problem (cited)

Borrowers are liquidated by short oracle wicks that reverse minutes later. In one on-chain sample, 8 of 11 at-risk large
wallets did nothing; 87% of wallets that *tried* to save their position repaid and still got liquidated because help was
late or too small. Native contracts cannot self-trigger; keeper automation needs trust and infra and can be switched off.
A single noisy or manipulated feed must never be able to spend a borrower's rescue funds.

## What this is

A Reactive contract on **Reactive Lasna** (`DualOriginGate`) subscribes **natively** to two independent origin chains:

- **Origin A** — Base Sepolia `PriceBeacon.PriceUpdated` (oracle-style danger report), chain 84532
- **Origin B** — Unichain Sepolia `PoolBeacon.PoolDanger` (AMM-spot danger report), chain 1301

It keeps one fresh correlation slot per `(asset, positionId)`. **A rescue callback is requested only when a *different
chain* AND a *different emitter* reports danger for the same key inside a freshness window (3s).** The first event records
one origin and requests nothing (`1/2 — NO ACTION`). On agreement (`2/2 — RESCUED`) it calls
`requestCallbackV_1_0` to a Base Sepolia **RescueGate** with `amount = min(neededToReachTargetHF, cap)`.

`RescueGate` authenticates `msg.sender == callback proxy` (`0x476F44b11F5C942c58f4c8E3d0300E5710743585`) and the
injected first-160-bit RVM sender == our reactive contract, **re-checks both timestamps**, enforces cooldown + per-rescue
cap + daily cap, and performs a **capped partial repay** on `PositionVault` from a borrower-pre-funded rescue allowance,
lifting health factor above target. No keys, no unlimited approval, no keeper, no bridge.

**Signature mechanism (never cut): two-origin agreement is the authorization.** Visible within the first 30 seconds.

## Architecture

- `contracts/DualOriginGate.sol` — Reactive `AbstractReactive`, `react()`, two `subscribe()`, `requestCallbackV_1_0`.
- `contracts/RescueGate.sol` — authenticated destination callback on Base Sepolia.
- `contracts/PositionVault.sol` — minimal lending adapter (collateral/debt, on-chain HF, capped rescue allowance, `repayFromRescue`).
- `contracts/PriceBeacon.sol` / `contracts/PoolBeacon.sol` — controlled real on-chain testnet emitters (honestly labeled).
- `app/` (Next.js App Router + TypeScript) — live dashboard `/`, proof `/setup`, recorded `/replay`, `/api/loop`, `/api/demo/trigger`.
- No database. All state is on-chain; UI reads public RPC. Reactive lib `@reactive` = `Reactive-Network/reactive-lib-omni`.

## Run

```bash
npm install
forge install Reactive-Network/reactive-lib-omni --no-commit   # vendored in lib/; safe to re-run
forge build && forge test
npm run dev      # http://localhost:3000
npm run build && npm run lint && npm run typecheck
```

Contracts need Foundry (`forge`, `cast`). Solidity 0.8.29. No DB; no env required to run the UI with a recorded replay;
set env (see `.env.example`) for live on-chain reads.

### Real testnet deployment (testnet only; no mainnet)

```bash
forge script script/DeployBase.s.sol       --rpc-url $BASE_SEPOLIA_RPC_URL --broadcast --private-key $DEPLOYER_KEY
forge script script/DeployUnichain.s.sol   --rpc-url $UNICHAIN_SEPOLIA_RPC_URL --broadcast --private-key $DEPLOYER_KEY
PRICE_BEACON_ADDRESS=.. POOL_BEACON_ADDRESS=.. RESCUE_GATE_ADDRESS=.. \
  forge script script/DeployReactive.s.sol --rpc-url $LASNA_RPC_URL --broadcast --private-key $REACTIVE_KEY
# then: cast send $RESCUE_GATE "setReactiveContract(address)" $REACTIVE_CONTRACT_ADDRESS --rpc-url $BASE_SEPOLIA_RPC_URL ...
# fund reactive with lREACT; open a position + fund rescue; trigger script/TriggerWick.s.sol (A on Base, B on Unichain)
```

See `.env.example`. Honest scope: **controlled testnet emitters**, **minimal local lending adapter**, **testnet only**;
two origins can share economic risk — independence shown is provenance (different chain + emitter + failure mode).

## Env

See `.env.example`. No secrets committed; server-only `DEMO_PRIVATE_KEY`/`DEMO_TOKEN` never exposed to the browser.
