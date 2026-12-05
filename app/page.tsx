"use client";

import { useCallback, useEffect, useState } from "react";
import Link from "next/link";
import type { LoopResponse, OriginView } from "@/app/api/loop/route";
import { GateBadge, type GateState } from "@/components/GateBadge";
import { OriginPanel, wei } from "@/components/OriginPanel";
import { AgreementMoment } from "@/components/AgreementMoment";
import { useNow } from "@/components/useNow";
import { ReceiptCard } from "@/components/ReceiptCard";
import { ProvenancePanel } from "@/components/ProvenancePanel";
import { Logo } from "@/components/Logo";
import { chains, explorerTx, reactscanTx, BASE_SEPOLIA_CALLBACK_PROXY, SYSTEM_CONTRACT_ADDRESS } from "@/lib/chains";
import { DEFAULT_FRESHNESS_WINDOW_SECONDS } from "@/lib/freshness";

const AMPLIFY_PROVENANCE = process.env.NEXT_PUBLIC_AMPLIFY_PROVENANCE !== "0";
const AMPLIFY_RECEIPT = process.env.NEXT_PUBLIC_AMPLIFY_RECEIPT !== "0";
const AMPLIFY_REPLAY_LAB = process.env.NEXT_PUBLIC_AMPLIFY_REPLAY_LAB !== "0";

const EMPTY_A: OriginView = { kind: "A", chainId: 84532, chainName: chains.base.name, emitter: null, txHash: null, blockNumber: null, timestamp: null, danger: false, price: null, extra: {}, sourceStatus: "no_events" };
const EMPTY_B: OriginView = { kind: "B", chainId: 1301, chainName: chains.unichain.name, emitter: null, txHash: null, blockNumber: null, timestamp: null, danger: false, price: null, extra: {}, sourceStatus: "no_events" };

