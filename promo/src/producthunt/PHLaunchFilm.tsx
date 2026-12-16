/**
 * Product Hunt launch film (v2). Every device and desk frame is a Bezelcut render
 * (public/ph2/*.mp4 from demo-animator-cli, public/ph/desk-*.png from the app);
 * this file only cuts them to the soundtrack and adds the type and graphics.
 *
 * Motif: the icon's diagonal split. Cuts are diagonal wipes along that angle,
 * and the end card builds the icon from its two halves.
 */
import React from "react";
import {
  AbsoluteFill,
  Easing,
  Img,
  Sequence,
  interpolate,
  spring,
  staticFile,
  useCurrentFrame,
  useVideoConfig,
} from "remotion";
import { Audio, Video } from "@remotion/media";
import { colors, displayFont, monoFont, bodyFont } from "./PHTheme";

const FPS = 60;
export const PH_FILM_FRAMES = Math.round(46.5 * FPS);
const F = (s: number) => Math.round(s * FPS);
const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
const expoOut = Easing.bezier(0.16, 1, 0.3, 1);
const expoInOut = Easing.bezier(0.87, 0, 0.13, 1);

/** Slant of the icon's gap: the wipe edge leans this many % of width over the frame height. */
const SLANT = 22;

const ink = "#07071A";

// ---------------------------------------------------------------- primitives

/** Diagonal wipe: reveals children from left to right along the icon's slant, with a lit edge. */
const SlashIn: React.FC<{
  at?: number;
  dur?: number;
  children: React.ReactNode;
  edge?: string;
}> = ({ at = 0, dur = 16, children, edge = colors.amber }) => {
  const frame = useCurrentFrame();
  const p = interpolate(frame, [at, at + dur], [0, 1], { ...clamp, easing: expoInOut });
  const x = -SLANT + p * (100 + 2 * SLANT); // position of the edge's centre, in %
  const done = p >= 1;
  return (
    <AbsoluteFill>
      <AbsoluteFill
        style={{
          clipPath: done
            ? undefined
            : `polygon(-5% 0, ${x + SLANT / 2}% 0, ${x - SLANT / 2}% 100%, -5% 100%)`,
        }}
      >
        {children}
      </AbsoluteFill>
      {!done && p > 0 && (
        <svg
          viewBox="0 0 100 100"
          preserveAspectRatio="none"
          style={{ position: "absolute", inset: 0, width: "100%", height: "100%" }}
        >
          <line
            x1={x + SLANT / 2}
            y1={0}
            x2={x - SLANT / 2}
            y2={100}
            stroke={edge}
            strokeWidth={0.35}
            vectorEffect="non-scaling-stroke"
            style={{ filter: `drop-shadow(0 0 6px ${edge})` }}
          />
        </svg>
      )}
    </AbsoluteFill>
  );
};

/** Words rise out of a mask, one after another. */
const Rise: React.FC<{
  text: string;
  at: number;
  size: number;
  color?: string;
  weight?: number;
  stagger?: number;
  font?: string;
  tracking?: string;
  accent?: string[];
}> = ({ text, at, size, color = colors.white, weight = 700, stagger = 3, font = displayFont, tracking = "-0.035em", accent = [] }) => {
  const frame = useCurrentFrame();
  const words = text.split(" ");
  return (
    <div style={{ display: "flex", flexWrap: "wrap", columnGap: size * 0.26, lineHeight: 1.02 }}>
      {words.map((w, i) => {
        const p = interpolate(frame, [at + i * stagger, at + i * stagger + 26], [0, 1], { ...clamp, easing: expoOut });
        return (
          <span key={i} style={{ overflow: "hidden", display: "inline-block", paddingBottom: size * 0.12, marginBottom: -size * 0.12 }}>
            <span
              style={{
                display: "inline-block",
                transform: `translateY(${(1 - p) * 110}%) rotate(${(1 - p) * 4}deg)`,
                transformOrigin: "0 100%",
                fontFamily: font,
                fontSize: size,
                fontWeight: weight,
                letterSpacing: tracking,
                color: accent.includes(w) ? colors.amber : color,
              }}
            >
              {w}
            </span>
          </span>
        );
      })}
    </div>
  );
};

/** Leaves: everything fades and drifts up over the last frames of a sequence. */
const useOut = (len: number, dur = 12) => {
  const frame = useCurrentFrame();
  return interpolate(frame, [len - dur, len], [1, 0], { ...clamp, easing: Easing.in(Easing.cubic) });
};

