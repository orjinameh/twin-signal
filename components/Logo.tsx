export function Logo({ size = 20 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 64 64" aria-hidden="true" className="shrink-0">
      <rect width="64" height="64" rx="12" fill="var(--bg-elev)" />
      <g fill="none" strokeLinecap="round" strokeLinejoin="round">
        <circle cx="20" cy="24" r="7" stroke="var(--danger)" strokeWidth="4" />
        <circle cx="44" cy="24" r="7" stroke="var(--danger)" strokeWidth="4" opacity="0.9" />
        <path d="M27 24h10" stroke="var(--border-strong)" strokeWidth="4" />
        <path d="M32 31v8" stroke="var(--border-strong)" strokeWidth="4" />
        <path d="M22 46l10-11 10 11" stroke="var(--accent)" strokeWidth="5" />
      </g>
    </svg>
  );
}
