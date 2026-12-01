"use client";
import { useEffect, useState } from "react";

/** Current time (seconds), updated on an interval. Pure render reads `now`. */
export function useNow(intervalMs = 500): number {
  const [now, setNow] = useState(() => Math.floor(Date.now() / 1000));
  useEffect(() => {
    const id = setInterval(() => setNow(Math.floor(Date.now() / 1000)), intervalMs);
    return () => clearInterval(id);
  }, [intervalMs]);
  return now;
}
