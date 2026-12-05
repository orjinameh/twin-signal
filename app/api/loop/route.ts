import { NextResponse } from "next/server";
import { createPublicClient, http, parseAbiItem, type PublicClient, type Address } from "viem";
import { z } from "zod";
import {
  chains,
  addresses,
  PositionVaultAbi,
  RescueGateAbi,
  DualOriginGateAbi,
  PSystemAbi,
  SYSTEM_CONTRACT_ADDRESS,
  BASE_SEPOLIA_CALLBACK_PROXY,
  LASNA_CHAIN_ID,
  BASE_SEPOLIA_CHAIN_ID,
  UNICHAIN_SEPOLIA_CHAIN_ID,
  DEMO_ASSET,
} from "@/lib/chains";
import { DEFAULT_FRESHNESS_WINDOW_SECONDS } from "@/lib/freshness";
import replayFixture from "@/app/data/replay-fixture.json";


const PositionIdSchema = z.coerce.number().int().nonnegative().max(1_000_000);

const PRICE_UPDATED = parseAbiItem(
  "event PriceUpdated(bytes32 indexed asset,uint256 indexed positionId,uint256 price,uint256 collateral,uint256 debt,uint256 timestamp,bool danger)",
);
const POOL_DANGER = parseAbiItem(
  "event PoolDanger(bytes32 indexed asset,uint256 indexed positionId,uint256 spotPrice,uint256 timestamp,bool danger)",
);
const RESCUE_EXECUTED = parseAbiItem(
  "event RescueExecuted(uint256 indexed positionId,uint256 amount,uint256 healthFactorBefore,uint256 healthFactorAfter,uint256 tsA,uint256 tsB,uint256 executedAt,uint256 reactive)",
);
const ORIGIN_RECORDED = parseAbiItem(
  "event OriginRecorded(bytes32 indexed key,bytes32 indexed asset,uint256 indexed positionId,uint256 chainId,address emitter,uint256 ts,uint8 count)",
);
const CALLBACK_REQUESTED = parseAbiItem(
  "event CallbackRequested(bytes32 indexed key,uint256 indexed positionId,uint256 destChain,address destination,uint256 repayAmount)",
);
const SINGLE_ORIGIN_IGNORED = parseAbiItem(
  "event SingleOriginIgnored(bytes32 indexed key,uint256 chainId,address emitter)",
);

export interface OriginView {
  kind: "A" | "B";
  chainId: number;
  chainName: string;
  emitter: string | null;
  txHash: string | null;
  blockNumber: string | null;
  timestamp: number | null; // emitted ts
  danger: boolean;
  price: string | null; // wei-scale 1e18
  extra: Record<string, string | number | boolean | null>;
  sourceStatus: "ok" | "rpc_unavailable" | "not_configured" | "no_events" | "recorded";
  recorded?: boolean;
}

export interface LoopResponse {
  ok: boolean;
  empty: boolean;
  cached: boolean;
  recorded: boolean; // recorded testnet/local replay, not live
  note: string | null;
  gateState: "IDLE" | "1/2_NO_ACTION" | "2/2_RESCUED" | "STALE";
  freshnessWindowSeconds: number | null;
  originA: OriginView;
  originB: OriginView;
  healthFactor: string | null;
  healthFactorBefore: string | null;
  healthFactorAfter: string | null;
  targetHealthFactor: string | null;
  liquidatable: boolean | null;
  neededToReachTargetHF: string | null;
  rescueAllowance: string | null;
  debt: string | null;
  collateral: string | null;
  repayCap: string | null;
  dailyCap: string | null;
  cooldownSeconds: number | null;
  lastRescueAt: number | null;
  // callback + latency
  originATx: string | null;
  originBTx: string | null;
  callbackTx: string | null;
  reactiveTx: string | null; // Lasna callback request tx if derivable
  repayAmount: string | null;
  latencyMs: number | null; // measured origin->callback
  tsA: number | null;
  tsB: number | null;
  executedAt: number | null;
  // liveness
  reactiveContract: string | null;
  rescueGate: string | null;
  positionVault: string | null;
  callbackProxy: string | null;
  reactiveDebt: string | null;
  singleOriginIgnoredCount: number | null;
  sourceStatus: Record<string, string>;
  chains: { lasna: number; base: number; unichain: number };
}

