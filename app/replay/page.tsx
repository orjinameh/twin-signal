"use client";

import { useState } from "react";
import Link from "next/link";
import replayFixture from "@/app/data/replay-fixture.json";
import { GateBadge } from "@/components/GateBadge";
import { n2, wei } from "@/components/replay-helpers";
import { DEFAULT_FRESHNESS_WINDOW_SECONDS } from "@/lib/freshness";

/**
 * A03 False-Wick Replay Lab (flag NEXT_PUBLIC_AMPLIFY_REPLAY_LAB).
 * Deterministic single-origin false-wick then dual-origin rescue.
 * Uses recorded testnet/local artifacts; clearly labeled "not live"; never fabricated hashes.
 */
const ENABLED = process.env.NEXT_PUBLIC_AMPLIFY_REPLAY_LAB !== "0";

export default function ReplayPage() {
  const [step, setStep] = useState<"start" | "1/2" | "2/2">("start");
  const fx = replayFixture;

  if (!ENABLED) {
    return <main id="main" className="mx-auto max-w-3xl px-4 py-8 text-sm">Replay Lab disabled.</main>;
  }

  return (
    <main id="main" className="mx-auto max-w-3xl px-4 py-8 sm:px-6">
      <nav className="mb-4 text-sm"><Link href="/" className="text-text-muted hover:text-accent">← Dashboard</Link> <span className="text-text-dim">·</span> <Link href="/evidence" className="text-text-muted hover:text-accent">Evidence</Link></nav>
      <h1 className="text-[var(--fs-h1)] font-semibold">False-Wick Replay Lab</h1>
      <p className="mt-1 text-sm text-text-muted">
        Watch one chain lie, then the second chain agree. Deterministic recorded sequence; no new on-chain authority.
      </p>

      <div className="mt-3 inline-flex items-center gap-2 rounded-md border border-warn px-3 py-1.5 text-xs text-warn" role="note">
        recorded {fx.recordedKind} · not live · no fabricated hashes
      </div>

      <div className="mt-5 rounded-lg border border-border bg-bg-elev p-4" data-testid="replay-card">
        <div className="mb-3 flex items-center justify-between gap-3">
          <GateBadge state={step === "1/2" ? "1/2_NO_ACTION" : step === "2/2" ? "2/2_RESCUED" : "IDLE"} />
          <span className="text-xs text-text-dim">{windowOrDefault(fx.freshnessWindowSeconds)}s freshness window</span>
        </div>

        {/* sequence */}
        <ol className="space-y-3 text-sm">
          <Step n={1} active={step === "1/2" || step === "2/2"} title="Origin A on Base Sepolia reports danger"
            body={`Price wick → HF ${n2(fx.healthFactorBefore)}. Badge: 1/2 — NO ACTION. No callback tx exists after the freshness window. A single chain cannot trigger a repay.`} />
          <Step n={2} active={step === "2/2"} title="Origin B on Unichain Sepolia agrees inside window"
            body={`Different chain + emitter + failure mode. Badge: 2/2 — RESCUED. One authenticated callback. Repay ${wei(fx.repayAmount)} ETH (cap ${wei(fx.repayCap)} ETH). HF ${n2(fx.healthFactorBefore)} → ${n2(fx.healthFactorAfter)}.`} />
        </ol>

      <div className="mt-4 grid grid-cols-2 gap-3 text-xs sm:grid-cols-4" data-testid="replay-stats" data-callbacks={step === "1/2" ? "0" : step === "2/2" ? "1" : "pending"}>
          <Stat k="1/2 callbacks" v={step === "1/2" || step === "2/2" ? "0" : "—"} />
          <Stat k="2/2 callbacks" v={step === "2/2" ? "1" : "0"} />
          <Stat k="HF before" v={n2(fx.healthFactorBefore)} />
          <Stat k="HF after" v={n2(fx.healthFactorAfter)} />
        </div>

        <div className="mt-4 flex flex-wrap gap-2">
          <button type="button" onClick={() => setStep("start")} className="min-h-[var(--tap)] rounded-md border border-border-strong px-3 py-2 text-sm hover:border-accent">Reset</button>
          <button type="button" data-testid="replay-false-wick" onClick={() => setStep("1/2")} className="min-h-[var(--tap)] rounded-md border border-warn px-3 py-2 text-sm text-warn hover:border-warn">Replay false wick (1/2)</button>
          <button type="button" data-testid="replay-second-origin" onClick={() => setStep("2/2")} className="min-h-[var(--tap)] rounded-md border border-accent bg-accent-wash px-3 py-2 text-sm text-accent hover:border-accent-strong">Replay second origin (2/2)</button>
        </div>
      </div>

      <p className="mt-4 text-xs text-text-dim">
        Independently callable on-chain replay: <code>forge script script/replay-false-wick.s.sol</code>. Core rescue loop
        works with <code>NEXT_PUBLIC_AMPLIFY_REPLAY_LAB=0</code>. If the freshness window is missed, the expected behavior is
        fail-closed: no callback and no repay. If a live RPC is unavailable, this recorded artifact is shown labeled
        “not live”; explorer links, when present, point to real hashes only.
      </p>
    </main>
  );
}

function Step({ n, active, title, body }: { n: number; active: boolean; title: string; body: string }) {
  return (
    <li className={`rounded-md border p-3 ${active ? "border-accent bg-accent-wash" : "border-border bg-bg-elev-2"}`}>
      <div className="flex items-center gap-2">
        <span className={`flex h-5 w-5 items-center justify-center rounded-full text-[11px] ${active ? "bg-accent text-on-accent" : "bg-bg-elev-2 text-text-dim"}`} aria-hidden="true">{n}</span>
        <span className="font-semibold">{title}</span>
      </div>
      <p className="mt-1 pl-7 text-text-muted">{body}</p>
    </li>
  );
}
function Stat({ k, v }: { k: string; v: string }) {
  return <div className="rounded-md border border-border bg-bg-elev-2 p-2"><div className="text-text-dim">{k}</div><div className="mono text-text">{v}</div></div>;
}
function windowOrDefault(v?: number | null): number { return v ?? DEFAULT_FRESHNESS_WINDOW_SECONDS; }
