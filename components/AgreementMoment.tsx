"use client";

import { useEffect, useRef } from "react";
import { createScope, createTimeline, stagger, svg, type Scope } from "animejs";

function setInitial(nodes: NodeListOf<HTMLElement>, transform: string) {
  nodes.forEach((n) => {
    n.style.opacity = "0";
    n.style.transform = transform;
  });
}
function setFinal(nodes: NodeListOf<HTMLElement>) {
  nodes.forEach((n) => {
    n.style.opacity = "1";
    n.style.transform = "none";
  });
}

/**
 * Signature moment #1: the 1/2 -> 2/2 agreement lock.
 * Fires once when `active` transitions to true. Anime.js v4, scope + revert cleanup,
 * prefers-reduced-motion instant final state. Transform/opacity only; SVG draw is the proof line.
 */
export function AgreementMoment({ active, children }: { active: boolean; children: React.ReactNode }) {
  const root = useRef<HTMLDivElement>(null);
  const scope = useRef<Scope | null>(null);
  const prev = useRef(false);

  useEffect(() => {
    const reduced =
      typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

    if (active && !prev.current && root.current) {
      const el = root.current;
      const targets = el.querySelectorAll<HTMLElement>("[data-agree]");
      scope.current?.revert();
      if (reduced) {
        setFinal(targets);
      } else {
        setInitial(targets, "translateY(8px) scale(0.96)");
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

/** Signature moment #2: proof reveal. Initial hidden state is set before the timeline runs. */
export function RevealStagger({ trigger, className, children }: { trigger: string; className?: string; children: React.ReactNode }) {
  const root = useRef<HTMLDivElement>(null);
  const scope = useRef<Scope | null>(null);

  useEffect(() => {
    const reduced =
      typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (!root.current) return;
    const targets = root.current.querySelectorAll<HTMLElement>("[data-reveal]");
    scope.current?.revert();
    if (reduced) {
      setFinal(targets);
      return;
    }
    setInitial(targets, "translateY(10px)");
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