function emptyOrigin(kind: "A" | "B", chainId: number, chainName: string): OriginView {
  return {
    kind,
    chainId,
    chainName,
    emitter: null,
    txHash: null,
    blockNumber: null,
    timestamp: null,
    danger: false,
    price: null,
    extra: {},
    sourceStatus: "not_configured",
  };
}

function baseResponse(): LoopResponse {
  return {
    ok: true,
    empty: true,
    cached: false,
    recorded: false,
    note: null,
    gateState: "IDLE",
    freshnessWindowSeconds: null,
    originA: emptyOrigin("A", BASE_SEPOLIA_CHAIN_ID, chains.base.name),
    originB: emptyOrigin("B", UNICHAIN_SEPOLIA_CHAIN_ID, chains.unichain.name),
    healthFactor: null,
    healthFactorBefore: null,
    healthFactorAfter: null,
    targetHealthFactor: null,
    liquidatable: null,
    neededToReachTargetHF: null,
    rescueAllowance: null,
    debt: null,
    collateral: null,
    repayCap: null,
    dailyCap: null,
    cooldownSeconds: null,
    lastRescueAt: null,
    originATx: null,
    originBTx: null,
    callbackTx: null,
    reactiveTx: null,
    repayAmount: null,
    latencyMs: null,
    tsA: null,
    tsB: null,
    executedAt: null,
    reactiveContract: null,
    rescueGate: null,
    positionVault: null,
    callbackProxy: BASE_SEPOLIA_CALLBACK_PROXY,
    reactiveDebt: null,
    singleOriginIgnoredCount: null,
    sourceStatus: {},
    chains: { lasna: LASNA_CHAIN_ID, base: BASE_SEPOLIA_CHAIN_ID, unichain: UNICHAIN_SEPOLIA_CHAIN_ID },
  };
}

function client(rpcUrl: string): PublicClient {
  return createPublicClient({ transport: http(rpcUrl, { timeout: 15_000, retryCount: 2 }) });
}

/**
 * Fetch the most recent matching logs.
 *
 * Public testnet RPCs cap the block span of `eth_getLogs` (Base Sepolia 200 blocks,
 * Unichain 1000) and rate-limit bursts, so we tile a lookback window into chunks and
 * request them concurrently in small waves, newest first. When `anchors` are given
 * (deployment/run blocks from env), those blocks are probed directly so a recorded
 * run stays discoverable long after it scrolls out of the moving window.
 * Returns [] when nothing is found, which the caller reports honestly as `no_events`.
 */
async function recentLogs(
  c: PublicClient,
  filter: Omit<Parameters<PublicClient["getLogs"]>[0], "fromBlock" | "toBlock">,
  chunkSize = 800n,
  maxChunks = 8,
  anchors: number[] = [],
): Promise<unknown[]> {
  let head: bigint;
  try {
    head = await c.getBlockNumber();
  } catch {
    return [];
  }

  // Anchored probes first: they are stable and cheap, and make the demo deterministic.
  for (const anchor of anchors) {
    const centre = BigInt(anchor);
    const from = centre > 100n ? centre - 100n : 0n;
    const to = centre + 100n >= head ? head : centre + 100n;
    try {
      const logs = (await c.getLogs({ ...filter, fromBlock: from, toBlock: to })) as unknown[];
      if (logs.length > 0) return logs;
    } catch {
      /* fall through to the moving window */
    }
  }

  let size = chunkSize;
  for (let attempt = 0; attempt < 2; attempt++) {
    const ranges: Array<{ from: bigint; to: bigint }> = [];
    for (let i = 0; i < maxChunks; i++) {
      const to = head - BigInt(i) * size;
      if (to < size) break;
      ranges.push({ from: to - size + 1n, to });
    }
    if (ranges.length === 0) return [];

    // Small waves keep us under per-second request limits.
    const hits: Array<{ block: bigint; logs: unknown[] }> = [];
    let rejected = 0;
    for (let i = 0; i < ranges.length; i += 3) {
      const wave = ranges.slice(i, i + 3);
      const results = await Promise.allSettled(
        wave.map((r) => c.getLogs({ ...filter, fromBlock: r.from, toBlock: r.to })),
      );
      results.forEach((r, j) => {
        if (r.status === "fulfilled") {
          if (r.value.length > 0) hits.push({ block: wave[j].to, logs: r.value as unknown[] });
        } else {
          rejected += 1;
        }
      });
    }
    if (hits.length > 0) {
      hits.sort((a, b) => (a.block > b.block ? -1 : 1));
      return hits[0].logs;
    }
    // Nothing found and the provider rejected ranges: shrink the chunk and retry once.
    if (rejected === 0) return [];
    size = size >= 200n ? 200n : 50n;
  }
  return [];
}


