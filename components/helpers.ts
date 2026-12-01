export function shortAddr(a?: string | null): string {
  if (!a) return "—";
  return a.length > 12 ? `${a.slice(0, 6)}…${a.slice(-4)}` : a;
}
export function shortHash(h?: string | null): string {
  if (!h) return "no tx";
  return h.length > 14 ? `${h.slice(0, 8)}…${h.slice(-6)}` : h;
}
export function wei(v?: string | null, dp = 4): string {
  if (v == null) return "—";
  const n = Number(v) / 1e18;
  if (!isFinite(n)) return "—";
  return n.toLocaleString(undefined, { maximumFractionDigits: dp });
}
export { RevealStagger, AgreementMoment } from "./AgreementMoment";