export default function Home() {
  const [data, setData] = useState<LoopResponse | null>(null);
  // Explicit load state so a slow chain read is visible (and testable) instead of looking empty.
  const [loader, setLoader] = useState<"loading" | "ready" | "error">("loading");
  const [loading, setLoading] = useState(true);
  const [err, setErr] = useState<string | null>(null);
  const now = useNow(500);

  const load = useCallback(async () => {
    try {
      const res = await fetch("/api/loop?positionId=1", { cache: "no-store" });
      if (!res.ok) throw new Error(`status ${res.status}`);
      const json = (await res.json()) as LoopResponse;
      setData(json);
      setErr(null);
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
    load();
    const t = setInterval(load, 2000);
    return () => { clearInterval(t); };
  }, [load]);

  const gateState: GateState = data?.gateState ?? "IDLE";
  const originA = data?.originA ?? EMPTY_A;
  const originB = data?.originB ?? EMPTY_B;
  const windowSeconds = data?.freshnessWindowSeconds ?? DEFAULT_FRESHNESS_WINDOW_SECONDS;
  const agreed = gateState === "2/2_RESCUED";
  const hf = num(data?.healthFactor);
  const hfAfter = num(data?.healthFactorAfter);
  const hfDisplay = hfAfter ?? hf;
  const capEth = data?.repayCap ? wei(data.repayCap) : null;

  return (
    <main id="main" data-loop-state={loader} className="mx-auto max-w-6xl px-4 py-8 sm:px-6">
      {/* header + promise */}
      <header className="mb-6">
        <div className="mb-3 flex items-center justify-between gap-3">
          <span className="inline-flex items-center gap-2 text-sm font-semibold tracking-tight">
            <Logo /> twin-signal
          </span>
          <nav aria-label="Primary" className="flex items-center gap-1 text-sm">
            <Link href="/replay" className="inline-flex min-h-[var(--tap)] items-center rounded-md px-3 text-text-muted hover:text-accent">Replay</Link>
            <Link href="/setup" className="inline-flex min-h-[var(--tap)] items-center rounded-md px-3 text-text-muted hover:text-accent">Setup</Link>
            <Link href="/evidence" className="inline-flex min-h-[var(--tap)] items-center rounded-md px-3 text-text-muted hover:text-accent">Evidence</Link>
          </nav>
        </div>
        <h1 className="max-w-3xl text-[var(--fs-h1)] font-semibold leading-[var(--lh-tight)] sm:text-2xl">
          Two independent chains must agree before anything touches your position.
        </h1>
        <p className="mt-2 max-w-2xl text-text-muted" data-testid="claim">
          <strong className="text-text">One chain alone cannot trigger a repay.</strong> A Reactive contract on Lasna
          subscribes to two independent origins; an authenticated callback rescues a lending position from a price wick
          with a capped partial repay only when <em>both</em> report danger inside a {windowSeconds}s freshness window.
          Any repay is limited on-chain by per-rescue{capEth ? ` (${capEth} ETH)` : ""} and daily caps and spends only a
          borrower-pre-funded rescue allowance.
        </p>
        <p className="mt-2 max-w-2xl text-xs text-text-dim">
          Borrowers are liquidated by short wicks that reverse minutes later; native contracts cannot self-trigger, and
          keeper automation adds trust and infrastructure that can be switched off. Track:{" "}
          <span className="text-text-muted">Every Second Counts</span>.
        </p>
        <div className="mt-4 flex flex-wrap gap-2">
          <Link href="/replay" className="inline-flex min-h-[var(--tap)] items-center rounded-md border border-accent bg-accent-wash px-4 text-sm font-semibold text-accent hover:border-accent-strong">
            Run the 30-second proof
          </Link>
          <Link href="/setup" className="inline-flex min-h-[var(--tap)] items-center rounded-md border border-border-strong px-4 text-sm font-medium text-text-muted hover:border-accent hover:text-accent">
            Setup &amp; trust model
          </Link>
          <Link href="/evidence" className="inline-flex min-h-[var(--tap)] items-center rounded-md border border-border-strong px-4 text-sm font-medium text-text-muted hover:border-accent hover:text-accent">
            Evidence · no wallet needed
          </Link>
        </div>
      </header>

      {/* honest status */}
      <div className="mb-5 flex flex-wrap items-center gap-2 text-xs" data-testid="scope-pills">
        <Pill>testnet only</Pill>
        <Pill>controlled emitters</Pill>
        <Pill>minimal lending adapter</Pill>
        {data?.recorded && <Pill tone="warn">recorded replay · not live</Pill>}
        {data?.cached && <Pill tone="warn">cached · labeled</Pill>}
        {data?.sourceStatus && Object.values(data.sourceStatus).some((s) => s === "rpc_unavailable") && <Pill tone="warn">RPC unavailable</Pill>}
      </div>

      {/* the two-origin meter + gate */}
      <AgreementMoment active={agreed}>
        <section aria-label="Two-origin agreement meter" className="mb-5 rounded-xl border border-border bg-bg-elev p-5" data-agree-root data-testid="agreement-meter">
          <h2 className="sr-only">Two-origin agreement meter</h2>
          <div className="grid items-center gap-4 md:grid-cols-[1fr_auto_1fr]">
            <div data-agree><OriginPanel o={originA} freshnessWindow={windowSeconds} explorerBase={chains.base.explorerTxBase} now={now} /></div>

            <div className="flex flex-col items-center justify-center gap-2 px-2" data-agree>
              <svg width="120" height="24" viewBox="0 0 120 24" aria-hidden="true" className="overflow-visible">
                <line data-link x1="0" y1="12" x2="120" y2="12" stroke={agreed ? "var(--accent)" : "var(--border-strong)"} strokeWidth="2" strokeDasharray="4 4" />
              </svg>
              <GateBadge state={gateState} />
              <Freshness window={windowSeconds} a={originA} b={originB} now={now} />
              <span className="text-[11px] uppercase tracking-wide text-text-dim">gate on Lasna</span>
            </div>

            <div data-agree><OriginPanel o={originB} freshnessWindow={windowSeconds} explorerBase={chains.unichain.explorerTxBase} now={now} /></div>
          </div>

          {gateState === "1/2_NO_ACTION" && (
            <p className="mt-4 rounded-md border border-warn bg-warn-wash px-3 py-2 text-xs text-warn" role="status">
              1/2 — NO ACTION. A single origin cannot trigger a repay. Waiting for a different chain + emitter to agree
              inside {windowSeconds}s. No callback has fired. If the window is missed, the gate fails closed: nothing happens.
            </p>
          )}
          {gateState === "STALE" && (
            <p className="mt-4 rounded-md border border-warn bg-warn-wash px-3 py-2 text-xs text-warn" role="status">
              STALE — the freshness window was missed. The safe behavior is no callback and no repay; a new fresh pair can
              retry after cooldown.
            </p>
          )}
          {gateState === "IDLE" && (
            <p className="mt-4 rounded-md border border-border bg-bg-elev-2 px-3 py-2 text-xs text-text-dim">
              IDLE — waiting for a first danger report. Nothing has fired; this is not an error.
            </p>
          )}
        </section>
      </AgreementMoment>

      {/* headline metrics */}
      <section aria-label="Position state" className="mb-5 grid gap-3 sm:grid-cols-2 lg:grid-cols-4" data-testid="metrics">
        <Metric label="Health Factor" value={hfDisplay != null ? hfDisplay.toFixed(4) : "—"} sub={`target ${num(data?.targetHealthFactor)?.toFixed(2) ?? "1.20"}`} accent={hfDisplay != null && hfDisplay >= (num(data?.targetHealthFactor) ?? 1.2)} loading={loading} />
        <Metric label="HF before → after" value={data?.healthFactorBefore ? `${n2(data.healthFactorBefore)} → ${n2(data.healthFactorAfter)}` : "—"} sub="measured on-chain when live" loading={loading} />
        <Metric label="Repay (capped)" value={data?.repayAmount ? `${wei(data.repayAmount)} ETH` : "—"} sub={`cap ${data?.repayCap ? wei(data.repayCap) : "—"} · daily ${data?.dailyCap ? wei(data.dailyCap) : "—"}`} loading={loading} />
        <Metric label="Latency (measured)" value={data?.latencyMs != null ? `${data.latencyMs} ms` : "—"} sub="origin → callback; live only" loading={loading} />
      </section>

      {/* explorer links */}
      <section aria-label="Explorer proof" className="mb-5 flex flex-wrap gap-2 text-xs" data-testid="explorer-proof">
        <LinkChip label="Origin A tx" href={data?.originATx ? explorerTx("base", data.originATx) : null} chain={chains.base.name} />
        <LinkChip label="Origin B tx" href={data?.originBTx ? explorerTx("unichain", data.originBTx) : null} chain={chains.unichain.name} />
        <LinkChip label="Callback tx" href={data?.callbackTx ? explorerTx("base", data.callbackTx) : null} chain={chains.base.name} />
        <LinkChip label="Reactive tx" href={data?.reactiveTx ? reactscanTx(data.reactiveTx) : null} chain={chains.lasna.name} />
      </section>

      {err && (
        <div className="mb-5 rounded-md border border-danger bg-danger-wash px-3 py-2 text-xs text-danger" role="alert">
          Could not reach /api/loop ({err}). Showing last known state; nothing is fabricated.
          <button type="button" onClick={load} className="ml-2 inline-flex min-h-[var(--tap)] items-center rounded-md border border-danger px-3 align-middle text-danger hover:border-accent hover:text-accent">
            Retry now
          </button>
        </div>
      )}

      {/* amplifiers */}
      {AMPLIFY_PROVENANCE && (
        <div className="mb-5" data-testid="provenance-wrap">
          <ProvenancePanel originA={originA} originB={originB} freshnessWindow={windowSeconds} reactiveTx={data?.reactiveTx ?? null} recorded={data?.recorded} />
        </div>
      )}

      {AMPLIFY_RECEIPT && data && (
        <div className="mb-5"><ReceiptCard data={data} /></div>
      )}

      {AMPLIFY_REPLAY_LAB && (
        <section aria-label="False-Wick Replay Lab" className="mb-5 rounded-lg border border-border bg-bg-elev p-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div>
              <h2 className="text-sm font-semibold">False-Wick Replay Lab</h2>
              <p className="text-xs text-text-dim">Deterministic single-origin → dual-origin sequence. Watch refusal before rescue.</p>
            </div>
            <Link href="/replay" className="inline-flex min-h-[var(--tap)] items-center rounded-md border border-border-strong px-3 text-xs font-medium hover:border-accent hover:text-accent">Open Replay ↗</Link>
          </div>
        </section>
      )}

      {/* freshness window justification */}
      <section aria-label="Freshness window" className="mb-5 rounded-lg border border-border bg-bg-elev p-4 text-xs">
        <h2 className="mb-1 text-sm font-semibold">Why {windowSeconds}s, and what if it is missed?</h2>
        <p className="text-text-muted">
          The default window is tunable. The 5 s default covers one Base Sepolia block (~2 s) plus relay and callback
          jitter, while still rejecting sequential manual sends (a 9 s-apart pair fails). The second
          origin is configured on a faster chain. The window is not the only check: Lasna requires |tsA−tsB| ≤ window and the
          Base destination re-checks both timestamps against its own clock (30 s skew tolerance, 35 s relay budget).
          If the window is missed, the safe behavior is
          <strong> do nothing</strong>: no callback, no repay, state reads STALE, and only a new fresh pair can retry after cooldown.
        </p>
      </section>

      {/* trust model */}
      <section aria-label="Trust model" className="mb-5 rounded-lg border border-border bg-bg-elev p-4" data-testid="trust-model">
        <h2 className="mb-2 text-sm font-semibold">Trust model</h2>
        <div className="overflow-x-auto rounded-md border border-border">
          <table className="w-full min-w-[720px] text-xs">
            <thead className="bg-bg-elev-2 text-left text-text-dim">
              <tr><th className="p-2">component</th><th className="p-2">who controls it</th><th className="p-2">what it can do</th><th className="p-2">what it cannot do</th></tr>
            </thead>
            <tbody>
              <TrustRow c="Borrower / position owner" w="the wallet that opened the position" can="open the position, pre-fund a capped rescue allowance" cannot="force a callback or bypass two-origin agreement" />
              <TrustRow c="Origin A · PriceBeacon on Base Sepolia" w="controlled testnet deployer in this demo" can="emit an oracle-style danger report" cannot="move funds or trigger a repay by itself" />
              <TrustRow c="Origin B · PoolBeacon on Unichain Sepolia" w="controlled testnet deployer in this demo" can="emit an AMM-spot danger report from a different chain" cannot="move funds or trigger a repay by itself" />
              <TrustRow c="DualOriginGate on Reactive Lasna" w="Reactive subscriptions + this contract logic" can="request one callback only after two fresh independent danger reports" cannot="hold user funds or spend the allowance directly" />
              <TrustRow c="RescueGate on Base Sepolia" w="authenticated callback delivery" can="repay min(needed, cap) from the pre-funded allowance after proxy/RVM/freshness checks" cannot="pull collateral, exceed caps, or accept a UI call" />
              <TrustRow c="Reactive Network + callback proxy" w="Reactive protocol infrastructure" can="deliver origin events and the callback" cannot="forge destination authorization: proxy + injected RVM sender are checked" />
              <TrustRow c="This UI" w="public RPC reads" can="show state, receipts, and labeled recorded replay" cannot="authorize rescue or fabricate a callback" />
            </tbody>
          </table>
        </div>
        <p className="mt-2 text-[11px] text-text-dim">
          Independence disclosure: in this demo both emitters are controlled and can share economic risk. The independence
          proven is provenance — different chain, emitter, and failure mode — not proof of uncorrelated production data.
        </p>
      </section>

      {/* hard questions */}
      <section aria-label="Hard questions" className="mb-8 grid gap-3 md:grid-cols-2 text-xs">
        <Faq q="What if the relay stalls?" a="It fails closed. No fresh second origin inside the window means no callback; the destination also re-checks timestamps and rejects stale delivery." />
        <Faq q="What if both origins are wrong at the same time?" a="That is the residual risk of any two-source design. In this demo the emitters are controlled; in production they should be independent oracles/liquidity sources. Caps, cooldown, daily limit, and pre-funded allowance bound the blast radius." />
        <Faq q="Who pays for the rescue gas?" a="The Reactive contract must be funded with lREACT and must not be in debt; the borrower pre-funds the rescue allowance repaid on Base. The UI does not auto-refill anything." />
        <Faq q="Why partial repay instead of full?" a="The rescue spends only min(neededToReachTargetHF, cap): enough to restore target health factor, not a blank check." />
      </section>

      {/* safety properties */}
      <section aria-label="Safety properties" className="mb-8 grid gap-3 sm:grid-cols-2 lg:grid-cols-3 text-xs" data-testid="safety">
        <Safety title="Two-origin agreement is authorization" body="Callback only when a different chain + different emitter reports danger for the same key inside the window." />
        <Safety title="Authenticated callback" body={`RescueGate requires msg.sender == ${shortProxy(BASE_SEPOLIA_CALLBACK_PROXY)} and injected RVM sender == our reactive contract.`} />
        <Safety title="Capped, non-custodial" body="amount = min(neededToReachTargetHF, cap); per-rescue + daily caps; cooldown; pre-funded allowance; no keys, no unlimited approval." />
        <Safety title="Freshness re-checked twice" body="Reactive enforces |tsA−tsB| ≤ window; destination re-checks both timestamps against its own clock and fails closed on a miss." />
        <Safety title="No self-trigger needed" body={`Reactive Network watches origins and delivers the callback; no keeper, no bridge. System contract ${shortProxy(SYSTEM_CONTRACT_ADDRESS)}.`} />
        <Safety title="No fake success" body="No callback without a real on-chain RescueExecuted; live tx hashes + measured latency; cached/recorded fallbacks are labeled." />
      </section>

      <footer className="border-t border-border pt-4 text-[11px] text-text-dim" data-testid="limits-footer">
        <p>
          Minimal lending adapter, not a production lending market. Controlled testnet emitters, not trustless oracles.
          In this demo both origins can share economic risk; independence shown is <em>provenance</em> (different chain +
          emitter + failure mode), not proof of uncorrelated data. No mainnet. No real funds.
        </p>
      </footer>
    </main>
  );
}

function Freshness({ window, a, b, now }: { window: number; a: OriginView; b: OriginView; now: number }) {
  const latest = Math.max(a.timestamp ?? 0, b.timestamp ?? 0);
  const anyTs = (a.timestamp ?? b.timestamp) != null;
  const age = anyTs ? Math.max(0, now - latest) : null;
  const remaining = age != null ? Math.max(0, window - age) : null;
  const ratio = remaining != null ? Math.max(0, Math.min(1, remaining / window)) : 0;
  const color = remaining != null && remaining <= 0.6 ? "bg-danger" : remaining != null && remaining <= 1.5 ? "bg-warn" : "bg-accent";
  return (
    <div className="w-32" aria-label={`freshness ${remaining != null ? remaining.toFixed(1) : "unknown"} of ${window} seconds`}>
      <div className="h-1.5 w-full overflow-hidden rounded-full bg-bg-elev-2" role="progressbar" aria-valuenow={Math.round(ratio * 100)} aria-valuemin={0} aria-valuemax={100}>
        <div className={`h-full origin-left ${color} transition-transform duration-150`} style={{ transform: `scaleX(${ratio})` }} />
      </div>
      <div className="mt-1 text-center text-[10px] text-text-dim">
        {remaining != null ? `${remaining.toFixed(1)}s / ${window}s` : `— / ${window}s`}
      </div>
    </div>
  );
}

function Metric({ label, value, sub, accent, loading }: { label: string; value: string; sub?: string; accent?: boolean; loading?: boolean }) {
  return (
    <div className="rounded-lg border border-border bg-bg-elev p-4">
      <div className="text-[11px] uppercase tracking-wide text-text-dim">{label}</div>
      {loading ? (
        <div className="skeleton mt-2 h-7 w-24" aria-hidden="true" />
      ) : (
        <div className={`mono mt-1 text-xl font-semibold ${accent ? "text-accent" : "text-text"}`}>{value}</div>
      )}
      {sub && <div className="mt-1 text-[11px] text-text-dim">{sub}</div>}
    </div>
  );
}

function LinkChip({ label, href, chain }: { label: string; href: string | null; chain: string }) {
  if (!href) {
    return <span className="inline-flex min-h-[var(--tap)] items-center gap-1.5 rounded-md border border-border px-3 py-1.5 text-text-dim" aria-disabled="true">{label}: no tx</span>;
  }
  return (
    <a href={href} target="_blank" rel="noopener noreferrer" className="inline-flex min-h-[var(--tap)] items-center gap-1.5 rounded-md border border-border-strong px-3 py-1.5 hover:border-accent hover:text-accent" title={href}>
      <span className="text-text-muted">{label}</span> <span className="text-text-dim">{chain}</span> ↗
      <span className="sr-only">opens explorer in new tab</span>
    </a>
  );
}

function Safety({ title, body }: { title: string; body: string }) {
  return (
    <div className="rounded-lg border border-border bg-bg-elev p-3">
      <div className="mb-1 font-semibold text-text">{title}</div>
      <div className="text-text-muted">{body}</div>
    </div>
  );
}

function TrustRow({ c, w, can, cannot }: { c: string; w: string; can: string; cannot: string }) {
  return (
    <tr className="border-b border-border/60 last:border-0 align-top">
      <td className="p-2 font-medium text-text">{c}</td>
      <td className="p-2 text-text-muted">{w}</td>
      <td className="p-2 text-text-muted">{can}</td>
      <td className="p-2 text-text-muted">{cannot}</td>
    </tr>
  );
}

function Faq({ q, a }: { q: string; a: string }) {
  return (
    <div className="rounded-lg border border-border bg-bg-elev p-3">
      <div className="mb-1 font-semibold text-text">{q}</div>
      <div className="text-text-muted">{a}</div>
    </div>
  );
}

function Pill({ children, tone }: { children: React.ReactNode; tone?: "warn" }) {
  const cls = tone === "warn" ? "border-warn text-warn" : "border-border text-text-muted";
  return <span className={`inline-flex items-center rounded-full border px-2.5 py-0.5 ${cls}`}>{children}</span>;
}

function shortProxy(a: string): string { return a.length > 12 ? `${a.slice(0, 6)}…${a.slice(-4)}` : a; }
function num(v?: string | null): number | null { if (v == null) return null; const n = Number(v) / 1e18; return isFinite(n) ? n : null; }
function n2(v?: string | null): string { const n = num(v); return n == null ? "—" : n.toFixed(4); }
