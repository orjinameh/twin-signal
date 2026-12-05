/**
 * Shipped freshness window used whenever the on-chain gate value is not yet
 * loaded. Mirrors the `NEXT_PUBLIC_FRESHNESS_WINDOW` default (5 s) so UI copy
 * never disagrees with the policy the app runs with. The live value, when
 * available, is `freshnessWindow()` on DualOriginGate.
 */
export const DEFAULT_FRESHNESS_WINDOW_SECONDS = 5;

/** Human-readable window, e.g. `5s`. */
export function freshnessLabel(seconds?: number | null): string {
  return `${seconds ?? DEFAULT_FRESHNESS_WINDOW_SECONDS}s`;
}
