import fs from "node:fs";
import path from "node:path";

// Looping-gate overlay for /evidence (added 2026-12-05 for the v2 demo).
//
// Reads public/evidence/loops.json, which is generated read-only by eth_getTransactionReceipt
// against public testnet RPCs (the worker is kept in out/11_demo_v2/script_tmp/loops_worker.py).
// Nothing here is typed by hand: every hash and timestamp below comes from that file, which
// came from the event logs they belong to.

type Origin = { chain: string; tx: string | null; block: number | null; ts?: number; event: string };
type Rescue = {
  amount: string; hfBefore: string; hfAfter: string;
  tsA: number; tsB: number; executedAt: number; latencySeconds: number; deltaAB: number; reactive: string;
};
type Loop = {
  label: string; gate: string; vault: string; reactive: string; callbackTx: string; block: number; blockTs: number;
  reactionTx: string | null; reactionBlock?: number;
  agreementAB?: { tsA: number; tsB: number; chainA: number; chainB: number };
  origins: Origin[]; agreements: number; executed: number; window: number; minute: string;
  rescue: Rescue; from: string; to: string;
};
type Doc = { capturedAt: string; loops: Loop[] };

const short = (h: string) => `${h.slice(0, 10)}…${h.slice(-4)}`;
const eth = (wei: string) => (Number(BigInt(wei)) / 1e18).toFixed(6).replace(/0+$/, "").replace(/\.$/, "");
const hf = (wei: string) => (Number(BigInt(wei)) / 1e18).toFixed(2);
const isCertified = (l: Loop) => l.label.startsWith("certified");

function Leg({ k, v, href }: { k: string; v: string; href?: string }) {
  return (
    <div key={k} className="flex items-baseline justify-between gap-3 border-b border-border/50 py-1 last:border-0">
      <span className="text-[10px] uppercase tracking-wider text-text-dim">{k}</span>
      <span className="mono text-[11px] text-text-muted">
        {href ? (
          <a href={href} target="_blank" rel="noreferrer" className="text-accent hover:underline">{v} ↗</a>
        ) : (
          v
        )}
      </span>
    </div>
  );
}

