import React, { useId } from "react";
import { AbsoluteFill, Easing, interpolate, staticFile, useCurrentFrame } from "remotion";
import { getLength, getPointAtLength } from "@remotion/paths";
import { loadFont as loadLocal } from "@remotion/fonts";
import { loadFont as loadSans } from "@remotion/google-fonts/DMSans";
import { loadFont as loadUi } from "@remotion/google-fonts/Inter";

// Newsreader as a variable font, which carries its optical-size axis: headlines are set at the
// display end of it (finer, tighter letters than the text cut the static files give).
export const serif = "Newsreader Display";
loadLocal({ family: serif, url: staticFile("fonts/Newsreader-roman.woff2"), weight: "200 800", style: "normal" });
loadLocal({ family: serif, url: staticFile("fonts/Newsreader-italic.woff2"), weight: "200 800", style: "italic" });
// Captions and sublines.
export const sans = loadSans("normal", { weights: ["400", "500"], subsets: ["latin"] }).fontFamily;
// The made-up app in the recording keeps a plain interface face.
export const uiSans = loadUi("normal", { weights: ["400", "500", "600", "700"], subsets: ["latin"] }).fontFamily;

export const paper = "#F1EDE2";
export const card = "#E7E1D2";
export const ink = "#1B1A17";
export const muted = "#6F6A5F";
export const accent = "#E08A2B";

export const ease = Easing.bezier(0.16, 1, 0.3, 1);
const clamp = {
  extrapolateLeft: "clamp",
  extrapolateRight: "clamp",
} as const;

/** 0 → 1 over `duration` frames starting at `delay`, eased. */
export const useEnter = (delay: number, duration = 48) => {
  const frame = useCurrentFrame();
  return interpolate(frame, [delay, delay + duration], [0, 1], {
    ...clamp,
    easing: ease,
  });
};

/** Text that arrives one word at a time. *stars* set a word in italics, _underscores_ underline it. */
export const Words: React.FC<{
  text: string;
  delay?: number;
  stagger?: number;
  style?: React.CSSProperties;
  stroke?: string;
}> = ({ text, delay = 0, stagger = 7, style, stroke }) => {
  const frame = useCurrentFrame();
  const lines = text.split("\n");
  let index = 0;
  return (
    <div style={style}>
      {lines.map((line, l) => (
        <div key={l}>
          {line.split(" ").map((raw, w) => {
            const start = delay + index++ * stagger;
            const italic = raw.includes("*");
            const underlined = raw.includes("_");
            const word = raw.replace(/[*_]/g, "");
            const p = interpolate(frame, [start, start + 42], [0, 1], {
              ...clamp,
              easing: ease,
            });
            return (
              <span
                key={w}
                style={{
                  display: "inline-block",
                  position: "relative",
                  whiteSpace: "pre",
                  opacity: p,
                  translate: `0px ${(1 - p) * 22}px`,
                  fontStyle: italic ? "italic" : "normal",
                }}
              >
                {word + " "}
                {underlined ? <Underline delay={start + 30} color={stroke} /> : null}
              </span>
            );
          })}
        </div>
      ))}
    </div>
  );
};

export const headline: React.CSSProperties = {
  fontFamily: serif,
  fontWeight: 400,
  fontVariationSettings: '"opsz" 72',
  color: ink,
  letterSpacing: "-0.028em",
  lineHeight: 1.06,
};

/**
 * A pen stroke that draws itself, led by a dot (the orbiting dot from the app icon), and then
 * keeps a slight hand-drawn wobble: the line is redrawn a little differently every sixth frame.
 * `d` is in the box's own units, `width` x `height`.
 */
export const Stroke: React.FC<{
  d: string;
  width: number;
  height: number;
  delay?: number;
  duration?: number;
  color?: string;
  weight?: number;
  stretch?: boolean;
  style?: React.CSSProperties;
}> = ({ d, width, height, delay = 0, duration = 54, color = accent, weight = 5, stretch = false, style }) => {
  const frame = useCurrentFrame();
  const id = useId().replace(/[^a-zA-Z0-9]/g, "");
  const p = interpolate(frame, [delay, delay + duration], [0, 1], {
    ...clamp,
    easing: Easing.inOut(Easing.cubic),
  });
  const tip = getPointAtLength(d, getLength(d) * p) ?? { x: 0, y: 0 };
  const dot = interpolate(frame, [delay - 6, delay, delay + duration, delay + duration + 16], [0, 1, 1, 0], clamp);
  return (
    <div style={{ position: "absolute", width, height, ...style }}>
      <svg
        width="100%"
        height="100%"
        viewBox={`0 0 ${width} ${height}`}
        preserveAspectRatio={stretch ? "none" : undefined}
        style={{ position: "absolute", overflow: "visible", filter: `url(#${id})` }}
      >
        <defs>
          <filter id={id} x="-10%" y="-60%" width="120%" height="220%">
            <feTurbulence type="fractalNoise" baseFrequency="0.035" numOctaves="2" seed={Math.floor(frame / 6)} />
            <feDisplacementMap in="SourceGraphic" scale="3.2" />
          </filter>
        </defs>
        <path
          d={d}
          fill="none"
          stroke={color}
          strokeWidth={weight}
          strokeLinecap="round"
          vectorEffect="non-scaling-stroke"
          pathLength={1}
          strokeDasharray={1}
          strokeDashoffset={1 - p}
        />
      </svg>
      <div
        style={{
          position: "absolute",
          left: `${(tip.x / width) * 100}%`,
          top: `${(tip.y / height) * 100}%`,
          width: weight * 3.2,
          height: weight * 3.2,
          margin: -weight * 1.6,
          borderRadius: "50%",
          backgroundColor: color,
          opacity: dot,
          scale: 0.6 + 0.4 * dot,
        }}
      />
    </div>
  );
};

