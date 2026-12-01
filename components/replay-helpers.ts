export function n2(v?: string | number | null): string {
  if (v == null) return "—";
  const raw = typeof v === "string" ? Number(v) : v;
  if (!isFinite(raw)) return "—";
  // recorded fixture stores 1e18-scaled strings
  const x = raw > 1e6 ? raw / 1e18 : raw;
  return x.toFixed(4);
}
export function wei(v?: string | null, dp = 4): string {
  if (v == null) return "—";
  const n = Number(v) / 1e18;
  return isFinite(n) ? n.toLocaleString(undefined, { maximumFractionDigits: dp }) : "—";
}