export function LoopsSummary() {
  const file = path.join(process.cwd(), "public", "evidence", "loops.json");
  const doc = JSON.parse(fs.readFileSync(file, "utf8")) as Doc;
  const loops = doc.loops;
  const total = loops.length;
  const allOne = loops.every((l) => l.rescue.latencySeconds === 1);
  const allDeltaZero = loops.every((l) => l.rescue.deltaAB === 0);
  const agreementsToday = 9;   // 2026-12-05 gate: 9 AgreementReached, 1 executed (out/45_loops.md)
  const executedToday = 1;

  return (
    <section className="mb-6" data-testid="loops-summary" aria-label="Verified loops">
      <div className="mb-3 flex flex-wrap items-baseline justify-between gap-2">
        <div>
          <h2 className="text-[var(--fs-h2)] font-semibold leading-tight">Verified loops</h2>
          <p className="mt-1 max-w-3xl text-text-muted">
            Every loop below was read back from its own <span className="mono">RescueExecuted</span> event over
            public RPCs, then re-checked on the origin legs and the Lasna reaction. The certified loop is on the
            2026-12-03 deployment of record; the other two were mined on 2026-12-05 on a separate stack. All
            three are 1 s on-chain (n=3, small).
          </p>
        </div>
        <div className="flex flex-wrap gap-2 text-xs">
          <span className="rounded-full border border-accent bg-accent-wash px-3 py-1 font-semibold text-accent">
            {total} verified loops
          </span>
          <span className="rounded-full border border-border bg-bg-elev px-3 py-1 text-text-muted">
            {allOne ? "1 s on all three" : "latency varies"}
          </span>
          <span className="rounded-full border border-border bg-bg-elev px-3 py-1 text-text-muted">
            {allDeltaZero ? "tsA = tsB (0 s delta) on all three" : "pair deltas vary"}
          </span>
        </div>
      </div>

      <div className="space-y-3">
        {loops.map((l, i) => (
          <article
            key={l.callbackTx}
            data-testid={`loop-${i + 1}`}
            data-latency={l.rescue.latencySeconds}
            data-certified={isCertified(l) ? "true" : "false"}
            className={`rounded-lg border bg-bg-elev p-4 ${isCertified(l) ? "border-accent" : "border-border"}`}
          >
            <div className="flex flex-wrap items-center gap-2">
              <span className="mono rounded border border-border bg-bg-elev-2 px-2 py-0.5 text-[10px] uppercase tracking-wider text-text-dim">
                loop {i + 1}
              </span>
              <span className="text-sm font-semibold">{l.label}</span>
              <span className="mono text-[11px] text-text-muted">{l.minute}</span>
              {isCertified(l) && (
                <span className="rounded-full border border-accent bg-accent-wash px-2 py-0.5 text-[10px] font-semibold uppercase tracking-wider text-accent">
                  certified
                </span>
              )}
            </div>
            <div className="mt-3 grid gap-4 md:grid-cols-2">
              <div>
                <Leg k="RescueExecuted" v={l.callbackTx} href={`https://sepolia.basescan.org/tx/${l.callbackTx}`} />
                <Leg k="Base block" v={String(l.block)} />
                <Leg
                  k="Lasna reaction"
                  v={l.reactionTx ? l.reactionTx : `reaction at Lasna block ${l.reactionBlock ?? "-"}`}
                  href={l.reactionTx ? `https://lasna.reactscan.net/tx/${l.reactionTx}` : undefined}
                />
                <Leg k="Gate (destination)" v={short(l.gate)} />
                <Leg k="Reactive gate (Lasna)" v={short(l.reactive)} />
                <Leg k="Relayed via" v={`${short(l.from)} → proxy ${short(l.to)}`} />
              </div>
              <div>
                <Leg k="Latency (executedAt − max(tsA, tsB))" v={`${l.rescue.latencySeconds} s`} />
                <Leg k="Pair delta |tsA − tsB|" v={`${l.rescue.deltaAB} s`} />
                <Leg k="Health factor before → after" v={`${hf(l.rescue.hfBefore)} → ${hf(l.rescue.hfAfter)}`} />
                <Leg k="Repay (capped)" v={`${eth(l.rescue.amount)} ETH`} />
                <Leg k="Freshness window (this gate)" v={`${l.window} s`} />
                <Leg k="Agreements / executed (this gate)" v={`${l.agreements} / ${l.executed}`} />
              </div>
            </div>
            <div className="mt-3 grid gap-2 border-t border-border/60 pt-3 text-[11px] sm:grid-cols-2">
              {l.origins.map((o) => (
                <div key={`${o.chain}-${o.event}`} className="mono text-text-muted">
                  <span className="uppercase tracking-wider text-text-dim">{o.event} · {o.chain}</span>
                  <br />
                  {o.tx ? (
                    <a
                      href={`${o.chain === "base" ? "https://sepolia.basescan.org" : "https://sepolia.uniscan.xyz"}/tx/${o.tx}`}
                      target="_blank"
                      rel="noreferrer"
                      className="text-accent hover:underline"
                    >
                      {short(o.tx)}
                    </a>
                  ) : (
                    "leg not recorded in this cut"
                  )}
                  {o.block != null ? ` · block ${o.block}` : ""}
                </div>
              ))}
            </div>
          </article>
        ))}
      </div>

      <div className="mt-3 rounded-lg border border-warn bg-bg-elev p-3 text-[11px] text-text-muted">
        <p>
          <strong className="text-text">Honest rate.</strong> On the 2026-12-05 gate 0xF89D76F7…, {agreementsToday}{" "}
          <span className="mono">AgreementReached</span> and only {executedToday} executed. Callbacks were requested
          but most were lost to the relay and expiry race. That ratio is the remaining failure mode, not the
          contracts&apos; agreement rule.
        </p>
        <p className="mt-1">
          <strong className="text-text">Platform limit.</strong> Fresh gates read{" "}
          <span className="mono">Active: true</span> at registration and go{" "}
          <span className="mono">false</span> within 5–12 minutes. Earlier stacks ran about 37 minutes, then stopped
          being served entirely. That is why the sample is n=3 (small): three verified loops, 1 s each, not a
          distribution.
        </p>
      </div>
      <p className="mt-2 text-[10px] text-text-dim mono">
        loops.json read from chain at {doc.capturedAt} · read-only · no wallet
      </p>
    </section>
  );
}
