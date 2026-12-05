"use client";

import type { OriginView } from "@/app/api/loop/route";
import { shortAddr, shortHash, wei } from "./helpers";
import { DEFAULT_FRESHNESS_WINDOW_SECONDS } from "@/lib/freshness";

export { shortAddr, shortHash, wei };

export function OriginPanel({ o, freshnessWindow, explorerBase, now }: { o: OriginView; freshnessWindow: number | null; explorerBase: string; now: number }) {
  const kindLabel = o.kind === "A" ? "Origin A" : "Origin B";
  const chainRole = o.kind === "A" ? "oracle report" : "AMM spot";
  const w = freshnessWindow ?? DEFAULT_FRESHNESS_WINDOW_SECONDS;
  const ageSec = o.timestamp != null ? Math.max(0, now - o.timestamp) : null;
  const fresh = ageSec != null ? ageSec <= w : null;
  const lit = o.danger;
  const dotColor = lit ? "bg-danger" : "bg-idle";
  const borderColor = lit ? "border-danger" : "border-border";

  return (
    <section
      aria-label={`${kindLabel} on ${o.chainName}`}
      className={`rounded-lg border ${borderColor} bg-bg-elev p-4 transition-colors`}
    >
      <header className="mb-3 flex items-center justify-between gap-2">
        <div className="flex items-center gap-2">
          <span className={`h-2.5 w-2.5 rounded-full ${dotColor}`} aria-hidden="true" />
          <h3 className="text-sm font-semibold">
            {kindLabel} · {o.kind === "A" ? "Base" : "Unichain"}
          </h3>
        </div>
        <span className="rounded-md border border-border px-2 py-0.5 text-[11px] uppercase tracking-wide text-text-muted">
          {o.chainName}
        </span>
      </header>

      <dl className="grid grid-cols-2 gap-x-3 gap-y-1.5 text-xs">
        <dt className="text-text-dim">chain id</dt>
        <dd className="mono text-text-muted">{o.chainId}</dd>
        <dt className="text-text-dim">emitter</dt>
        <dd className="mono text-text-muted" title={o.emitter ?? ""}>{shortAddr(o.emitter)}</dd>
        <dt className="text-text-dim">role</dt>
        <dd className="text-text-muted">{chainRole}</dd>
        <dt className="text-text-dim">status</dt>
        <dd className={lit ? "text-danger" : "text-text-dim"}>
          {lit ? "● DANGER" : o.sourceStatus === "no_events" ? "no danger event" : o.sourceStatus}
        </dd>
        <dt className="text-text-dim">price</dt>
        <dd className="mono text-text-muted">{wei(o.price)}</dd>
        {o.kind === "A" && (
          <>
            <dt className="text-text-dim">collateral</dt>
            <dd className="mono text-text-muted">{wei((o.extra?.collateral as string) ?? null)}</dd>
            <dt className="text-text-dim">debt</dt>
            <dd className="mono text-text-muted">{wei((o.extra?.debt as string) ?? null)}</dd>
          </>
        )}
        <dt className="text-text-dim">age</dt>
        <dd className={`mono ${fresh === false ? "text-warn" : "text-text-muted"}`}>
          {ageSec == null ? "—" : `${ageSec}s / ${w}s`}
        </dd>
      </dl>

      <div className="mt-3 flex items-center justify-between text-[11px]">
        {o.txHash ? (
          <a
            href={`${explorerBase}${o.txHash}`}
            target="_blank"
            rel="noopener noreferrer"
            className="mono truncate underline-offset-2 hover:underline"
            title={o.txHash}
          >
            tx {shortHash(o.txHash)} ↗
          </a>
        ) : (
          <span className="text-text-dim">no tx yet</span>
        )}
        <span className="text-text-dim">block {o.blockNumber ?? "—"}</span>
      </div>
      {o.sourceStatus === "rpc_unavailable" && (
        <p className="mt-2 text-[11px] text-warn" role="alert">
          RPC unavailable for this chain; showing last known / recorded data where available.
        </p>
      )}
    </section>
  );
}
