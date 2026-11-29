import React from "react";
import { Easing, interpolate, useCurrentFrame } from "remotion";

export const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
export const glide = Easing.inOut(Easing.cubic);
export const settle = Easing.out(Easing.cubic);

export type Seg = {
  from: number;
  to: number;
  a: number[];
  b: number[];
  easing?: (t: number) => number;
};

/**
 * A value that moves through `segs` in turn: within a segment it goes from `a` to `b`, after it
 * it holds `b`, and where the next segment starts somewhere else that is a cut. `logIndex` names
 * a component to take geometrically (a camera's width, so a zoom has an even speed).
 */
export const track = (frame: number, segs: Seg[], logIndex = -1): number[] => {
  let s = segs[0];
  for (const seg of segs) if (frame >= seg.from) s = seg;
  const p = interpolate(frame, [s.from, s.to], [0, 1], {
    ...clamp,
    easing: s.easing ?? ((t) => t),
  });
  return s.a.map((v, i) =>
    i === logIndex ? v * Math.pow(s.b[i] / v, p) : v + (s.b[i] - v) * p,
  );
};

/** 1 between `from` and `to`, falling to 0 over the last `fade` frames, and 0 outside. */
export const shown = (frame: number, from: number, to: number, fade = 12) =>
  frame < from || frame >= to ? 0 : Math.min(1, (to - frame) / fade);

/** The pointer, drawn rather than captured so that it stays crisp close up. Its tip is at (x, y). */
export const Pointer: React.FC<{
  x: number;
  y: number;
  height?: number;
  opacity?: number;
  /** Frames at which it clicks: it dips for a moment. */
  clicks?: number[];
}> = ({ x, y, height = 34, opacity = 1, clicks = [] }) => {
  const frame = useCurrentFrame();
  const k = height / 36;
  const dip = clicks.reduce(
    (m, at) => Math.max(m, interpolate(frame, [at - 4, at, at + 9], [0, 1, 0], clamp)),
    0,
  );
  return (
    <svg
      width={30 * k}
      height={36 * k}
      viewBox="0 0 30 36"
      style={{
        position: "absolute",
        left: x - 4 * k,
        top: y - 3 * k,
        opacity,
        scale: 1 - 0.12 * dip,
        transformOrigin: `${4 * k}px ${3 * k}px`,
        filter: `drop-shadow(0 ${1.5 * k}px ${2.5 * k}px rgba(0,0,0,0.32))`,
        overflow: "visible",
      }}
    >
      <path
        d="M4 3 L4 27 L10.5 21.5 L15 31.5 L19 29.7 L14.6 20 L23 20 Z"
        fill="#111"
        stroke="white"
        strokeWidth={2}
        strokeLinejoin="round"
      />
    </svg>
  );
};

export const ClickRing: React.FC<{ at: number; x: number; y: number; light?: boolean }> = ({
  at,
  x,
  y,
  light,
}) => {
  const frame = useCurrentFrame();
  const p = interpolate(frame, [at, at + 24], [0, 1], { ...clamp, easing: settle });
  if (p <= 0 || p >= 1) return null;
  const size = 14 + 38 * p;
  return (
    <div
      style={{
        position: "absolute",
        left: x - size / 2,
        top: y - size / 2,
        width: size,
        height: size,
        borderRadius: size,
        border: `2px solid ${light ? "rgba(255,255,255,0.8)" : "rgba(27,26,23,0.5)"}`,
        opacity: 1 - p,
      }}
    />
  );
};
