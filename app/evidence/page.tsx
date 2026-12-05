import fs from "node:fs";
import path from "node:path";
import type { Metadata } from "next";
import Link from "next/link";
import { Logo } from "@/components/Logo";
import { shortAddr, shortHash, longAddr, longHash } from "@/components/helpers";
import { VerifyBlock, type VerifySpec } from "@/components/VerifyBlock";
import { LoopsSummary } from "@/components/LoopsSummary";

export const metadata: Metadata = {
  title: "twin-signal — evidence",
  description:
    "A walletless, keyless evidence page for the twin-signal testnet run: every deployed address, origin, reaction and callback tx, with the negative cases and measured latency.",
};

// Committed at build time: no env vars, no RPC, no wallet needed to render.
const EVIDENCE_PATH = path.join(process.cwd(), "public", "evidence", "run.json");
const VERIFY_PATH = path.join(process.cwd(), "public", "evidence", "verify.json");

interface ChainEvidence {
  key: string;
  name: string;
  chainId: number;
  rpc: string;
  explorerTx: string;
  explorerAddress: string;
}
interface ContractEvidence {
  name: string;
  role: string;
  chain: string;
  address: string;
  deployTx: string;
}
interface WiringEvidence {
  name: string;
  chain: string;
  tx: string;
}
interface SetupStep {
  step: string;
  tx: string;
}
interface OriginLeg {
  chain: string;
  tx: string | null;
  block?: number;
  blockTs?: number;
}
interface RescueExecuted {
  positionId: number;
  amount: string;
  amountFormula: string;
  healthFactorBefore: string;
  healthFactorAfter: string;
  tsA: number;
  tsB: number;
  executedAt: number;
  reactive: string;
}
interface RefusalTx {
  tx: string;
  block: number;
  leg: string;
  log: string;
}
interface Scenario {
  id: string;
  kind: "negative" | "positive";
  title: string;
  result: string;
  narrative: string;
  originA: OriginLeg | null;
  originB?: OriginLeg | null;
  deltaSeconds?: number;
  windowSeconds?: number;
  refusalReason?: string;
  refusalTxs?: RefusalTx[];
  executions?: number;
  reactiveTx: string | null;
  reactiveTxNote?: string;
  reactiveDetail?: string;
  flowNote: string;
  callbackTx: string | null;
  callbackDetail?: string;
  callbackProxy?: string;
  callbackFrom?: string;
  destinationDetail?: string;
  rescueExecuted?: RescueExecuted;
  vaultAfter?: Record<string, string | number | boolean>;
  retryStack?: Record<string, string>;
  link?: { label: string; href: string };
}
interface LatencyRow {
  scenario: string;
  tsA: number;
  tsB: number;
  executedAt: number;
  latencySeconds: number;
}
interface Evidence {
  label: string;
  runDate: string;
  scope: string;
  signer: string;
  chains: ChainEvidence[];
  systemContract: string;
  contracts: ContractEvidence[];
  wiring: WiringEvidence[];
  position: { id: number; asset: string; setup: SetupStep[]; afterWick: Record<string, string | number | boolean> };
  scenarios: Scenario[];
  latency: {
    sampleCount: number;
    failedAttempts: number;
    definition: string;
    unit: string;
    rows: LatencyRow[];
    refusals: { scenarios: number; callbacks: number };
    callbacks?: number;
    relay?: { requestsAccepted: number; requestsExecuted: number; note: string };
    corroboration: string;
  };
  verification: Record<string, string>;
  retryAttempts?: Array<{ id: string; result: string; reason: string; latencySample: boolean }>;
  stateAtRecording: Record<string, unknown>;
  sources: { onchainRun: string; verify: string; note: string };
}

/**
 * The Base block of the RescueExecuted receipt for `callbackTx`, read from the verified-loops
 * overlay (public/evidence/loops.json) that LoopsSummary renders. Returns null when the file is
 * not present; it never invents a number.
 */