/** Pick the emit recorded at `ts` by the gate; falls back to the newest one. */
function pickLegAtTs<T extends { args: Record<string, unknown> }>(logs: T[], ts: unknown): T | undefined {
  if (logs.length === 0) return undefined;
  if (ts == null) return undefined;
  const want = Number(ts);
  if (!Number.isFinite(want)) return undefined;
  return logs.find((l) => Number(l.args.timestamp) === want);
}

// Env override mirrors .env.example NEXT_PUBLIC_FRESHNESS_WINDOW; fallback is the shipped 5 s.
const DEFAULT_WINDOW_SECONDS = Number(process.env.NEXT_PUBLIC_FRESHNESS_WINDOW ?? DEFAULT_FRESHNESS_WINDOW_SECONDS);

/** Optional recorded-run block anchors (see docs/ONCHAIN.md); keeps a demo discoverable. */
function anchorBlocks(...names: string[]): number[] {
  const out: number[] = [];
  for (const n of names) {
    const raw = process.env[n];
    const v = raw ? Number(raw) : NaN;
    if (Number.isFinite(v) && v > 0) out.push(v);
  }
  return out;
}

const ANCHORS = {
  base: anchorBlocks("ORIGIN_A_BLOCK", "CALLBACK_BLOCK"),
  unichain: anchorBlocks("ORIGIN_B_BLOCK"),
  lasna: anchorBlocks("REACTIVE_BLOCK"),
};