const Clip: React.FC<{ src: string; from?: number; rate?: number; style?: React.CSSProperties }> = ({ src, from = 0, rate = 1, style }) => (
  <Video
    src={staticFile(src)}
    muted
    trimBefore={F(from)}
    playbackRate={rate}
    objectFit="cover"
    style={{ width: "100%", height: "100%", ...style }}
  />
);

const Grain: React.FC = () => {
  const frame = useCurrentFrame();
  return (
    <AbsoluteFill
      style={{
        backgroundImage: `url(${staticFile(`grain${Math.floor(frame / 2) % 4}.png`)})`,
        opacity: 0.07,
        mixBlendMode: "overlay",
        pointerEvents: "none",
      }}
    />
  );
};

const Label: React.FC<{ at: number; children: React.ReactNode; color?: string }> = ({ at, children, color = "rgba(255,255,255,0.62)" }) => {
  const frame = useCurrentFrame();
  const p = interpolate(frame, [at, at + 20], [0, 1], { ...clamp, easing: expoOut });
  return (
    <div
      style={{
        fontFamily: monoFont,
        fontSize: 20,
        letterSpacing: "0.08em",
        textTransform: "uppercase",
        color,
        opacity: p,
        transform: `translateX(${(1 - p) * -16}px)`,
      }}
    >
      {children}
    </div>
  );
};

// ---------------------------------------------------------------- 1. open (0 – 4.81)

const Open: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const card = spring({ frame: frame - F(2.37), fps, config: { damping: 18, stiffness: 120 } });
  const playhead = interpolate(frame, [F(2.37), F(4.81)], [0, 1], clamp);
  return (
    <AbsoluteFill style={{ background: ink }}>
      <AbsoluteFill style={{ padding: "0 150px", justifyContent: "center" }}>
        <Rise text="You shipped the feature." at={F(0.37)} size={92} />
        <div style={{ height: 18 }} />
        <Rise text="Now it needs a demo." at={F(1.44)} size={92} color="rgba(255,255,255,0.38)" />
        <div style={{ height: 46 }} />
        <Label at={F(3.6)}>screen-recording.mov · 26 s · no edit</Label>
      </AbsoluteFill>
      {/* the raw recording, flat and plain */}
      <div
        style={{
          position: "absolute",
          right: 250,
          top: 150,
          width: 360,
          height: 783,
          borderRadius: 10,
          overflow: "hidden",
          boxShadow: "0 0 0 1px rgba(255,255,255,0.18)",
          transform: `translateY(${(1 - card) * 140}px) scale(${0.9 + card * 0.1})`,
          opacity: card,
        }}
      >
        <Sequence from={F(2.37)} layout="none">
          <Clip src="ph2/raw.mp4" from={0} />
        </Sequence>
        <div style={{ position: "absolute", left: 0, right: 0, bottom: 0, height: 5, background: "rgba(255,255,255,0.15)" }}>
          <div style={{ width: `${playhead * 100}%`, height: "100%", background: "rgba(255,255,255,0.7)" }} />
        </div>
      </div>
    </AbsoluteFill>
  );
};

// ---------------------------------------------------------------- 2. reveal (4.81 – 9.08)

const Reveal: React.FC = () => {
  const frame = useCurrentFrame();
  const len = F(9.08) - F(4.81) + 20;
  const push = interpolate(frame, [0, len], [1.0, 1.06]);
  return (
    <SlashIn dur={22}>
      <AbsoluteFill style={{ transform: `scale(${push})` }}>
        <Clip src="ph2/hero.mp4" />
      </AbsoluteFill>
      <AbsoluteFill style={{ background: "linear-gradient(90deg, rgba(7,7,26,0.75) 0%, rgba(7,7,26,0) 45%)" }} />
      <AbsoluteFill style={{ padding: "0 120px", justifyContent: "center", width: 760 }}>
        <Label at={F(0.4)} color={colors.amber}>Bezelcut · first export</Label>
        <div style={{ height: 22 }} />
        <Rise text="Turned into a 3D demo." at={F(0.95)} size={84} />
        <div style={{ height: 22 }} />
        <Rise text="Before you touch a thing." at={F(1.95)} size={40} weight={500} tracking="-0.02em" color="rgba(255,255,255,0.7)" font={bodyFont} stagger={2} />
      </AbsoluteFill>
    </SlashIn>
  );
};