function readVerifiedLoopBlock(callbackTx: string): number | null {
  try {
    const file = path.join(process.cwd(), "public", "evidence", "loops.json");
    const doc = JSON.parse(fs.readFileSync(file, "utf8")) as { loops?: Array<{ callbackTx?: string; block?: number }> };
    const hit = doc.loops?.find((l) => (l.callbackTx || "").toLowerCase() === callbackTx.toLowerCase());
    return typeof hit?.block === "number" ? hit.block : null;
  } catch {
    return null;
  }
}

export default function EvidencePage() {
  const data = JSON.parse(fs.readFileSync(EVIDENCE_PATH, "utf8")) as Evidence;
  const verify = JSON.parse(fs.readFileSync(VERIFY_PATH, "utf8")) as VerifySpec;
  const chainOf = (key: string) => data.chains.find((c) => c.key === key);
  const txUrl = (key: string, tx: string) => `${chainOf(key)?.explorerTx ?? ""}${tx}`;
  const addrUrl = (key: string, a: string) => `${chainOf(key)?.explorerAddress ?? ""}${a}`;

  return (
    <main id="main" className="mx-auto max-w-6xl px-4 py-8 sm:px-6">
      <header className="mb-6">
        <div className="mb-3 flex items-center justify-between gap-3">
          <span className="inline-flex items-center gap-2 text-sm font-semibold tracking-tight">
            <Logo /> twin-signal
          </span>
          <nav aria-label="Primary" className="flex flex-wrap items-center gap-1 text-sm">
            <Link href="/" className="inline-flex min-h-[var(--tap)] items-center rounded-md px-3 text-text-muted hover:text-accent">Dashboard</Link>
            <Link href="/replay" className="inline-flex min-h-[var(--tap)] items-center rounded-md px-3 text-text-muted hover:text-accent">Replay</Link>
            <Link href="/setup" className="inline-flex min-h-[var(--tap)] items-center rounded-md px-3 text-text-muted hover:text-accent">Setup</Link>
          </nav>
        </div>
        <h1 className="text-[var(--fs-h1)] font-semibold leading-[var(--lh-tight)]">Evidence</h1>
        <p className="mt-2 max-w-3xl text-text-muted">
          Every address and transaction hash below is copied from the recorded run on{" "}
          <span className="mono text-text">{data.runDate}</span>. Nothing here is recomputed, estimated or invented.
          This page renders from a committed JSON file: <strong className="text-text">no wallet, no API key, no live RPC</strong>.
          Open any link in an explorer to check it yourself.
        </p>
        <div className="mt-3 flex flex-wrap items-center gap-2 text-xs">
          <Pill>{data.scope}</Pill>
          <Pill>recorded run · not a live query</Pill>
          <Pill>{data.scenarios.filter((s) => s.kind === "negative").length} negative cases</Pill>
          <Pill>latency sample n={data.latency.sampleCount}</Pill>
        </div>
        <p className="mt-3 text-xs text-text-dim">
          {data.retryAttempts?.length
            ? <>Retry attempts after the certified loop ({data.retryAttempts.map((r) => `${r.id}: ${r.result}`).join("; ")}). </>
            : null}
          <Link href="#verify" className="text-accent hover:underline">Skip to the two-minute verification commands →</Link>
        </p>
      </header>

      {/* the agreed run, front and center */}
      <PositiveSummary data={data} txUrl={txUrl} />

      {/* all verified loops, read back from chain (2026-12-05 overlay) */}
      <LoopsSummary />

      {/* deployed addresses */}
      <Section title="Deployed contracts" subtitle="Each address was read back from an RPC after deployment." testId="evidence-contracts">
        <div className="overflow-x-auto rounded-lg border border-border">
          <table className="w-full min-w-[680px] text-xs">
            <thead className="bg-bg-elev-2 text-left text-text-dim">
              <tr>
                <th className="p-2">contract</th>
                <th className="p-2">chain</th>
                <th className="p-2">address</th>
                <th className="p-2">deploy tx</th>
              </tr>
            </thead>
            <tbody>
              {data.contracts.map((c) => {
                const ch = chainOf(c.chain);
                return (
                  <tr key={c.address} className="border-b border-border/60 align-top last:border-0">
                    <td className="p-2">
                      <div className="font-medium text-text">{c.name}</div>
                      <div className="text-[11px] text-text-dim">{c.role}</div>
                    </td>
                    <td className="p-2 text-text-muted">{ch ? `${ch.name} · ${ch.chainId}` : c.chain}</td>
                    <td className="mono p-2">
                      <a href={addrUrl(c.chain, c.address)} target="_blank" rel="noopener noreferrer" className="hover:underline" title={c.address}>
                        {longAddr(c.address)} ↗
                      </a>
                    </td>
                    <td className="mono p-2">
                      <a href={txUrl(c.chain, c.deployTx)} target="_blank" rel="noopener noreferrer" className="hover:underline" title={c.deployTx}>
                        {longHash(c.deployTx)} ↗
                      </a>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
        <p className="mt-2 text-[11px] text-text-dim">
          Reactive system contract on Lasna:{" "}
          <a href={addrUrl("lasna", data.systemContract)} target="_blank" rel="noopener noreferrer" className="mono hover:underline">{shortAddr(data.systemContract)}</a>
          {" · "}signer (public): <span className="mono">{shortAddr(data.signer)}</span>
        </p>
      </Section>

      {/* per-scenario traces */}
      <Section title="Request trace, per scenario" subtitle="Origin A → origin B → Reactive reaction on Lasna → authenticated callback on Base." testId="evidence-scenarios">
        <div className="space-y-3">
          {data.scenarios.map((s) => (
            <ScenarioCard key={s.id} s={s} chainOf={chainOf} txUrl={txUrl} />
          ))}
        </div>
      </Section>

      {/* latency */}
      <Section title="Measured latency" subtitle="How the number was measured, next to the number." testId="evidence-latency">
        <div className="rounded-lg border border-border bg-bg-elev p-4">
          <dl className="grid gap-2 text-xs sm:grid-cols-2">
            <Row k="Definition" v={data.latency.definition} mono />
            <Row k="Sample count" v={`n = ${data.latency.sampleCount} (successful agreement loop) · failed attempts: ${data.latency.failedAttempts}`} />
            <Row k="Unit" v={data.latency.unit} />
            <Row k="Refusals" v={`${data.latency.refusals.scenarios} negative scenarios, ${data.latency.refusals.callbacks} callbacks`} />
            <Row k="Callbacks" v={`${data.latency.callbacks ?? 1} authenticated callback across all recorded scenarios`} />
            {data.latency.relay ? (
              <Row
                k="Callback relay"
                v={`${data.latency.relay.requestsExecuted} of ${data.latency.relay.requestsAccepted} dispatched requests executed \u00b7 ${data.latency.relay.note}`}
              />
            ) : null}
          </dl>
          <div className="mt-3 overflow-x-auto rounded-md border border-border">
            <table className="w-full min-w-[560px] text-xs">
              <thead className="bg-bg-elev-2 text-left text-text-dim">
                <tr>
                  <th className="p-2">scenario</th>
                  <th className="p-2">tsA</th>
                  <th className="p-2">tsB</th>
                  <th className="p-2">executedAt</th>
                  <th className="p-2">latency (s)</th>
                </tr>
              </thead>
              <tbody>
                {data.latency.rows.map((r) => (
                  <tr key={r.scenario} className="border-b border-border/60 last:border-0">
                    <td className="p-2 text-text-muted">{r.scenario}</td>
                    <td className="mono p-2">{r.tsA}</td>
                    <td className="mono p-2">{r.tsB}</td>
                    <td className="mono p-2">{r.executedAt}</td>
                    <td className="mono p-2 font-semibold text-accent">{r.latencySeconds}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <p className="mt-2 text-[11px] text-text-dim">
            n = {data.latency.sampleCount} is {data.latency.sampleCount === 1 ? "a single recorded agreement loop" : "a small set of recorded agreement loops"}, not a statistical distribution.
            More loops were not obtainable: each gate's Lasna subscriptions read Active at registration and went false
            within about 5–12 minutes, so later emits produced no reaction at all. {data.latency.corroboration}
          </p>
        </div>
      </Section>

      {/* wiring + position setup, collapsed reference */}
      <Section title="Wiring and position setup" subtitle="Supporting transactions for the recorded run." testId="evidence-supporting">
        <div className="grid gap-3 md:grid-cols-2">
          <div className="rounded-lg border border-border bg-bg-elev p-3">
            <h3 className="mb-2 text-xs font-semibold text-text">Wiring / funding</h3>
            <ul className="space-y-1 text-xs">
              {data.wiring.map((w, i) => (
                <li key={w.tx ? `w-${w.tx}` : `w-${i}`} className="flex flex-wrap items-baseline justify-between gap-2">
                  <span className="text-text-muted">{w.name}</span>
                  <a href={txUrl(w.chain, w.tx)} target="_blank" rel="noopener noreferrer" className="mono text-accent hover:underline" title={w.tx}>{shortHash(w.tx)} ↗</a>
                </li>
              ))}
            </ul>
          </div>
          <div className="rounded-lg border border-border bg-bg-elev p-3">
            <h3 className="mb-2 text-xs font-semibold text-text">Position {data.position.id}</h3>
            <ul className="space-y-1 text-xs">
              {data.position.setup.map((p, i) => (
                <li key={p.tx ? `s-${p.tx}` : `s-${p.step}-${i}`} className="flex flex-wrap items-baseline justify-between gap-2">
                  <span className="text-text-muted">{p.step}</span>
                  <a href={txUrl("base", p.tx)} target="_blank" rel="noopener noreferrer" className="mono text-accent hover:underline" title={p.tx}>{shortHash(p.tx)} ↗</a>
                </li>
              ))}
            </ul>
          </div>
        </div>
      </Section>

      {/* live values, labelled as moving */}
      <Section title="State at recording time" subtitle="Live reads that move as the testnet advances — pinned to nothing, shown for honesty." testId="evidence-state">
        <div className="rounded-lg border border-border bg-bg-elev p-4 text-xs">
          <p className="mb-2 text-text-muted">{String(data.stateAtRecording["note"])}</p>
          <dl className="grid gap-2 sm:grid-cols-2">
            <Row k="Gate debt at run" v={String(data.stateAtRecording["gateDebtAtRun"])} mono />
            <Row k="Gate debt (read for this page)" v={`${String(data.stateAtRecording["gateDebtWei"])} wei — the gate is in debt now`} mono />
            <Row k="Gate lREACT balance" v={String(data.stateAtRecording["gateBalanceLreact"])} mono />
            <Row k="Vault debt / allowance (position 1)" v={`${String(data.stateAtRecording["vaultDebtWei"])} / ${String(data.stateAtRecording["vaultAllowanceWei"])} wei`} mono />
            <Row k="Live health factor" v={String(data.stateAtRecording["liveHealthFactor"])} />
          </dl>
          <p className="mt-2 text-[11px] text-warn">
            Open liveness limitation: the recorded runs above were made when the gate held a working lREACT
            balance. That state has since drifted and this page does not re-read it live. Nothing here changes
            any hash above — they are mined — but reproducing a fresh pair depends on the gate being funded.
            Note that `SYSTEM.debt` is a fee ledger, not a gate lock: a reaction can succeed and still leave
            debt recorded (we observed `pay()` reverting while the reaction succeeded), so do not read a
            non-zero debt figure as proof that callbacks are blocked.
          </p>
        </div>
      </Section>

      <VerifyBlock spec={verify} />

      <Section title="Check results recorded with the run" subtitle="Run from the project directory on the recorded tree." testId="evidence-checks">
        <div className="overflow-x-auto rounded-lg border border-border">
          <table className="w-full text-xs">
            <tbody>
              {Object.entries(data.verification).map(([k, v], i) => (
                <tr key={`${k}-${i}`} className="border-b border-border/60 last:border-0">
                  <td className="p-2 text-text-dim">{k}</td>
                  <td className="mono p-2 text-text">{v}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </Section>

      <footer className="mt-8 border-t border-border pt-4 text-[11px] text-text-dim">
        <p>
          {data.sources.note} Full record: <span className="mono">{data.sources.onchainRun}</span>. Commands: <span className="mono">{data.sources.verify}</span>.
        </p>
        <p className="mt-1">Testnet only. No mainnet. No real funds. This page does not read your wallet and has no write path.</p>
      </footer>
    </main>
  );
}

function PositiveSummary({ data, txUrl }: { data: Evidence; txUrl: (k: string, t: string) => string }) {
  const p = data.scenarios.find((s) => s.kind === "positive");
  const r = p?.rescueExecuted;
  if (!p || !r) return null;
  // The callback block is read back from the verified-loops table (loops.json, built from the
  // receipt), never typed into run.json by hand.
  const positiveBlock = p.callbackTx ? readVerifiedLoopBlock(p.callbackTx) : null;
  return (
    <Section title="The agreement loop" subtitle={p.narrative} testId="evidence-positive">
      <div className="grid gap-3 lg:grid-cols-[1fr_auto_1fr] lg:items-stretch">
        <LegCard title="Origin A" chain="Base Sepolia" chainId={84532} tx={p.originA?.tx ?? null} blockTs={p.originA?.blockTs ?? null} href={p.originA?.tx ? txUrl("base", p.originA.tx) : null} tone="danger" />
        <div className="flex flex-col items-center justify-center rounded-xl border border-accent bg-accent-wash px-4 py-3 text-center" data-testid="evidence-gate">
          <div className="text-[11px] uppercase tracking-wide text-accent">2/2 · agreement</div>
          <div className="text-sm font-semibold text-text">gate on Lasna</div>
          <a href={p.reactiveTx ? txUrl("lasna", p.reactiveTx) : undefined} target="_blank" rel="noopener noreferrer" className="mono mt-1 text-[11px] text-accent hover:underline">
            reaction tx ↗
          </a>
          <span className="mt-1 text-[10px] text-text-dim">{p.reactiveDetail}</span>
        </div>
        <LegCard title="Callback" chain="Base Sepolia" chainId={84532} tx={p.callbackTx} blockTs={r.executedAt} href={p.callbackTx ? txUrl("base", p.callbackTx) : null} tone="accent" />
        {positiveBlock ? (
          <div className="lg:col-span-3">
            <Stat k="callback block" v={String(positiveBlock)} accent sub="Base Sepolia · RescueExecuted receipt" />
          </div>
        ) : null}
        <div className="lg:col-span-3 grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
          <Stat k="repay" v={`${r.amount} ETH`} sub={r.amountFormula} />
          <Stat k="health factor" v={`${r.healthFactorBefore} → ${r.healthFactorAfter}`} sub={`target ${r.healthFactorAfter}`} />
          <Stat k="latency" v={`${r.executedAt - Math.max(r.tsA, r.tsB)} s`} sub="executedAt − max(tsA, tsB)" accent />
          <Stat k="rescues" v={`${p.vaultAfter?.["gateNonce"] ?? 1}`} sub={`dailySpent ${p.vaultAfter?.["dailySpent"] ?? "—"}`} />
        </div>
        <p className="lg:col-span-3 text-[11px] text-text-dim">
          Callback delivered through proxy <span className="mono">{shortAddr(p.callbackProxy)}</span>
          {p.callbackFrom ? <> (tx <code>from</code> = <span className="mono">{shortAddr(p.callbackFrom)}</span>)</> : null}.
          Vault after: debt {String(p.vaultAfter?.["debt"])}, allowance {String(p.vaultAfter?.["allowance"])}, liquidatable {String(p.vaultAfter?.["liquidatable"])}.
        </p>
      </div>
    </Section>
  );
}

function ScenarioCard({
  s,
  chainOf,
  txUrl,
}: {
  s: Scenario;
  chainOf: (k: string) => ChainEvidence | undefined;
  txUrl: (k: string, t: string) => string;
}) {
  const negative = s.kind === "negative";
  const tone = negative ? "border-warn" : "border-accent";
  return (
    <article className={`rounded-lg border ${tone} bg-bg-elev p-4`} data-testid={`scenario-${s.id}`} data-kind={s.kind}>
      <div className="mb-2 flex flex-wrap items-baseline justify-between gap-2">
        <h3 className="text-sm font-semibold text-text">{s.title}</h3>
        <span className={`rounded-full border px-2.5 py-0.5 text-[11px] ${negative ? "border-warn text-warn" : "border-accent text-accent"}`}>{s.result}</span>
      </div>
      <p className="mb-3 text-xs text-text-muted">{s.narrative}</p>
      <ol className="space-y-1.5 text-xs">
        <TraceRow n={1} label="Origin A" chainKey="base" leg={s.originA} chainOf={chainOf} txUrl={txUrl} />
        <TraceRow n={2} label="Origin B" chainKey="unichain" leg={s.originB ?? null} chainOf={chainOf} txUrl={txUrl} />
        <li className="flex flex-wrap items-baseline gap-2">
          <span className="w-5 text-text-dim">3</span>
          <span className="w-20 text-text-muted">Lasna</span>
          {s.reactiveTx ? (
            <a href={txUrl("lasna", s.reactiveTx)} target="_blank" rel="noopener noreferrer" className="mono text-accent hover:underline" title={s.reactiveTx}>{longHash(s.reactiveTx)} ↗</a>
          ) : (
            <span className="text-text-dim">{s.reactiveTxNote ? "reaction(s) recorded with abbreviated hashes" : "—"}</span>
          )}
          {s.reactiveDetail && <span className="basis-full pl-7 text-[11px] text-text-dim">{s.reactiveDetail}</span>}
          {s.reactiveTxNote && <span className="basis-full pl-7 text-[11px] text-text-dim">{s.reactiveTxNote}</span>}
        </li>
        <li className="flex flex-wrap items-baseline gap-2">
          <span className="w-5 text-text-dim">4</span>
          <span className="w-20 text-text-muted">Callback</span>
          {s.callbackTx ? (
            <a href={txUrl("base", s.callbackTx)} target="_blank" rel="noopener noreferrer" className="mono text-accent hover:underline" title={s.callbackTx}>{longHash(s.callbackTx)} ↗</a>
          ) : (
            <span className="font-medium text-warn">none — refused, no callback requested</span>
          )}
          {s.callbackDetail && <span className="basis-full pl-7 text-[11px] text-text-dim">{s.callbackDetail}</span>}
          {s.destinationDetail && <span className="basis-full pl-7 text-[11px] text-text-dim">Base Sepolia: {s.destinationDetail}</span>}
        </li>
      </ol>
      <p className="mt-2 text-[11px] text-text-dim">{s.flowNote}</p>
      {s.deltaSeconds != null && (
        <p className="mt-1 text-[11px] text-warn">
          Δ between origins = {s.deltaSeconds} s, outside the {s.windowSeconds ?? 5} s freshness window.
          {s.refusalReason ? ` ${s.refusalReason}` : ""}
        </p>
      )}
      {s.refusalTxs?.length ? (
        <ul className="mt-2 space-y-1 text-[11px]">
          {s.refusalTxs.map((r, i) => (
            <li key={r.tx ?? `r-${i}`} className="flex flex-wrap items-baseline gap-2">
              <a href={txUrl("lasna", r.tx)} target="_blank" rel="noopener noreferrer" className="mono text-accent hover:underline" title={r.tx}>{longHash(r.tx)} ↗</a>
              <span className="text-text-dim">Lasna {r.block} · {r.leg} · {r.log}</span>
            </li>
          ))}
        </ul>
      ) : null}
      {s.retryStack ? (
        <dl className="mt-2 grid gap-1 text-[11px] text-text-dim sm:grid-cols-2">
          {Object.entries(s.retryStack).map(([k, v]) => (
            <div key={k}>
              <dt className="inline text-text-muted">{k}: </dt>
              <dd className="mono inline break-all">{v}</dd>
            </div>
          ))}
        </dl>
      ) : null}
      {s.link ? (
        <p className="mt-2 text-[11px]">
          <a href={s.link.href} className="text-accent hover:underline">{s.link.label} →</a>
        </p>
      ) : null}
      {!negative && s.rescueExecuted && (
        <p className="mt-2 text-[11px] text-text-dim">
          <code>RescueExecuted</code>: position {s.rescueExecuted.positionId}, amount {s.rescueExecuted.amount}, HF {s.rescueExecuted.healthFactorBefore} → {s.rescueExecuted.healthFactorAfter}, tsA {s.rescueExecuted.tsA}, tsB {s.rescueExecuted.tsB}, executedAt {s.rescueExecuted.executedAt}.
        </p>
      )}
      {negative && <p className="mt-2 text-[11px] text-text-dim">{s.destinationDetail}</p>}
    </article>
  );
}

function TraceRow({
  n,
  label,
  chainKey,
  leg,
  chainOf,
  txUrl,
}: {
  n: number;
  label: string;
  chainKey: string;
  leg: OriginLeg | null;
  chainOf: (k: string) => ChainEvidence | undefined;
  txUrl: (k: string, t: string) => string;
}) {
  const ch = chainOf(chainKey);
  return (
    <li className="flex flex-wrap items-baseline gap-2">
      <span className="w-5 text-text-dim">{n}</span>
      <span className="w-20 text-text-muted">{label}</span>
      {leg?.tx ? (
        <a href={txUrl(leg.chain, leg.tx)} target="_blank" rel="noopener noreferrer" className="mono text-accent hover:underline" title={leg.tx}>{longHash(leg.tx)} ↗</a>
      ) : leg ? (
        <span className="text-text-dim">fired · block ts {leg.blockTs ?? "—"} (hash kept abbreviated in the record)</span>
      ) : (
        <span className="text-text-dim">not fired in this scenario</span>
      )}
      <span className="text-[11px] text-text-dim">
        {ch ? `${ch.name} · ${ch.chainId}` : leg?.chain}
        {leg?.blockTs != null ? ` · block ts ${leg.blockTs}` : ""}
        {leg?.block != null ? ` · block ${leg.block}` : ""}
      </span>
    </li>
  );
}

function Section({ title, subtitle, testId, children }: { title: string; subtitle?: string; testId?: string; children: React.ReactNode }) {
  return (
    <section className="mb-6" data-testid={testId}>
      <div className="mb-2">
        <h2 className="text-sm font-semibold">{title}</h2>
        {subtitle && <p className="text-xs text-text-dim">{subtitle}</p>}
      </div>
      {children}
    </section>
  );
}

function Row({ k, v, mono }: { k: string; v: string; mono?: boolean }) {
  return (
    <div>
      <dt className="text-[11px] uppercase tracking-wide text-text-dim">{k}</dt>
      <dd className={`text-text-muted ${mono ? "mono" : ""}`}>{v}</dd>
    </div>
  );
}

function Stat({ k, v, sub, accent }: { k: string; v: string; sub?: string; accent?: boolean }) {
  return (
    <div className="rounded-lg border border-border bg-bg-elev-2 p-3">
      <div className="text-[11px] uppercase tracking-wide text-text-dim">{k}</div>
      <div className={`mono text-base font-semibold ${accent ? "text-accent" : "text-text"}`}>{v}</div>
      {sub && <div className="text-[11px] text-text-dim">{sub}</div>}
    </div>
  );
}

function LegCard({
  title,
  chain,
  chainId,
  tx,
  blockTs,
  href,
  tone,
}: {
  title: string;
  chain: string;
  chainId: number;
  tx: string | null;
  blockTs: number | null;
  href: string | null;
  tone: "danger" | "accent";
}) {
  const color = tone === "danger" ? "border-danger" : "border-accent";
  return (
    <div className={`rounded-xl border ${color} bg-bg-elev p-4`}>
      <div className="flex items-baseline justify-between gap-2">
        <h3 className="text-sm font-semibold text-text">{title}</h3>
        <span className="text-[11px] text-text-dim">{chain} · {chainId}</span>
      </div>
      {href && tx ? (
        <a href={href} target="_blank" rel="noopener noreferrer" className="mono mt-1 block break-all text-xs text-accent hover:underline">{tx}</a>
      ) : (
        <span className="mt-1 block text-xs text-text-dim">no tx</span>
      )}
      {blockTs != null && <div className="mt-1 text-[11px] text-text-dim">block ts {blockTs}</div>}
    </div>
  );
}

function Pill({ children }: { children: React.ReactNode }) {
  return <span className="inline-flex items-center rounded-full border border-border px-2.5 py-0.5 text-text-muted">{children}</span>;
}
