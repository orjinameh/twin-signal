import { NextResponse } from "next/server";
import { createWalletClient, createPublicClient, http, type Address, type Hex } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { z } from "zod";
import { chains, addresses, PriceBeaconAbi, PoolBeaconAbi, DEMO_ASSET } from "@/lib/chains";


/**
 * Optional demo trigger (flag DEMO_TRIGGER_ENABLED). Testnet only.
 * Sends REAL transactions from a server-side testnet key to fire the two controlled
 * emitters. Never holds user keys; no unlimited approval. Writes FAIL HONESTLY.
 * Guarded by `DEMO_TOKEN` header. The key never leaves the server; never committed.
 */
const Body = z.object({
  positionId: z.number().int().nonnegative().max(1_000_000).default(1),
  wickPrice: z.string().regex(/^\d+$/).default("900000000000000000"),
  originA: z.boolean().default(true),
  originB: z.boolean().default(true),
});

const PriceBeaconEmitAbi = [
  ...PriceBeaconAbi,
  { type: "function", name: "emitPrice", stateMutability: "nonpayable",
    inputs: [
      { name: "asset", type: "bytes32" }, { name: "positionId", type: "uint256" }, { name: "price", type: "uint256" },
      { name: "collateral", type: "uint256" }, { name: "debt", type: "uint256" }, { name: "danger", type: "bool" },
    ], outputs: [] },
  { type: "function", name: "setPrice", stateMutability: "nonpayable", inputs: [{ name: "asset", type: "bytes32" }, { name: "price", type: "uint256" }], outputs: [] },
] as const;

const PoolBeaconEmitAbi = [
  ...PoolBeaconAbi,
  { type: "function", name: "emitPoolDanger", stateMutability: "nonpayable",
    inputs: [
      { name: "asset", type: "bytes32" }, { name: "positionId", type: "uint256" }, { name: "spotPrice", type: "uint256" },
      { name: "danger", type: "bool" }, { name: "reserve0", type: "uint112" }, { name: "reserve1", type: "uint112" },
    ], outputs: [] },
] as const;

export async function POST(req: Request) {
  // feature flag
  if (process.env.DEMO_TRIGGER_ENABLED !== "1") {
    return NextResponse.json({ ok: false, error: "demo trigger disabled" }, { status: 404 });
  }
  // auth
  const expected = process.env.DEMO_TOKEN;
  if (!expected) return NextResponse.json({ ok: false, error: "DEMO_TOKEN not configured" }, { status: 500 });
  if (req.headers.get("x-demo-token") !== expected) {
    return NextResponse.json({ ok: false, error: "unauthorized" }, { status: 401 });
  }
  const key = (process.env.DEMO_PRIVATE_KEY ?? process.env.DEPLOYER_KEY) as Hex | undefined;
  if (!key) return NextResponse.json({ ok: false, error: "DEMO_PRIVATE_KEY not configured (server-only; DEPLOYER_KEY fallback also empty)" }, { status: 500 });

  const priceBeacon = addresses.priceBeacon();
  const poolBeacon = addresses.poolBeacon();
  if (!priceBeacon) return NextResponse.json({ ok: false, error: "PRICE_BEACON_ADDRESS not configured" }, { status: 500 });

  let body: z.infer<typeof Body>;
  try {
    body = Body.parse(await req.json().catch(() => ({})));
  } catch (e) {
    return NextResponse.json({ ok: false, error: "invalid body", details: e instanceof z.ZodError ? e.issues : null }, { status: 400 });
  }

  const account = privateKeyToAccount(key);
  const wickPrice = BigInt(body.wickPrice);
  const positionId = BigInt(body.positionId);

  try {
    const results: { originA?: string; originB?: string } = {};

    if (body.originA) {
      const baseWallet = createWalletClient({ account, chain: undefined, transport: http(chains.base.rpcUrl) });
      const basePublic = createPublicClient({ transport: http(chains.base.rpcUrl) });
      // read live collateral/debt from vault if configured
      let collateral = 100n * 10n ** 18n;
      let debt = 80n * 10n ** 18n;
      const vault = addresses.positionVault();
      if (vault) {
        try {
          const [c, d] = await Promise.all([
            basePublic.readContract({ address: vault, abi: [{ type: "function", name: "collateralOf", stateMutability: "view", inputs: [{ type: "uint256" }], outputs: [{ type: "uint256" }] }], functionName: "collateralOf", args: [positionId] }),
            basePublic.readContract({ address: vault, abi: [{ type: "function", name: "debtOf", stateMutability: "view", inputs: [{ type: "uint256" }], outputs: [{ type: "uint256" }] }], functionName: "debtOf", args: [positionId] }),
          ]);
          collateral = c as bigint; debt = d as bigint;
        } catch { /* fall back to demo defaults; rescue re-reads on-chain */ }
      }
      // set wick price (real tx) then emit danger (real tx)
      await baseWallet.writeContract({ address: priceBeacon as Address, abi: PriceBeaconEmitAbi, functionName: "setPrice", args: [DEMO_ASSET, wickPrice], account, chain: undefined });
      const txA = await baseWallet.writeContract({
        address: priceBeacon as Address, abi: PriceBeaconEmitAbi, functionName: "emitPrice",
        args: [DEMO_ASSET, positionId, wickPrice, collateral, debt, true], account, chain: undefined,
      });
      results.originA = txA;
    }

    if (body.originB && poolBeacon) {
      const uniWallet = createWalletClient({ account, chain: undefined, transport: http(chains.unichain.rpcUrl) });
      const txB = await uniWallet.writeContract({
        address: poolBeacon as Address, abi: PoolBeaconEmitAbi, functionName: "emitPoolDanger",
        args: [DEMO_ASSET, positionId, wickPrice, true, 100n, 90n], account, chain: undefined,
      });
      results.originB = txB;
    }

    return NextResponse.json({ ok: true, results, note: "real testnet transactions submitted; verify on explorers" });
  } catch (e) {
    // writes must fail honestly
    return NextResponse.json({ ok: false, error: e instanceof Error ? e.message : "submission failed" }, { status: 502 });
  }
}
