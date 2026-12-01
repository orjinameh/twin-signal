"use client";

import { useEffect, useRef, useState } from "react";

export interface VerifyCommand {
  code: string;
}
export interface VerifyStep {
  id: string;
  title: string;
  expect: string;
  commands: VerifyCommand[];
}
export interface VerifySpec {
  intro: string;
  eventTopics?: Record<string, string>;
  rpc: { name: string; url: string; chainId: number }[];
  steps: VerifyStep[];
  caveats: string[];
}

/**
 * Read-only verification commands for the recorded run. The commands come from
 * `public/evidence/verify.json`, the same block written out in `docs/VERIFY.md`.
 * None of them signs or sends: `cast` only reads a public node.
 */
export function VerifyBlock({ spec }: { spec: VerifySpec }) {
  const [copied, setCopied] = useState<string | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => () => {
    if (timer.current) clearTimeout(timer.current);
  }, []);

  async function copy(id: string, text: string) {
    try {
      await navigator.clipboard.writeText(text);
      setCopied(id);
      if (timer.current) clearTimeout(timer.current);
      timer.current = setTimeout(() => setCopied(null), 1600);
    } catch {
      setCopied(null);
    }
  }

  const all = spec.steps.flatMap((s) => s.commands.map((c) => c.code)).join("\n");

  return (
    <section id="verify" className="mb-6 scroll-mt-4" data-testid="evidence-verify">
      <div className="mb-2 flex flex-wrap items-end justify-between gap-2">
        <div>
          <h2 className="text-sm font-semibold">Verify it yourself, in two minutes</h2>
          <p className="text-xs text-text-dim">{spec.intro}</p>
        </div>
        <button
          type="button"
          onClick={() => copy("all", all)}
          className="inline-flex min-h-[var(--tap)] items-center rounded-md border border-border-strong px-3 text-xs hover:border-accent hover:text-accent"
        >
          {copied === "all" ? "Copied" : "Copy all"}
        </button>
      </div>

      <div className="mb-3 grid gap-2 sm:grid-cols-3 text-xs">
        {spec.rpc.map((r) => (
          <div key={r.name} className="rounded-md border border-border bg-bg-elev p-2">
            <div className="text-[11px] uppercase tracking-wide text-text-dim">{r.name} · {r.chainId}</div>
            <span className="mono break-all text-text-muted">{r.url}</span>
          </div>
        ))}
      </div>

      <ol className="space-y-3">
        {spec.steps.map((step) => (
          <li key={step.id} className="rounded-lg border border-border bg-bg-elev p-3" data-testid={`verify-${step.id}`}>
            <div className="mb-2 flex flex-wrap items-baseline justify-between gap-2">
              <h3 className="text-xs font-semibold text-text">{step.title}</h3>
              <button
                type="button"
                onClick={() => copy(step.id, step.commands.map((c) => c.code).join("\n"))}
                className="inline-flex min-h-[var(--tap)] items-center rounded-md border border-border px-2.5 text-[11px] hover:border-accent hover:text-accent"
              >
                {copied === step.id ? "Copied" : "Copy step"}
              </button>
            </div>
            <pre className="overflow-x-auto rounded-md bg-bg-elev-2 p-3 text-[11px] leading-[var(--lh-body)] text-text"><code>{step.commands.map((c) => c.code).join("\n")}</code></pre>
            <p className="mt-2 text-[11px] text-text-dim"><strong className="text-text-muted">Expected:</strong> {step.expect}</p>
            {step.id === "negative" && spec.eventTopics && (
              <dl className="mt-2 grid gap-1 text-[11px] text-text-dim">
                {Object.entries(spec.eventTopics).map(([name, topic]) => (
                  <div key={name} className="flex flex-wrap items-baseline gap-2">
                    <dt className="text-text-muted">{name}</dt>
                    <dd className="mono break-all">{topic}</dd>
                  </div>
                ))}
              </dl>
            )}
          </li>
        ))}
      </ol>

      {spec.caveats.length > 0 && (
        <ul className="mt-3 list-disc space-y-1 pl-5 text-[11px] text-text-dim">
          {spec.caveats.map((c) => <li key={c}>{c}</li>)}
        </ul>
      )}
    </section>
  );
}