// ---------------------------------------------------------------- 3. auto edit (9.08 – 13.4)

const AutoEdit: React.FC = () => {
  const frame = useCurrentFrame();
  // the raw 26 s collapses to a 9 s cut on the beat at 11.35
  const t0 = F(11.35) - F(9.08);
  const squeeze = interpolate(frame, [t0, t0 + 30], [0, 1], { ...clamp, easing: expoInOut });
  const secs = Math.round(interpolate(squeeze, [0, 1], [26, 9]));
  const segs = [
    { w: 3, keep: true },
    { w: 4, keep: false },
    { w: 3, keep: true },
    { w: 6, keep: false },
    { w: 3, keep: true },
    { w: 5, keep: false },
    { w: 2, keep: false },
  ];
  const bar = interpolate(frame, [8, 30], [0, 1], { ...clamp, easing: expoOut });
  return (
    <SlashIn dur={16}>
      <Clip src="ph2/tap.mp4" from={0.6} />
      <AbsoluteFill style={{ background: "linear-gradient(0deg, rgba(7,7,26,0.85) 0%, rgba(7,7,26,0) 38%)" }} />
      <div style={{ position: "absolute", left: 120, bottom: 96, width: 820 }}>
        <div style={{ display: "flex", alignItems: "flex-end", gap: 40 }}>
          <div style={{ fontFamily: displayFont, fontWeight: 700, fontSize: 150, lineHeight: 0.8, color: colors.white, letterSpacing: "-0.05em", opacity: bar, fontVariantNumeric: "tabular-nums", width: 230 }}>
            {secs}
            <span style={{ fontSize: 56, color: colors.amber, marginLeft: 8 }}>s</span>
          </div>
          <div>
            <Label at={10}>Automatic · from 26 s</Label>
            <div style={{ height: 12 }} />
            <Rise text="Pauses trimmed." at={16} size={50} stagger={3} />
            <Rise text="Camera on every tap." at={24} size={50} stagger={3} />
          </div>
        </div>
        <div style={{ height: 26 }} />
        {/* timeline: cut segments squeeze out */}
        <div style={{ display: "flex", gap: 6, height: 14, transformOrigin: "0 50%", transform: `scaleX(${bar})` }}>
          {segs.map((s, i) => (
            <div
              key={i}
              style={{
                flexGrow: s.keep ? s.w : s.w * (1 - squeeze),
                flexBasis: 0,
                marginRight: s.keep ? 0 : -6 * squeeze,
                borderRadius: 7,
                background: s.keep ? colors.amber : "rgba(255,255,255,0.22)",
                opacity: s.keep ? 1 : 1 - squeeze,
              }}
            />
          ))}
        </div>
      </div>
    </SlashIn>
  );
};

// ---------------------------------------------------------------- 4. hardware (13.4 – 20.87)

const HW = [
  { at: 13.4, end: 16.11, src: "ph2/duo.mp4", from: 1.3, name: "iPhone Duo", spec: "folds mid-take" },
  { at: 16.11, end: 18.07, src: "ph2/lid.mp4", from: 1.0, name: "MacBook", spec: "lid opens on cue · new in 1.6" },
  { at: 18.07, end: 18.99, src: "ph2/galaxy.mp4", from: 0.0, name: "Galaxy S26 Ultra", spec: "procedural · no model files" },
  { at: 18.99, end: 19.92, src: "ph2/pixel.mp4", from: 0.3, name: "Pixel 10 Pro", spec: "procedural · no model files" },
  { at: 19.92, end: 20.87, src: "ph2/promax.mp4", from: 1.2, name: "iPhone 18 Pro Max", spec: "lens blur · rim light" },
];

const DeviceShot: React.FC<{ i: number }> = ({ i }) => {
  const h = HW[i];
  const frame = useCurrentFrame();
  const len = F(h.end) - F(h.at);
  const zoom = interpolate(frame, [0, len], [1.04, 1.0]);
  const light = h.src.includes("pixel");
  return (
    <SlashIn dur={12} edge={light ? colors.blue : colors.amber}>
      <AbsoluteFill style={{ transform: `scale(${zoom})` }}>
        <Clip src={h.src} from={h.from} />
      </AbsoluteFill>
      <div style={{ position: "absolute", left: 120, bottom: 96 }}>
        <Label at={4} color={light ? "rgba(12,13,36,0.55)" : "rgba(255,255,255,0.6)"}>{h.spec}</Label>
        <div style={{ height: 10 }} />
        <Rise text={h.name} at={2} size={76} color={light ? colors.ink : colors.white} stagger={2} />
      </div>
      <div style={{ position: "absolute", right: 120, bottom: 104, fontFamily: monoFont, fontSize: 20, color: light ? "rgba(12,13,36,0.45)" : "rgba(255,255,255,0.45)" }}>
        0{i + 1} / 0{HW.length}
      </div>
    </SlashIn>
  );
};

