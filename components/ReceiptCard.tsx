"use client";

import type { LoopResponse } from "@/app/api/loop/route";
import { RevealStagger, shortAddr, shortHash, wei } from "./helpers";
import { chains, explorerTx, reactscanTx } from "@/lib/chains";

function Row({ k, v, mono }: { k: string; v: React.ReactNode; mono?: boolean }) {
  return (
    <div className="flex items-baseline justify-between gap-3 border-b border-border/60 py-1.5 text-xs last:border-0" data-reveal>
      <span className="text-text-dim">{k}</span>
      <span className={`${mono ? "mono" : ""} text-right text-text`}>{v}</span>
    </div>
  );
}

export function ReceiptCard({ data }: { data: LoopResponse | null }) {
  if (!data) return null;

  const ignoredCount =
    data.singleOriginIgnoredCount ?? Number(data.sourceStatus?.lasnaSingleOriginIgnored ?? 0);
  const refusalEvidence = data.recorded
    ? "recorded replay only · not independently verified"
    : ignoredCount > 0
      ? `observed on Lasna · ${ignoredCount} SingleOriginIgnored`
      : data.gateState === "1/2_NO_ACTION"
        ? "current gate is 1/2 — no callback observed"
        : "not observed in current data";

  const receipt = {
    product: "twin-signal",
    gateState: data.gateState,
    recorded: data.recorded,
    cached: data.cached,
    singleOriginRefusalEvidence: refusalEvidence,
    singleOriginIgnoredCount: data.singleOriginIgnoredCount ?? null,
    originA: data.originA,
    originB: data.originB,
    originATx: data.originATx,
    originBTx: data.originBTx,
    callbackTx: data.callbackTx,
    reactiveTx: data.reactiveTx,
    callbackProxy: data.callbackProxy,
    reactiveContract: data.reactiveContract,
    rescueGate: data.rescueGate,
    positionVault: data.positionVault,
    repayAmount: data.repayAmount,
    repayCap: data.repayCap,
    dailyCap: data.dailyCap,
    healthFactorBefore: data.healthFactorBefore,
    healthFactorAfter: data.healthFactorAfter,
    targetHealthFactor: data.targetHealthFactor,
    tsA: data.tsA,
    tsB: data.tsB,
    executedAt: data.executedAt,
    latencyMs: data.latencyMs,
    chains: data.chains,
    note: data.note,
  };

  function download() {
    const blob = new Blob([JSON.stringify(receipt, null, 2)], { type: "application/json" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `twin-signal-receipt-${data!.originA?.kind ?? ""}${data!.callbackTx ?? "no-callback"}.json`.replace(/[^\w.-]/g, "_");
    document.body.appendChild(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);
  }

  return (
    <RevealStagger trigger={data.callbackTx ?? data.gateState} className="rounded-lg border border-border bg-bg-elev p-4">
      <div className="mb-3 flex flex-wrap items-center justify-between gap-3" data-testid="receipt-card">
        <h2 className="text-sm font-semibold">Rescue Receipt</h2>
        <div className="flex items-center gap-2">
          {data.recorded && (
            <span className="rounded-md border border-warn px-2 py-0.5 text-[11px] text-warn">recorded replay · not live</span>
          )}
          {data.cached && !data.recorded && <span className="rounded-md border border-warn px-2 py-0.5 text-[11px] text-warn">cached</span>}
          <button
            type="button"
            onClick={download}
            className="inline-flex min-h-[var(--tap)] items-center rounded-md border border-border-strong px-3 text-xs font-medium hover:border-accent hover:text-accent focus-visible:outline-none"
          >
            Export JSON
          </button>
        </div>
      </div>

      <Row k="gate state" v={data.gateState} />
      <Row k="origin A · Base" v={data.originATx ? <Link chain="base" tx={data.originATx} /> : "no tx"} mono />
      <Row k="origin B · Unichain" v={data.originBTx ? <Link chain="unichain" tx={data.originBTx} /> : "no tx"} mono />
      <Row k="callback · Base" v={data.callbackTx ? <Link chain="base" tx={data.callbackTx} /> : "no tx"} mono />
      <Row k="reactive · Lasna" v={data.reactiveTx ? <a className="hover:underline" href={reactscanTx(data.reactiveTx)} target="_blank" rel="noopener noreferrer">{shortHash(data.reactiveTx)} ↗</a> : "—"} mono />
      <Row k="repay amount" v={`${wei(data.repayAmount)} ETH`} mono />
      <Row k="per-rescue cap" v={`${wei(data.repayCap)} ETH`} mono />
      <Row k="daily cap" v={`${wei(data.dailyCap)} ETH`} mono />
      <Row k="HF before → after" v={`${hf(data.healthFactorBefore)} → ${hf(data.healthFactorAfter)}`} mono />
      <Row k="target HF" v={hf(data.targetHealthFactor)} mono />
      <Row k="origin ts A / B" v={`${data.tsA ?? "—"} / ${data.tsB ?? "—"}`} mono />
      <Row k="latency (measured)" v={data.latencyMs != null ? `${data.latencyMs} ms` : "— (live only)"} mono />
      <Row k="callback proxy" v={<span title={data.callbackProxy ?? ""}>{shortAddr(data.callbackProxy)}</span>} mono />
      <Row k="single-origin refusal" v={refusalEvidence} />
    </RevealStagger>
  );
}

function hf(v?: string | null): string {
  if (v == null) return "—";
  const n = Number(v) / 1e18;
  return isFinite(n) ? n.toFixed(4) : "—";
}

function Link({ chain, tx }: { chain: "base" | "unichain" | "lasna"; tx: string }) {
  const c = chains[chain];
  const href = chain === "lasna" ? reactscanTx(tx) : explorerTx(chain, tx);
  return (
    <a className="hover:underline" href={href} target="_blank" rel="noopener noreferrer" title={tx}>
      {c.name} {shortHash(tx)} ↗
    </a>
  );
}
