"use client";

import { useEffect, useRef } from "react";
import { createScope, createTimeline, stagger, svg, type Scope } from "animejs";

/**
 * Signature moment #1: the 1/2 -> 2/2 agreement lock.
 * Fires once when `active` transitions to true. Anime.js v4, scope + revert cleanup,
 * prefers-reduced-motion instant final state. Transform/opacity only.
 */
export function AgreementMoment({ active, children }: { active: boolean; children: React.ReactNode }) {
  const root = useRef<HTMLDivElement>(null);
  const scope = useRef<Scope | null>(null);
  const prev = useRef(false);

  useEffect(() => {
    const reduced =
      typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

    // only animate on rising edge into agreement
    if (active && !prev.current && root.current) {
      const el = root.current;
      if (reduced) {
        el.querySelectorAll<HTMLElement>("[data-agree]").forEach((n) => {
          n.style.opacity = "1";
          n.style.transform = "none";
        });
      } else {
        scope.current = createScope({ root }).add(() => {
          const link = el.querySelector("[data-link]");
          const drawable = link ? svg.createDrawable(link as SVGElement) : null;
          const tl = createTimeline({ defaults: { ease: "outExpo", duration: 420 } });
          tl.add("[data-agree]", { opacity: [0, 1], translateY: [8, 0], scale: [0.96, 1], delay: stagger(70) });
          if (drawable) tl.add(drawable, { draw: ["0 0", "0 1"] }, "-=300");
        });
      }
    }
    prev.current = active;
  }, [active]);

  useEffect(() => () => scope.current?.revert(), []);

  return (
    <div ref={root} data-agree-root>
      {children}
    </div>
  );
}

/** Signature moment #2: proof reveal + HF count-up. */
export function RevealStagger({ trigger, className, children }: { trigger: string; className?: string; children: React.ReactNode }) {
  const root = useRef<HTMLDivElement>(null);
  const scope = useRef<Scope | null>(null);

  useEffect(() => {
    const reduced =
      typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (!root.current) return;
    if (reduced) {
      root.current.querySelectorAll<HTMLElement>("[data-reveal]").forEach((n) => {
        n.style.opacity = "1";
        n.style.transform = "none";
      });
      return;
    }
    scope.current?.revert();
    scope.current = createScope({ root }).add(() => {
      createTimeline({ defaults: { ease: "outExpo", duration: 360 } }).add("[data-reveal]", {
        opacity: [0, 1],
        translateY: [10, 0],
        delay: stagger(45),
      });
    });
  }, [trigger]);

  useEffect(() => () => scope.current?.revert(), []);

  return (
    <div ref={root} className={className}>
      {children}
    </div>
  );
}
