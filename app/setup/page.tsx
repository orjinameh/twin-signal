"use client";

import { useCallback, useEffect, useState } from "react";
import Link from "next/link";
import type { LoopResponse } from "@/app/api/loop/route";
import { chains, BASE_SEPOLIA_CALLBACK_PROXY, UNICHAIN_SEPOLIA_CALLBACK_PROXY, SYSTEM_CONTRACT_ADDRESS, BASE_SEPOLIA_CHAIN_ID, UNICHAIN_SEPOLIA_CHAIN_ID, LASNA_CHAIN_ID } from "@/lib/chains";
import { DEFAULT_FRESHNESS_WINDOW_SECONDS } from "@/lib/freshness";
import { shortAddr, longAddr } from "@/components/helpers";

export default function SetupPage() {
  const [data, setData] = useState<LoopResponse | null>(null);
  // Explicit load state so a slow chain read is visible (and testable) instead of looking empty.
  const [loader, setLoader] = useState<"loading" | "ready" | "error">("loading");
  const [loading, setLoading] = useState(true);
  const [err, setErr] = useState<string | null>(null);

  const revalidate = useCallback(async () => {
    setLoading(true);
    setErr(null);
    try {
      const res = await fetch("/api/loop?positionId=1", { cache: "no-store" });
      if (!res.ok) throw new Error(`status ${res.status}`);
      const json = (await res.json()) as LoopResponse;
      setData(json);
      setLoader(json && json.ok !== false ? "ready" : "error");
    } catch (e) {
      setErr(e instanceof Error ? e.message : "unknown");
      setLoader("error");
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    revalidate();
  }, [revalidate]);

  const reactive = data?.reactiveContract ?? null;
  const priceBeacon = data?.originA.emitter ?? null;
  const poolBeacon = data?.originB.emitter ?? null;
  const rescueGate = data?.rescueGate ?? null;
  const positionVault = data?.positionVault ?? null;

  return (
    <main id="main" data-loop-state={loader} className="mx-auto max-w-5xl px-4 py-8 sm:px-6">
      <nav className="mb-4 text-sm"><Link href="/" className="inline-flex min-h-[var(--tap)] items-center text-text-muted hover:text-accent">← Dashboard</Link> <span className="text-text-dim">·</span> <Link href="/evidence" className="inline-flex min-h-[var(--tap)] items-center text-text-muted hover:text-accent">Evidence</Link></nav>
      <h1 className="text-[var(--fs-h1)] font-semibold">Setup &amp; proof</h1>
      <p className="mt-1 max-w-2xl text-sm text-text-muted">
        Deployed addresses, policy, native subscriptions, funding/debt, and honest labels. All reads are public; no keys.
      </p>

      <div className="mt-4 flex flex-wrap items-center gap-2">
        <button type="button" onClick={revalidate} className="inline-flex min-h-[var(--tap)] items-center rounded-md border border-border-strong px-4 text-sm hover:border-accent hover:text-accent">
          {loading ? "Refreshing…" : "Revalidate"}
        </button>
        {err && (
          <p className="rounded-md border border-danger bg-danger-wash px-3 py-2 text-xs text-danger" role="alert">
            Revalidate failed ({err}). No state was fabricated; try again.
          </p>
        )}
      </div>

      <section className="mt-6">
        <h2 className="mb-2 text-sm font-semibold">Honest scope</h2>
        <ul className="list-disc space-y-1 pl-5 text-xs text-text-muted">
          <li><strong>Minimal local lending adapter</strong>, not a production lending market.</li>
          <li><strong>Controlled testnet emitters</strong> (PriceBeacon / PoolBeacon), not trustless production oracles; real on-chain logs when configured.</li>
          <li><strong>Testnet only</strong>; no mainnet; no real funds; no keys handed over; no unlimited approval.</li>
          <li>Two origins share economic risk in this demo; independence = different chain + emitter + failure mode (provenance), not uncorrelated data.</li>
          <li>Precise claim: one chain alone cannot trigger a repay; any repay is capped on-chain and spends only a pre-funded allowance.</li>
        </ul>
      </section>

      <section className="mt-6">
        <h2 className="mb-2 text-sm font-semibold">Deployed addresses</h2>
        <Table rows={[
          ["Reactive DualOriginGate", "Lasna", LASNA_CHAIN_ID, reactive, chains.lasna.explorerAddressBase],
          ["PriceBeacon (origin A)", "Base Sepolia", BASE_SEPOLIA_CHAIN_ID, priceBeacon, chains.base.explorerAddressBase],
          ["PoolBeacon (origin B)", "Unichain Sepolia", UNICHAIN_SEPOLIA_CHAIN_ID, poolBeacon, chains.unichain.explorerAddressBase],
          ["RescueGate (destination)", "Base Sepolia", BASE_SEPOLIA_CHAIN_ID, rescueGate, chains.base.explorerAddressBase],
          ["PositionVault", "Base Sepolia", BASE_SEPOLIA_CHAIN_ID, positionVault, chains.base.explorerAddressBase],
          ["Callback proxy", "Base Sepolia", BASE_SEPOLIA_CHAIN_ID, BASE_SEPOLIA_CALLBACK_PROXY, chains.base.explorerAddressBase],
          ["Unichain callback proxy (documented; origin-only)", "Unichain Sepolia", UNICHAIN_SEPOLIA_CHAIN_ID, UNICHAIN_SEPOLIA_CALLBACK_PROXY, chains.unichain.explorerAddressBase],
          ["Reactive system contract", "Lasna", LASNA_CHAIN_ID, SYSTEM_CONTRACT_ADDRESS, chains.lasna.explorerAddressBase],
        ]} />
        <p className="mt-2 text-[11px] text-text-dim">Unconfigured addresses show “not configured”. Values are public env/chain reads only.</p>
      </section>

      <section className="mt-6">
        <h2 className="mb-2 text-sm font-semibold">Policy (on-chain)</h2>
        <Table rows={[
          ["freshness window", "—", null, fmtSec(data?.freshnessWindowSeconds ?? null, "s"), null],
          ["per-rescue cap", "—", null, `${fmtWei(data?.repayCap)} ETH`, null],
          ["daily cap", "—", null, `${fmtWei(data?.dailyCap)} ETH`, null],
          ["cooldown", "—", null, fmtSec(data?.cooldownSeconds ?? null, "s"), null],
          ["target health factor", "—", null, fmtHf(data?.targetHealthFactor), null],
          ["liquidation threshold", "—", null, "1.00", null],
          ["last rescue at", "—", null, data?.lastRescueAt ? new Date(data.lastRescueAt * 1000).toISOString() : "never", null],
          ["reactive callback proxy check", "—", null, shortAddr(data?.callbackProxy ?? BASE_SEPOLIA_CALLBACK_PROXY), null],
          ["RVM sender check", "—", null, reactive ? shortAddr(reactive) : "not configured", null],
        ]} />
      </section>

      <section className="mt-6">
        <h2 className="mb-2 text-sm font-semibold">Freshness window</h2>
        <p className="max-w-3xl text-xs text-text-muted">
          Default {DEFAULT_FRESHNESS_WINDOW_SECONDS} s = one Base Sepolia block (~2 s) plus relay and callback jitter; it is
          tunable. Missing the window fails closed: Lasna does not request a callback, and RescueGate re-checks both origin
          timestamps against Base time (30 s skew tolerance) and rejects stale delivery. A new fresh pair can retry after cooldown.
        </p>
      </section>

      <section className="mt-6">
        <h2 className="mb-2 text-sm font-semibold">Native subscriptions (declared in constructor on Lasna)</h2>
        <div className="overflow-x-auto rounded-lg border border-border">
          <table className="w-full text-xs">
            <thead className="bg-bg-elev-2 text-left text-text-dim">
              <tr><th className="p-2">origin chain</th><th className="p-2">emitter</th><th className="p-2">event (topic0)</th><th className="p-2">note</th></tr>
            </thead>
            <tbody>
              <SubRow chain={`Base Sepolia · ${BASE_SEPOLIA_CHAIN_ID}`} emitter={priceBeacon ? shortAddr(priceBeacon) : "not configured"} event="PriceUpdated(bytes32,uint256,uint256,uint256,uint256,uint256,bool)" note="origin A · subscribe(84532, PriceBeacon, topic0, ignore, ignore, ignore)" />
              <SubRow chain={`Unichain Sepolia · ${UNICHAIN_SEPOLIA_CHAIN_ID}`} emitter={poolBeacon ? shortAddr(poolBeacon) : "not configured"} event="PoolDanger(bytes32,uint256,uint256,uint256,bool)" note="origin B · subscribe(1301, PoolBeacon, topic0, ignore, ignore, ignore)" />
            </tbody>
          </table>
        </div>
        <p className="mt-2 text-[11px] text-text-dim">
          Subscription registration transaction hashes are emitted on Lasna at deploy; verify on Reactscan
          {reactive ? ` for ${shortAddr(reactive)}` : ""}. Slots keyed by keccak256(abi.encode(asset, positionId)).
        </p>
      </section>

      <section className="mt-6">
        <h2 className="mb-2 text-sm font-semibold">Funding / liveness</h2>
        <Table rows={[
          ["reactive contract debt (Lasna)", "—", null, data?.reactiveDebt ?? "unknown", null],
          ["rescue allowance (position 1)", "—", null, `${fmtWei(data?.rescueAllowance)} ETH`, null],
          ["position debt", "—", null, `${fmtWei(data?.debt)} ETH`, null],
          ["position collateral", "—", null, `${fmtWei(data?.collateral)} ETH`, null],
          ["liquidatable", "—", null, data?.liquidatable == null ? "unknown" : data.liquidatable ? "YES" : "no", null],
        ]} />
        <p className="mt-2 text-[11px] text-warn">
          A contract in debt receives nothing. Keep the reactive contract funded with lREACT and keep the recipient
          funded; check <code>SYSTEM.debt(address)</code>. No auto-refill is performed.
        </p>
      </section>

      {(data?.recorded || data?.cached) && (
        <p className="mt-5 rounded-md border border-warn bg-warn-wash px-3 py-2 text-xs text-warn" data-testid="setup-replay-banner">
          Showing {data.recorded ? "recorded replay" : "cached"} data, not live on-chain state. {data.note ?? ""}
        </p>
      )}
    </main>
  );
}

type Row = [string, string, number | null, string | null, string | null];
function Table({ rows }: { rows: Row[] }) {
  return (
    <div className="overflow-x-auto rounded-lg border border-border">
      <table className="w-full text-xs">
        <tbody>
          {rows.map((r, i) => (
            <tr key={i} className="border-b border-border/60 last:border-0">
              <td className="p-2 text-text-dim">{r[0]}</td>
              <td className="p-2 text-text-muted">{r[1]}{r[2] != null ? ` · ${r[2]}` : ""}</td>
              <td className="mono p-2 text-text">
                {r[3] == null || r[3] === "" ? <span className="text-text-dim">not configured</span> :
                  r[4] && r[3].startsWith("0x") ? <a href={`${r[4]}${r[3]}`} target="_blank" rel="noopener noreferrer" className="hover:underline" title={r[3]}>{longAddr(r[3])} ↗</a> :
                  r[3].startsWith("0x") ? <span title={r[3]}>{longAddr(r[3])}</span> : r[3]}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
function SubRow({ chain, emitter, event, note }: { chain: string; emitter: string; event: string; note: string }) {
  return (
    <tr className="border-b border-border/60 last:border-0">
      <td className="p-2">{chain}</td>
      <td className="mono p-2">{emitter}</td>
      <td className="mono p-2 break-all">{event}</td>
      <td className="p-2 text-text-muted">{note}</td>
    </tr>
  );
}

function fmtWei(v?: string | null): string { if (v == null) return "—"; const n = Number(v) / 1e18; return isFinite(n) ? n.toLocaleString(undefined, { maximumFractionDigits: 4 }) : "—"; }
function fmtHf(v?: string | null): string { if (v == null) return "1.20"; const n = Number(v) / 1e18; return isFinite(n) ? n.toFixed(2) : "1.20"; }
function fmtSec(v: number | null, suffix: string): string { return v == null ? "—" : `${v}${suffix}`; }
