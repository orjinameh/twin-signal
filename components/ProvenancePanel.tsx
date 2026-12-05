"use client";

import type { OriginView } from "@/app/api/loop/route";
import { shortAddr, shortHash } from "./helpers";
import { chains, explorerTx, reactscanTx } from "@/lib/chains";
import { DEFAULT_FRESHNESS_WINDOW_SECONDS } from "@/lib/freshness";

/**
 * A24 Dual-Provenance Panel (flag NEXT_PUBLIC_AMPLIFY_PROVENANCE).
 * Per-origin chain id, emitter, tx hash, block timestamp, freshness age,
 * danger value, "same chain/emitter?" guard. Cached fallback labeled.
 */
export function ProvenancePanel({ originA, originB, freshnessWindow, reactiveTx, recorded }: {
  originA: OriginView;
  originB: OriginView;
  freshnessWindow: number | null;
  reactiveTx: string | null;
  recorded?: boolean;
}) {
  const w = freshnessWindow ?? DEFAULT_FRESHNESS_WINDOW_SECONDS;
  const both = originA.danger && originB.danger;
  const sameChain = originA.chainId === originB.chainId;
  const sameEmitter = Boolean(originA.emitter && originB.emitter && originA.emitter.toLowerCase() === originB.emitter.toLowerCase());
  const dt = originA.timestamp != null && originB.timestamp != null ? Math.abs(originA.timestamp - originB.timestamp) : null;

  return (
    <section aria-label="Dual provenance" className="rounded-lg border border-border bg-bg-elev p-4">
      <div className="mb-3 flex items-center justify-between">
        <h2 className="text-sm font-semibold">Dual-Provenance Panel</h2>
        {recorded && <span className="rounded-md border border-warn px-2 py-0.5 text-[11px] text-warn">recorded · not live</span>}
      </div>

      <div className="grid gap-3 md:grid-cols-2">
        <ProvenanceTile o={originA} />
        <ProvenanceTile o={originB} />
      </div>

      <div className="mt-3 grid grid-cols-2 gap-2 text-xs md:grid-cols-4" data-testid="provenance-guards">
        <Guard label="different chains" ok={!sameChain} />
        <Guard label="different emitters" ok={!sameEmitter} />
        <Guard label={`|Δts| ≤ ${w}s`} ok={dt == null ? null : dt <= w} detail={dt == null ? "—" : `${dt}s`} />
        <Guard label="both danger" ok={both} />
      </div>

      <p className="mt-3 text-[11px] text-text-dim">
        Dependencies: Origin A is a controlled oracle-style emitter on Base Sepolia (Base sequencer + deployer key in this
        demo). Origin B is a controlled AMM-spot emitter on Unichain Sepolia (Unichain sequencer + deployer key in this demo).
        Shared infrastructure/economic risk is disclosed; this proves provenance, not uncorrelated production data.
      </p>

      {reactiveTx && (
        <a className="mt-3 inline-block text-xs hover:underline" href={reactscanTx(reactiveTx)} target="_blank" rel="noopener noreferrer">
          Reactive callback request on Lasna · {shortHash(reactiveTx)} ↗
        </a>
      )}
    </section>
  );
}

function ProvenanceTile({ o }: { o: OriginView }) {
  const c = o.kind === "A" ? chains.base : chains.unichain;
  return (
    <div className="rounded-md border border-border bg-bg-elev-2 p-3">
      <div className="mb-2 flex items-center justify-between">
        <span className="text-xs font-semibold">Origin {o.kind} · {c.name}</span>
        <span className={`text-[11px] ${o.danger ? "text-danger" : "text-text-dim"}`}>{o.danger ? "● DANGER" : "idle"}</span>
      </div>
      <dl className="space-y-1 text-[11px]">
        <Field k="chain id" v={String(o.chainId)} />
        <Field k="emitter" v={shortAddr(o.emitter)} title={o.emitter ?? ""} />
        <Field k="block ts" v={o.timestamp != null ? String(o.timestamp) : "—"} />
        <Field k="block" v={o.blockNumber ?? "—"} />
        {o.kind === "A" ? <Field k="price" v={fmt(o.price)} /> : <Field k="spot" v={fmt(o.price)} />}
        <Field k="danger" v={o.danger ? "true" : "false"} />
      </dl>
      {o.txHash ? (
        <a className="mt-2 inline-block text-[11px] hover:underline" href={explorerTx(o.kind === "A" ? "base" : "unichain", o.txHash)} target="_blank" rel="noopener noreferrer">
          tx {shortHash(o.txHash)} ↗
        </a>
      ) : (
        <span className="mt-2 inline-block text-[11px] text-text-dim">no tx</span>
      )}
    </div>
  );
}

function Field({ k, v, title }: { k: string; v: string; title?: string }) {
  return (
    <div className="flex justify-between gap-2">
      <span className="text-text-dim">{k}</span>
      <span className="mono text-text-muted" title={title}>{v}</span>
    </div>
  );
}
function fmt(v?: string | null): string {
  if (v == null) return "—";
  const n = Number(v) / 1e18;
  return isFinite(n) ? n.toFixed(4) : "—";
}
function Guard({ label, ok, detail }: { label: string; ok: boolean | null; detail?: string }) {
  const color = ok == null ? "text-text-dim border-border" : ok ? "text-accent border-accent" : "text-danger border-danger";
  const icon = ok == null ? "?" : ok ? "✓" : "✕";
  return (
    <div className={`rounded-md border px-2 py-1.5 ${color}`}>
      <span aria-hidden="true">{icon}</span> {label}
      {detail && <span className="ml-1 text-text-dim">{detail}</span>}
      <span className="sr-only">{ok == null ? "unknown" : ok ? "yes" : "no"}</span>
    </div>
  );
}