export async function GET(req: Request) {
  const url = new URL(req.url);
  const positionIdParsed = PositionIdSchema.safeParse(url.searchParams.get("positionId") ?? "1");
  const positionId = BigInt(positionIdParsed.success ? positionIdParsed.data : 1);

  const reactive = addresses.reactive();
  const priceBeacon = addresses.priceBeacon();
  const poolBeacon = addresses.poolBeacon();
  const rescueGate = addresses.rescueGate();
  const vault = addresses.positionVault();

  const resp = baseResponse();
  resp.callbackProxy = addresses.callbackProxy();
  resp.reactiveContract = reactive;
  resp.rescueGate = rescueGate;
  resp.positionVault = vault;

  const anyConfigured = Boolean(priceBeacon || poolBeacon || rescueGate || vault || reactive);
  if (!anyConfigured) {
    // No contracts configured: honest recorded replay (labeled, never fabricated) + pointer.
    return NextResponse.json({
      ...baseResponse(),
      ...replayFixture,
      ok: true,
      empty: false,
      cached: true,
      recorded: true,
      note:
        "No contracts configured. Showing recorded replay (not live on-chain data), clearly labeled. Set NEXT_PUBLIC_PRICE_BEACON_ADDRESS / POOL_BEACON_ADDRESS / RESCUE_GATE_ADDRESS / POSITION_VAULT_ADDRESS / REACTIVE_CONTRACT_ADDRESS for live reads, or open /replay.",
      originA: { ...emptyOrigin("A", BASE_SEPOLIA_CHAIN_ID, chains.base.name), ...(replayFixture.originA as object), sourceStatus: "recorded" },
      originB: { ...emptyOrigin("B", UNICHAIN_SEPOLIA_CHAIN_ID, chains.unichain.name), ...(replayFixture.originB as object), sourceStatus: "recorded" },
      callbackProxy: addresses.callbackProxy(),
      chains: resp.chains,
      sourceStatus: { cached: "no contracts configured" },
    });
  }

  const baseClient = client(chains.base.rpcUrl);
  const uniClient = client(chains.unichain.rpcUrl);
  const lasnaClient = client(chains.lasna.rpcUrl);

  let baseOk = true;
  let uniOk = true;
  let lasnaOk = true;

  try { await baseClient.getBlockNumber(); } catch { baseOk = false; }
  try { await uniClient.getBlockNumber(); } catch { uniOk = false; }
  try { await lasnaClient.getBlockNumber(); } catch { lasnaOk = false; }

  resp.sourceStatus = {
    base: baseOk ? "ok" : "rpc_unavailable",
    unichain: uniOk ? "ok" : "rpc_unavailable",
    lasna: lasnaOk ? "ok" : "rpc_unavailable",
  };

  // ---- read vault state ----
  if (vault && baseOk) {
    try {
      const [hf, debt, collateral, allowance, liquidatable, needed, target] = await Promise.all([
        baseClient.readContract({ address: vault, abi: PositionVaultAbi, functionName: "healthFactor", args: [positionId] }).catch(() => null),
        baseClient.readContract({ address: vault, abi: PositionVaultAbi, functionName: "debtOf", args: [positionId] }).catch(() => null),
        baseClient.readContract({ address: vault, abi: PositionVaultAbi, functionName: "collateralOf", args: [positionId] }).catch(() => null),
        baseClient.readContract({ address: vault, abi: PositionVaultAbi, functionName: "rescueAllowanceOf", args: [positionId] }).catch(() => null),
        baseClient.readContract({ address: vault, abi: PositionVaultAbi, functionName: "liquidatable", args: [positionId] }).catch(() => null),
        baseClient.readContract({ address: vault, abi: PositionVaultAbi, functionName: "neededToReachTargetHF", args: [positionId] }).catch(() => null),
        baseClient.readContract({ address: vault, abi: PositionVaultAbi, functionName: "targetHealthFactor", args: [] }).catch(() => null),
      ]);
      resp.healthFactor = hf != null ? String(hf) : null;
      resp.debt = debt != null ? String(debt) : null;
      resp.collateral = collateral != null ? String(collateral) : null;
      resp.rescueAllowance = allowance != null ? String(allowance) : null;
      resp.liquidatable = liquidatable != null ? Boolean(liquidatable) : null;
      resp.neededToReachTargetHF = needed != null ? String(needed) : null;
      resp.targetHealthFactor = target != null ? String(target) : null;
    } catch {
      resp.sourceStatus.vault = "rpc_unavailable";
    }
  }

  // ---- rescue gate config + lastRescueAt ----
  if (rescueGate && baseOk) {
    try {
      const [repayCap, dailyCap, cooldown, windowSeconds, lastRescueAt] = await Promise.all([
        baseClient.readContract({ address: rescueGate, abi: RescueGateAbi, functionName: "repayCap" }).catch(() => null),
        baseClient.readContract({ address: rescueGate, abi: RescueGateAbi, functionName: "dailyCap" }).catch(() => null),
        baseClient.readContract({ address: rescueGate, abi: RescueGateAbi, functionName: "cooldown" }).catch(() => null),
        baseClient.readContract({ address: rescueGate, abi: RescueGateAbi, functionName: "freshnessWindow" }).catch(() => null),
        baseClient.readContract({ address: rescueGate, abi: RescueGateAbi, functionName: "lastRescueAt", args: [positionId] }).catch(() => null),
      ]);
      resp.repayCap = repayCap != null ? String(repayCap) : null;
      resp.dailyCap = dailyCap != null ? String(dailyCap) : null;
      resp.cooldownSeconds = cooldown != null ? Number(cooldown) : null;
      resp.lastRescueAt = lastRescueAt != null ? Number(lastRescueAt) : null;
      resp.freshnessWindowSeconds = windowSeconds != null ? Number(windowSeconds) : DEFAULT_WINDOW_SECONDS;
    } catch {
      resp.freshnessWindowSeconds = DEFAULT_WINDOW_SECONDS;
    }
  } else {
    resp.freshnessWindowSeconds = DEFAULT_WINDOW_SECONDS;
  }

  // ---- rescue events (callback on Base) ----
  let lastRescue: { args: Record<string, unknown>; transactionHash: `0x${string}` } | null = null;
  if (rescueGate && baseOk) {
    const logs = (await recentLogs(
      baseClient,
      { address: rescueGate, event: RESCUE_EXECUTED, args: { positionId } },
      200n,
      10,
      ANCHORS.base,
    )) as Array<{ args: Record<string, unknown>; transactionHash: `0x${string}` }>;
    lastRescue = logs[logs.length - 1] ?? null;
  }

  // ---- origin events ----
  if (priceBeacon && baseOk) {
    const logs = (await recentLogs(
      baseClient,
      { address: priceBeacon, event: PRICE_UPDATED, args: { asset: DEMO_ASSET, positionId } },
      200n,
      10,
      ANCHORS.base,
    )) as Array<{ args: Record<string, unknown>; transactionHash: `0x${string}`; blockNumber: bigint }>;
    const dangerLogs = logs.filter((l) => l.args.danger === true);
    // Prefer the emit whose source timestamp the gate recorded in RescueExecuted:
    // a later duplicate of the same leg did not cause the callback.
    const last = pickLegAtTs(dangerLogs, lastRescue?.args?.tsA) ?? dangerLogs[dangerLogs.length - 1];
    resp.originA = {
      kind: "A",
      chainId: BASE_SEPOLIA_CHAIN_ID,
      chainName: chains.base.name,
      emitter: priceBeacon,
      txHash: last?.transactionHash ?? null,
      blockNumber: last?.blockNumber != null ? String(last.blockNumber) : null,
      timestamp: last?.args.timestamp != null ? Number(last.args.timestamp) : null,
      danger: Boolean(last?.args.danger),
      price: last?.args.price != null ? String(last.args.price) : null,
      extra: {
        collateral: last?.args.collateral != null ? String(last.args.collateral) : null,
        debt: last?.args.debt != null ? String(last.args.debt) : null,
      },
      sourceStatus: last ? "ok" : "no_events",
    };
    resp.originATx = resp.originA.txHash;
  } else {
    resp.originA.sourceStatus = baseOk ? "not_configured" : "rpc_unavailable";
    resp.originA.emitter = priceBeacon;
  }

  if (poolBeacon && uniOk) {
    const logs = (await recentLogs(
      uniClient,
      { address: poolBeacon, event: POOL_DANGER, args: { asset: DEMO_ASSET, positionId } },
      1000n,
      4,
      ANCHORS.unichain,
    )) as Array<{ args: Record<string, unknown>; transactionHash: `0x${string}`; blockNumber: bigint }>;
    const dangerLogs = logs.filter((l) => l.args.danger === true);
    const last = pickLegAtTs(dangerLogs, lastRescue?.args?.tsB) ?? dangerLogs[dangerLogs.length - 1];
    resp.originB = {
      kind: "B",
      chainId: UNICHAIN_SEPOLIA_CHAIN_ID,
      chainName: chains.unichain.name,
      emitter: poolBeacon,
      txHash: last?.transactionHash ?? null,
      blockNumber: last?.blockNumber != null ? String(last.blockNumber) : null,
      timestamp: last?.args.timestamp != null ? Number(last.args.timestamp) : null,
      danger: Boolean(last?.args.danger),
      price: last?.args.spotPrice != null ? String(last.args.spotPrice) : null,
      extra: {},
      sourceStatus: last ? "ok" : "no_events",
    };
    resp.originBTx = resp.originB.txHash;
  } else {
    resp.originB.sourceStatus = uniOk ? "not_configured" : "rpc_unavailable";
    resp.originB.emitter = poolBeacon;
  }

  if (lastRescue) {
    const a = lastRescue.args;
    resp.callbackTx = lastRescue.transactionHash;
    resp.repayAmount = a.amount != null ? String(a.amount) : null;
    resp.healthFactorBefore = a.healthFactorBefore != null ? String(a.healthFactorBefore) : null;
    resp.healthFactorAfter = a.healthFactorAfter != null ? String(a.healthFactorAfter) : null;
    resp.tsA = a.tsA != null ? Number(a.tsA) : null;
    resp.tsB = a.tsB != null ? Number(a.tsB) : null;
    resp.executedAt = a.executedAt != null ? Number(a.executedAt) : null;
    if (resp.executedAt != null && resp.tsB != null) {
      // measured end-to-end latency from last origin ts to callback ts (seconds -> ms)
      const originMax = Math.max(resp.tsA ?? resp.tsB, resp.tsB);
      resp.latencyMs = Math.max(0, (resp.executedAt - originMax) * 1000);
    }
  }

  // ---- Lasna reactive events (callback requested + origin recorded) ----
  if (reactive && lasnaOk) {
    const [originLogs, cbLogs, ignoredLogs] = await Promise.all([
      recentLogs(lasnaClient, { address: reactive, event: ORIGIN_RECORDED }, 1000n, 4, ANCHORS.lasna),
      recentLogs(lasnaClient, { address: reactive, event: CALLBACK_REQUESTED }, 1000n, 4, ANCHORS.lasna),
      recentLogs(lasnaClient, { address: reactive, event: SINGLE_ORIGIN_IGNORED }, 1000n, 4, ANCHORS.lasna),
    ]);
    const lastCb = (cbLogs as Array<{ transactionHash: `0x${string}` }>)[cbLogs.length - 1];
    if (lastCb) resp.reactiveTx = lastCb.transactionHash;
    resp.sourceStatus.lasnaOriginRecorded = String(originLogs.length);
    resp.sourceStatus.lasnaCallbackRequested = String(cbLogs.length);
    resp.sourceStatus.lasnaSingleOriginIgnored = String(ignoredLogs.length);
    resp.singleOriginIgnoredCount = ignoredLogs.length;
    // reactive debt
    try {
      const debt = await lasnaClient.readContract({
        address: SYSTEM_CONTRACT_ADDRESS as Address,
        abi: PSystemAbi,
        functionName: "debt",
        args: [reactive as Address],
      });
      resp.reactiveDebt = String(debt);
    } catch {
      resp.reactiveDebt = null;
    }
  }

  // read freshness window from reactive if present
  if (reactive && lasnaOk && !resp.freshnessWindowSeconds) {
    try {
      const w = await lasnaClient.readContract({ address: reactive, abi: DualOriginGateAbi, functionName: "freshnessWindow" });
      resp.freshnessWindowSeconds = Number(w);
    } catch { /* keep default */ }
  }

  // ---- derive gate state ----
  const windowSeconds = resp.freshnessWindowSeconds ?? DEFAULT_WINDOW_SECONDS;
  resp.freshnessWindowSeconds = windowSeconds;
  const now = Math.floor(Date.now() / 1000);

  if (resp.callbackTx) {
    resp.gateState = "2/2_RESCUED";
  } else if (resp.originA.danger || resp.originB.danger) {
    const a = resp.originA.danger ? resp.originA : null;
    const b = resp.originB.danger ? resp.originB : null;
    const both = a && b;
    const fresh = both
      ? Math.abs((a!.timestamp ?? 0) - (b!.timestamp ?? 0)) <= windowSeconds
      : true;
    const ageOk = (o: OriginView | null) => o == null || (o.timestamp != null && now - o.timestamp <= windowSeconds + 5);
    // NOTE: 2/2_RESCUED is only claimed above when a real RescueExecuted callback exists.
    // Two danger origins without a delivered callback are still only authorization, not rescue.
    if (a || b) {
      resp.gateState = "1/2_NO_ACTION";
      // both origins inside window but callback not yet observed: still honestly pending, not "rescued"
      if (both && fresh && ageOk(a) && ageOk(b)) resp.gateState = "1/2_NO_ACTION";
      // stale single origin
      const onlyTs = (a ?? b)?.timestamp ?? null;
      if (onlyTs != null && now - onlyTs > windowSeconds + 5 && !both) resp.gateState = "STALE";
    }
  } else {
    resp.gateState = "IDLE";
  }

  resp.empty =
    !resp.originA.txHash && !resp.originB.txHash && !resp.callbackTx && !resp.healthFactor;

  // ---- honest cached fallback: labeled recorded replay, NEVER fabricated live ----
  if (!resp.originA.txHash && !resp.originB.txHash && !resp.callbackTx && resp.empty) {
    const cachedSource = !baseOk && !uniOk && !lasnaOk ? "all RPC unavailable" : "no live events";
    return NextResponse.json({
      ...baseResponse(),
      ...replayFixture,
      ok: true,
      empty: false,
      cached: true,
      recorded: true,
      note: `Showing recorded replay (not live on-chain data): ${cachedSource}. Cached receipts are labeled; no live tx hashes are fabricated.`,
      callbackProxy: addresses.callbackProxy(),
      reactiveContract: reactive ?? replayFixture.reactiveContract ?? null,
      sourceStatus: { ...resp.sourceStatus, cached: cachedSource },
      chains: resp.chains,
    });
  }

  return NextResponse.json(resp);
}

