export function shortAddr(a?: string | null): string {
  if (!a) return "—";
  return a.length > 12 ? `${a.slice(0, 6)}…${a.slice(-4)}` : a;
}
// Full 0x… link text for evidence rows; the href still carries the exact hash.
export function longAddr(a?: string | null): string {
  if (!a) return "—";
  return a.length > 22 ? `${a.slice(0, 10)}…${a.slice(-8)}` : a;
}
export function longHash(h?: string | null): string {
  if (!h) return "no tx";
  return h.length > 26 ? `${h.slice(0, 14)}…${h.slice(-10)}` : h;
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
