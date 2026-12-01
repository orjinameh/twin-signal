"use client";

export type GateState = "IDLE" | "1/2_NO_ACTION" | "2/2_RESCUED" | "STALE";

const MAP: Record<GateState, { label: string; icon: string; cls: string; sr: string }> = {
  IDLE: { label: "IDLE", icon: "○", cls: "text-idle border-border bg-bg-elev-2", sr: "waiting for first danger report" },
  "1/2_NO_ACTION": { label: "1/2 — NO ACTION", icon: "◐", cls: "text-warn border-warn bg-warn-wash", sr: "single origin only; no action; second independent chain required" },
  "2/2_RESCUED": { label: "2/2 — RESCUED", icon: "✓", cls: "text-accent border-accent bg-accent-wash", sr: "two independent chains agreed; authenticated rescue executed" },
  STALE: { label: "STALE", icon: "◌", cls: "text-idle border-border bg-bg-elev-2", sr: "origin timestamp older than freshness window; no action" },
};

export function GateBadge({ state }: { state: GateState }) {
  const m = MAP[state] ?? MAP.IDLE;
  return (
    <span
      role="status"
      aria-live="polite"
      aria-atomic="true"
      className={`inline-flex items-center gap-2 rounded-full border px-4 py-1.5 text-sm font-semibold tracking-wide ${m.cls}`}
    >
      <span aria-hidden="true">{m.icon}</span>
      <span>{m.label}</span>
      <span className="sr-only">{m.sr}</span>
    </span>
  );
}