// ---------------------------------------------------------------- 5. desks (20.87 – 24.96)

const DESKS = [
  { src: "ph/desk-loft.png", name: "Golden Loft" },
  { src: "ph/desk-obsidian.png", name: "Obsidian Desk" },
  { src: "ph/desk-walnut.png", name: "Warm Desk" },
  { src: "ph/desk-daylight.png", name: "Daylight Desk" },
];
const DESK_BEATS = [20.87, 21.9, 22.92, 23.92];

const Desks: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const base = F(20.87);
  const len = F(24.96) - base;
  const out = useOut(len, 10);
  // which desk is focused: steps on the beat, eased between
  const pos = DESK_BEATS.reduce((acc, b, i) => {
    if (i === 0) return 0;
    const p = spring({ frame: frame - (F(b) - base), fps, config: { damping: 20, stiffness: 110 } });
    return acc + p;
  }, 0);
  const W = 1240;
  const gap = 70;
  return (
    <SlashIn dur={14}>
      <AbsoluteFill style={{ background: ink, opacity: out }}>
        <AbsoluteFill style={{ background: "radial-gradient(1200px 700px at 50% 55%, rgba(59,63,216,0.35), transparent 70%)" }} />
        <div style={{ position: "absolute", left: 120, top: 84 }}>
          <Label at={6} color={colors.amber}>16 templates · 7 studio desks</Label>
          <div style={{ height: 12 }} />
          <Rise text="Or put it on a desk." at={10} size={64} />
        </div>
        <AbsoluteFill style={{ perspective: 2200 }}>
          {DESKS.map((d, i) => {
            const off = i - pos;
            const x = 960 - W / 2 + off * (W + gap);
            const ry = interpolate(off, [-1, 0, 1], [24, 0, -24], clamp);
            const sc = interpolate(Math.abs(off), [0, 1], [1, 0.84], clamp);
            const dim = interpolate(Math.abs(off), [0, 1], [0, 0.55], clamp);
            const pan = interpolate(frame, [0, len], [0, -30]);
            return (
              <div
                key={d.src}
                style={{
                  position: "absolute",
                  left: x,
                  top: 255,
                  width: W,
                  height: W * 9 / 16,
                  borderRadius: 22,
                  overflow: "hidden",
                  transform: `rotateY(${ry}deg) scale(${sc})`,
                  boxShadow: "0 40px 120px rgba(0,0,0,0.55), 0 0 0 1px rgba(255,255,255,0.1)",
                }}
              >
                <Img src={staticFile(d.src)} style={{ width: "108%", height: "108%", objectFit: "cover", transform: `translateX(${pan}px)` }} />
                <AbsoluteFill style={{ background: `rgba(7,7,26,${dim})` }} />
                <div
                  style={{
                    position: "absolute",
                    left: 26,
                    bottom: 24,
                    padding: "10px 18px",
                    borderRadius: 12,
                    background: "rgba(7,7,26,0.72)",
                    backdropFilter: "blur(10px)",
                    fontFamily: displayFont,
                    fontWeight: 700,
                    fontSize: 28,
                    color: colors.white,
                  }}
                >
                  {d.name}
                </div>
              </div>
            );
          })}
        </AbsoluteFill>
      </AbsoluteFill>
    </SlashIn>
  );
};

// ---------------------------------------------------------------- 6. breath (24.96 – 27.05)

const Breath: React.FC = () => {
  const frame = useCurrentFrame();
  const line = interpolate(frame, [F(0.9), F(2.05)], [0, 1], { ...clamp, easing: expoInOut });
  return (
    <AbsoluteFill style={{ background: ink, alignItems: "center", justifyContent: "center" }}>
      <Rise text="One recording." at={6} size={110} />
      <div style={{ position: "absolute", left: 0, top: "calc(50% + 84px)", height: 2, width: `${line * 100}%`, background: colors.amber, boxShadow: `0 0 18px ${colors.amber}` }} />
    </AbsoluteFill>
  );
};