/** A loose orbit, drawn around whatever it is placed over. */
export const Orbit: React.FC<{
  width: number;
  height: number;
  delay?: number;
  duration?: number;
  color?: string;
  style?: React.CSSProperties;
}> = ({ width: w, height: h, delay = 0, duration = 66, color, style }) => {
  // Starts and ends a little apart, like a pen stroke that overshoots.
  const d = `M ${w * 0.08} ${h * 0.62} C ${w * -0.04} ${h * 0.2}, ${w * 0.35} ${h * 0.02}, ${w * 0.62} ${h * 0.06} C ${w * 0.95} ${h * 0.1}, ${w * 1.04} ${h * 0.5}, ${w * 0.9} ${h * 0.76} C ${w * 0.72} ${h * 1.04}, ${w * 0.18} ${h * 1.02}, ${w * 0.05} ${h * 0.5}`;
  return <Stroke d={d} width={w} height={h} delay={delay} duration={duration} color={color} style={style} />;
};

/** A pen stroke under a word. Sits inside a position: relative word. */
export const Underline: React.FC<{ delay?: number; color?: string }> = ({ delay = 0, color }) => (
  <Stroke
    d="M 3 12 C 40 4, 70 16, 110 9 S 170 6, 197 11"
    width={200}
    height={20}
    stretch
    delay={delay}
    duration={40}
    color={color}
    style={{ left: "-2%", bottom: "-0.05em", width: "88%", height: "0.16em" }}
  />
);

/** Whole lines that come into focus one after another: a calmer entrance than Words. */
export const Lines: React.FC<{
  lines: React.ReactNode[];
  delay?: number;
  stagger?: number;
  style?: React.CSSProperties;
}> = ({ lines, delay = 0, stagger = 22, style }) => {
  const frame = useCurrentFrame();
  return (
    <div style={style}>
      {lines.map((line, i) => {
        const p = interpolate(frame, [delay + i * stagger, delay + i * stagger + 50], [0, 1], {
          ...clamp,
          easing: ease,
        });
        return (
          <div key={i} style={{ opacity: p, filter: `blur(${(1 - p) * 10}px)` }}>
            {line}
          </div>
        );
      })}
    </div>
  );
};

/** A rounded card that plays one of the phone clips. */
export const ClipCard: React.FC<{
  width: number;
  height: number;
  delay?: number;
  children: React.ReactNode;
  style?: React.CSSProperties;
}> = ({ width, height, delay = 0, children, style }) => {
  const p = useEnter(delay, 54);
  return (
    <div
      style={{
        width,
        height,
        borderRadius: 40,
        overflow: "hidden",
        backgroundColor: card,
        opacity: p,
        scale: 0.96 + 0.04 * p,
        translate: `0px ${(1 - p) * 30}px`,
        ...style,
      }}
    >
      {children}
    </div>
  );
};

/** Film grain and a faint warm vignette over the whole picture. */
export const Finish: React.FC = () => {
  const frame = useCurrentFrame();
  const tile = Math.floor(frame / 3) % 4;
  return (
    <AbsoluteFill style={{ pointerEvents: "none" }}>
      <AbsoluteFill
        style={{
          background: "radial-gradient(ellipse at 50% 45%, rgba(120,80,20,0) 55%, rgba(120,80,20,0.07) 100%)",
        }}
      />
      <AbsoluteFill
        style={{
          backgroundImage: `url(${staticFile(`grain${tile}.png`)})`,
          backgroundPosition: `${(frame * 37) % 512}px ${(frame * 91) % 512}px`,
          mixBlendMode: "overlay",
          opacity: 0.16,
        }}
      />
    </AbsoluteFill>
  );
};

/** A very slow push-in, so a scene that holds still is never quite still. */
export const Drift: React.FC<{ frames: number; amount?: number; children: React.ReactNode }> = ({
  frames,
  amount = 0.03,
  children,
}) => {
  const frame = useCurrentFrame();
  return <AbsoluteFill style={{ scale: 1 + amount * (frame / frames) }}>{children}</AbsoluteFill>;
};