// ---------------------------------------------------------------- 7. every shape (27.05 – 31.37)

const SHAPES = [
  { src: "ph2/fmt-16x9.mp4", w: 640, h: 360, label: "16:9", use: "YouTube · web", beat: 27.05 },
  { src: "ph2/fmt-1x1.mp4", w: 380, h: 380, label: "1:1", use: "feeds", beat: 28.17 },
  { src: "ph2/fmt-4x5.mp4", w: 380, h: 475, label: "4:5", use: "posts", beat: 29.16 },
  { src: "ph2/fmt-9x16.mp4", w: 330, h: 587, label: "9:16", use: "Reels · App Store", beat: 30.35 },
];

const Shapes: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const base = F(27.05);
  const gap = 34;
  const total = SHAPES.reduce((a, s) => a + s.w, 0) + gap * (SHAPES.length - 1);
  let x = 960 - total / 2;
  const flash = interpolate(frame, [0, 10], [0.5, 0], clamp);
  return (
    <AbsoluteFill style={{ background: ink }}>
      <AbsoluteFill style={{ background: "radial-gradient(1400px 700px at 50% 60%, rgba(59,63,216,0.4), transparent 70%)" }} />
      <div style={{ position: "absolute", left: 0, right: 0, top: 96, display: "flex", justifyContent: "center" }}>
        <Rise text="Every shape. At once." at={4} size={78} stagger={4} />
      </div>
      {SHAPES.map((s) => {
        const left = x;
        x += s.w + gap;
        const p = spring({ frame: frame - (F(s.beat) - base), fps, config: { damping: 14, stiffness: 160, mass: 0.8 } });
        const bottom = 820;
        return (
          <div key={s.src} style={{ position: "absolute", left, top: bottom - s.h, width: s.w }}>
            <div
              style={{
                width: s.w,
                height: s.h,
                borderRadius: 18,
                overflow: "hidden",
                transform: `translateY(${(1 - p) * 220}px) scale(${0.7 + 0.3 * p})`,
                transformOrigin: "50% 100%",
                opacity: Math.min(1, p * 1.5),
                boxShadow: "0 30px 80px rgba(0,0,0,0.5), 0 0 0 1px rgba(255,255,255,0.12)",
              }}
            >
              <Clip src={s.src} from={1.2} />
            </div>
            <div style={{ marginTop: 22, display: "flex", gap: 12, alignItems: "baseline", opacity: p }}>
              <span style={{ fontFamily: displayFont, fontWeight: 700, fontSize: 34, color: colors.white }}>{s.label}</span>
              <span style={{ fontFamily: monoFont, fontSize: 17, color: "rgba(255,255,255,0.5)", textTransform: "uppercase", letterSpacing: "0.06em" }}>{s.use}</span>
            </div>
          </div>
        );
      })}
      <AbsoluteFill style={{ background: colors.white, opacity: flash, mixBlendMode: "overlay" }} />
    </AbsoluteFill>
  );
};

// ---------------------------------------------------------------- 8. agent (31.37 – 36.71)

const CALLS = [
  { at: 32.39, tool: "make_videos_for_app", note: "played the Simulator · 3 cuts" },
  { at: 33.44, tool: "analyze_recording", note: "3 taps · 2 pauses trimmed" },
  { at: 34.0, tool: "set_style", note: "Obsidian Desk · lens blur" },
  { at: 34.57, tool: "render_contact_sheet", note: "checked 24 frames" },
  { at: 35.1, tool: "export_project", note: "16:9 · 9:16 · App Store" },
];

const Agent: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const base = F(31.37);
  const len = F(36.71) - base;
  const prompt = "make a launch video of my app";
  const typed = Math.floor(interpolate(frame, [8, 8 + prompt.length * 1.6], [0, prompt.length], clamp));
  const result = spring({ frame: frame - (F(34.57) - base), fps, config: { damping: 16, stiffness: 120 } });
  const out = useOut(len, 10);
  return (
    <SlashIn dur={16}>
      <AbsoluteFill style={{ background: ink, opacity: out }}>
        <AbsoluteFill style={{ background: "radial-gradient(1000px 700px at 75% 50%, rgba(59,63,216,0.38), transparent 70%)" }} />
        <div style={{ position: "absolute", left: 120, top: 110 }}>
          <Label at={4} color={colors.amber}>Built-in MCP server · 33 tools</Label>
          <div style={{ height: 12 }} />
          <Rise text="Or let Claude Code cut it." at={8} size={70} />
        </div>
        {/* terminal */}
        <div
          style={{
            position: "absolute",
            left: 120,
            top: 330,
            width: 900,
            height: 560,
            borderRadius: 20,
            background: "#0E0F2B",
            boxShadow: "0 0 0 1px rgba(255,255,255,0.1), 0 40px 100px rgba(0,0,0,0.5)",
            padding: "30px 36px",
            fontFamily: monoFont,
            fontSize: 24,
            color: "rgba(255,255,255,0.88)",
          }}
        >
          <div style={{ display: "flex", gap: 9, marginBottom: 28 }}>
            {["#FF5F57", "#FEBC2E", "#28C840"].map((c) => (
              <div key={c} style={{ width: 13, height: 13, borderRadius: 7, background: c }} />
            ))}
          </div>
          <div>
            <span style={{ color: colors.amber }}>&gt; </span>
            {prompt.slice(0, typed)}
            <span style={{ opacity: frame % 40 < 20 && typed < prompt.length + 1 ? 1 : 0 }}>▍</span>
          </div>
          <div style={{ height: 26 }} />
          {CALLS.map((c) => {
            const p = interpolate(frame, [F(c.at) - base, F(c.at) - base + 12], [0, 1], { ...clamp, easing: expoOut });
            const ok = interpolate(frame, [F(c.at) - base + 14, F(c.at) - base + 20], [0, 1], clamp);
            return (
              <div key={c.tool} style={{ display: "flex", gap: 16, alignItems: "baseline", marginBottom: 16, opacity: p, transform: `translateY(${(1 - p) * 14}px)` }}>
                <span style={{ color: ok > 0.5 ? "#28C840" : "rgba(255,255,255,0.4)", width: 22 }}>{ok > 0.5 ? "✓" : "●"}</span>
                <span style={{ color: "#9EA2FF" }}>bezelcut.{c.tool}</span>
                <span style={{ color: "rgba(255,255,255,0.42)", fontSize: 19 }}>{c.note}</span>
              </div>
            );
          })}
        </div>
        {/* the result */}
        <div
          style={{
            position: "absolute",
            left: 1120,
            top: 250,
            width: 680,
            height: 680 * 9 / 16,
            borderRadius: 20,
            overflow: "hidden",
            opacity: result,
            transform: `translateY(${(1 - result) * 60}px) scale(${0.92 + 0.08 * result})`,
            boxShadow: "0 40px 120px rgba(0,0,0,0.6), 0 0 0 1px rgba(255,255,255,0.14)",
          }}
        >
          <Sequence from={F(34.57) - base} layout="none">
            <Clip src="ph2/fmt-16x9.mp4" from={0.2} />
          </Sequence>
        </div>
        <div style={{ position: "absolute", left: 1120, top: 250 + 680 * 9 / 16 + 24, opacity: result }}>
          <Label at={F(34.57) - base + 8}>Opens in Bezelcut · fully editable</Label>
        </div>
      </AbsoluteFill>
    </SlashIn>
  );
};

// ---------------------------------------------------------------- 9. end card (36.71 – 46.5)

const IconHalf: React.FC<{ side: "a" | "b"; p: number }> = ({ side, p }) => {
  // gap runs from (62%, 0) to (38%, 100%) of the icon, roughly the art's own diagonal
  const clip = side === "a" ? "polygon(0 0, 61% 0, 37% 100%, 0 100%)" : "polygon(63% 0, 100% 0, 100% 100%, 39% 100%)";
  const dir = side === "a" ? -1 : 1;
  const d = (1 - p) * 260;
  return (
    <Img
      src={staticFile("icon.png")}
      style={{
        position: "absolute",
        inset: 0,
        width: "100%",
        height: "100%",
        clipPath: clip,
        transform: `translate(${dir * d * 0.42}px, ${-dir * d}px)`,
        opacity: Math.min(1, p * 2),
      }}
    />
  );
};

const EndCard: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const base = F(36.71);
  const len = PH_FILM_FRAMES - base;
  const halves = spring({ frame: frame - 6, fps, config: { damping: 16, stiffness: 70, mass: 1.1 } });
  const joined = interpolate(frame, [F(37.83) - base - 4, F(37.83) - base + 26], [0, 1], clamp);
  const fadeAll = interpolate(frame, [len - F(1.1), len - 4], [1, 0], clamp);
  const bgDim = interpolate(frame, [0, 40], [0.2, 0.82], clamp);
  const bgBlur = interpolate(frame, [0, 50], [0, 22], clamp);
  const code = spring({ frame: frame - (F(41.7) - base), fps, config: { damping: 14, stiffness: 140 } });
  return (
    <AbsoluteFill style={{ background: ink, opacity: fadeAll }}>
      <AbsoluteFill style={{ transform: `scale(${interpolate(frame, [0, len], [1.12, 1.04])})`, filter: `blur(${bgBlur}px)` }}>
        <Clip src="ph2/final.mp4" from={0} />
      </AbsoluteFill>
      <AbsoluteFill style={{ background: `rgba(7,7,26,${bgDim})` }} />
      <AbsoluteFill style={{ alignItems: "center", justifyContent: "center" }}>
        <div style={{ position: "relative", width: 190, height: 190, marginBottom: 34 }}>
          <div
            style={{
              position: "absolute",
              inset: -60,
              borderRadius: 999,
              background: "radial-gradient(circle, rgba(123,92,255,0.55), transparent 65%)",
              opacity: joined,
              transform: `scale(${0.6 + joined * 0.5})`,
            }}
          />
          <IconHalf side="a" p={halves} />
          <IconHalf side="b" p={halves} />
        </div>
        <Rise text="Bezelcut" at={F(38.5) - base} size={132} tracking="-0.045em" />
        <div style={{ height: 18 }} />
        <Rise text="3D app demos from any screen recording." at={F(39.5) - base} size={38} weight={500} font={bodyFont} tracking="-0.01em" color="rgba(255,255,255,0.75)" stagger={2} />
        <div style={{ height: 40 }} />
        <div style={{ display: "flex", gap: 18, alignItems: "center" }}>
          <Label at={F(40.6) - base} color="rgba(255,255,255,0.7)">Mac · free to use · $49 once</Label>
        </div>
        <div style={{ height: 30 }} />
        <div
          style={{
            display: "flex",
            alignItems: "center",
            gap: 16,
            padding: "14px 16px 14px 26px",
            borderRadius: 16,
            background: "rgba(255,176,46,0.12)",
            boxShadow: "0 0 0 1px rgba(255,176,46,0.4)",
            transform: `scale(${0.8 + 0.2 * code})`,
            opacity: code,
          }}
        >
          <span style={{ fontFamily: bodyFont, fontSize: 24, color: colors.white }}>Launch week · 25% off</span>
          <span style={{ fontFamily: monoFont, fontWeight: 500, fontSize: 24, letterSpacing: "0.12em", color: ink, background: colors.amber, padding: "8px 16px", borderRadius: 10 }}>
            PRODUCTHUNT
          </span>
        </div>
        <div style={{ height: 30 }} />
        <Label at={F(42.6) - base} color="rgba(255,255,255,0.5)">bezelcut.com</Label>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

// ---------------------------------------------------------------- film

const At: React.FC<{ a: number; b: number; children: React.ReactNode; name: string }> = ({ a, b, children, name }) => (
  <Sequence from={F(a)} durationInFrames={F(b) - F(a) + 20} name={name}>
    {children}
  </Sequence>
);

export const PHLaunchFilm: React.FC = () => (
  <AbsoluteFill style={{ background: ink }}>
    <Audio src={staticFile("soundtrack.wav")} />
    <At a={0} b={4.81} name="Open">
      <Open />
    </At>
    <At a={4.81} b={9.08} name="Reveal">
      <Reveal />
    </At>
    <At a={9.08} b={13.4} name="Auto edit">
      <AutoEdit />
    </At>
    {HW.map((h, i) => (
      <At key={h.name} a={h.at} b={h.end} name={h.name}>
        <DeviceShot i={i} />
      </At>
    ))}
    <At a={20.87} b={24.96} name="Desks">
      <Desks />
    </At>
    <At a={24.96} b={27.05} name="Breath">
      <Breath />
    </At>
    <At a={27.05} b={31.37} name="Shapes">
      <Shapes />
    </At>
    <At a={31.37} b={36.71} name="Agent">
      <Agent />
    </At>
    <At a={36.71} b={46.5} name="End">
      <EndCard />
    </At>
    <Grain />
  </AbsoluteFill>
);
