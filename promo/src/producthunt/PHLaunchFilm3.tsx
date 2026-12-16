/**
 * Product Hunt launch film, v3: the Ultramock grammar. A black world, close-ups with
 * shallow focus, the app's own UI tilted in 3D, two or three words a card that blur in
 * and out. Every device frame is a Bezelcut render (public/ph3/*.mp4, demo-animator-cli
 * at 4K); the UI plates are window captures of Bezelcut 1.6.1 (public/ph3/ui-*.jpg).
 * Music: soundtrack.wav from 14 s, so its drop lands at 13.05 s here.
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

const FPS = 60;
export const PH3_FRAMES = Math.round(28.5 * FPS);
const F = (s: number) => Math.round(s * FPS);
const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
const ease = Easing.bezier(0.22, 1, 0.36, 1);
const SF = '"SF Pro Display", -apple-system, system-ui, sans-serif';
const SFT = '"SF Pro Text", -apple-system, system-ui, sans-serif';
const MONO = '"SF Mono", ui-monospace, Menlo, monospace';

// ---------------------------------------------------------------- type

/** Words that focus in one after another and defocus out at the end. */
const Words: React.FC<{
  text: string;
  at?: number;
  out?: number; // frame the words start leaving (relative), omit to stay
  size?: number;
  weight?: number;
  color?: string;
  dim?: string[]; // words drawn dimmer
  align?: "left" | "center";
}> = ({ text, at = 0, out, size = 76, weight = 600, color = "#fff", dim = [], align = "left" }) => {
  const frame = useCurrentFrame();
  const words = text.split(" ");
  const leave = out === undefined ? 0 : interpolate(frame, [out, out + 14], [0, 1], { ...clamp, easing: Easing.in(Easing.quad) });
  return (
    <div style={{ display: "flex", flexWrap: "wrap", justifyContent: align === "center" ? "center" : "flex-start", columnGap: size * 0.24 }}>
      {words.map((w, i) => {
        const p = interpolate(frame, [at + i * 5, at + i * 5 + 22], [0, 1], { ...clamp, easing: ease });
        const blur = (1 - p) * 18 + leave * 16;
        return (
          <span
            key={i}
            style={{
              fontFamily: SF,
              fontSize: size,
              fontWeight: weight,
              letterSpacing: "-0.025em",
              color: dim.includes(w) ? "rgba(255,255,255,0.42)" : color,
              opacity: p * (1 - leave),
              filter: `blur(${blur}px)`,
              transform: `translateY(${(1 - p) * 8}px) scale(${1 + (1 - p) * 0.04})`,
              display: "inline-block",
              textShadow: "0 2px 30px rgba(0,0,0,0.6)",
            }}
          >
            {w}
          </span>
        );
      })}
    </div>
  );
};

/** Polished-metal lettering with a sweeping highlight and a hint of colour fringe. */
const Chrome: React.FC<{ text: string; size: number }> = ({ text, size }) => {
  const frame = useCurrentFrame();
  const p = interpolate(frame, [0, 24], [0, 1], { ...clamp, easing: ease });
  const sweep = interpolate(frame, [0, 60], [-40, 140]);
  const base: React.CSSProperties = { fontFamily: SF, fontSize: size, fontWeight: 700, letterSpacing: "-0.035em", position: "absolute", inset: 0, textAlign: "center", whiteSpace: "nowrap" };
  return (
    <div style={{ position: "relative", height: size * 1.25, width: "100%", opacity: p, filter: `blur(${(1 - p) * 20}px)`, transform: `scale(${0.96 + p * 0.04})` }}>
      <div style={{ ...base, color: "rgba(255,40,80,0.55)", transform: "translateX(-3px)", mixBlendMode: "screen" }}>{text}</div>
      <div style={{ ...base, color: "rgba(40,120,255,0.55)", transform: "translateX(3px)", mixBlendMode: "screen" }}>{text}</div>
      <div
        style={{
          ...base,
          backgroundImage: `linear-gradient(180deg, #fdfdfd 0%, #cfd3da 38%, #6d717a 52%, #f4f5f7 62%, #8b8f98 100%), linear-gradient(100deg, transparent ${sweep - 12}%, rgba(255,255,255,0.95) ${sweep}%, transparent ${sweep + 12}%)`,
          backgroundBlendMode: "screen",
          WebkitBackgroundClip: "text",
          backgroundClip: "text",
          color: "transparent",
        }}
      >
        {text}
      </div>
    </div>
  );
};

// ---------------------------------------------------------------- plates

/** Each shot opens with a short focus pull from black and closes the same way. */
const Shot: React.FC<{ len: number; children: React.ReactNode; inF?: number; outF?: number }> = ({ len, children, inF = 10, outF = 8 }) => {
  const frame = useCurrentFrame();
  const a = interpolate(frame, [0, inF], [0, 1], { ...clamp, easing: ease });
  const b = interpolate(frame, [len - outF, len], [1, 0], clamp);
  return (
    <AbsoluteFill style={{ background: "#000" }}>
      <AbsoluteFill style={{ opacity: Math.min(a, b), filter: `blur(${(1 - a) * 14 + (1 - b) * 10}px)` }}>{children}</AbsoluteFill>
    </AbsoluteFill>
  );
};

/** A Bezelcut render, cropped in: zoom about a point, drifting. */
const Plate: React.FC<{ src: string; from?: number; zoom?: [number, number]; ox?: number; oy?: number; len: number; dx?: number; dy?: number; look?: string }> = ({ src, from = 0, zoom = [1, 1], ox = 50, oy = 50, len, dx = 0, dy = 0, look }) => {
  const frame = useCurrentFrame();
  const t = interpolate(frame, [0, len], [0, 1], clamp);
  const z = interpolate(t, [0, 1], zoom);
  return (
    <AbsoluteFill style={{ transform: `translate(${dx * t}px, ${dy * t}px) scale(${z})`, transformOrigin: `${ox}% ${oy}%`, filter: look }}>
      <Video src={staticFile(src)} muted trimBefore={F(from)} objectFit="cover" style={{ width: "100%", height: "100%" }} />
    </AbsoluteFill>
  );
};

/** The app's own window as a surface in space, with depth of field across it. */
const UIPlate: React.FC<{
  src: string;
  len: number;
  rx: number;
  ry: number;
  rz: number;
  scale: [number, number];
  x: [number, number];
  y: [number, number];
  focus?: [number, number]; // band centre in % along the mask axis, start → end
  maskAngle?: number;
}> = ({ src, len, rx, ry, rz, scale, x, y, focus = [45, 55], maskAngle = 180 }) => {
  const frame = useCurrentFrame();
  const t = interpolate(frame, [0, len], [0, 1], { ...clamp, easing: Easing.inOut(Easing.sin) });
  const s = interpolate(t, [0, 1], scale);
  const f = interpolate(t, [0, 1], focus);
  const plane: React.CSSProperties = { position: "absolute", left: 0, top: 0, width: 1920, height: 1200, borderRadius: 26, overflow: "hidden" };
  const mask = `linear-gradient(${maskAngle}deg, transparent ${f - 26}%, #000 ${f - 10}%, #000 ${f + 10}%, transparent ${f + 26}%)`;
  return (
    <AbsoluteFill style={{ perspective: 1500, perspectiveOrigin: "50% 40%" }}>
      <div
        style={{
          position: "absolute",
          left: 0,
          top: -60,
          width: 1920,
          height: 1200,
          transformStyle: "preserve-3d",
          transform: `translate(${interpolate(t, [0, 1], x)}px, ${interpolate(t, [0, 1], y)}px) rotateX(${rx}deg) rotateY(${ry}deg) rotateZ(${rz}deg) scale(${s})`,
        }}
      >
        <div style={{ ...plane, filter: "blur(9px) brightness(0.8)" }}>
          <Img src={staticFile(src)} style={{ width: "100%", height: "100%" }} />
        </div>
        <div style={{ ...plane, WebkitMaskImage: mask, maskImage: mask }}>
          <Img src={staticFile(src)} style={{ width: "100%", height: "100%" }} />
        </div>
      </div>
      <AbsoluteFill style={{ background: "radial-gradient(ellipse 75% 70% at 50% 45%, transparent 35%, rgba(0,0,0,0.85) 100%)" }} />
    </AbsoluteFill>
  );
};

const Shade: React.FC<{ side?: "left" | "bottom" | "center"; k?: number }> = ({ side = "left", k = 0.7 }) => (
  <AbsoluteFill
    style={{
      background:
        side === "left"
          ? `linear-gradient(90deg, rgba(0,0,0,${k}) 0%, rgba(0,0,0,0) 55%)`
          : side === "bottom"
            ? `linear-gradient(0deg, rgba(0,0,0,${k}) 0%, rgba(0,0,0,0) 50%)`
            : `radial-gradient(ellipse 50% 40% at 50% 50%, rgba(0,0,0,${k}), transparent)`,
    }}
  />
);

const Caption: React.FC<{ children: React.ReactNode; left?: number; top?: number; center?: boolean }> = ({ children, left = 150, top = 470, center }) =>
  center ? (
    <AbsoluteFill style={{ alignItems: "center", justifyContent: "center" }}>{children}</AbsoluteFill>
  ) : (
    <div style={{ position: "absolute", left, top }}>{children}</div>
  );

// ---------------------------------------------------------------- scenes

type S = { a: number; b: number };
const len = (s: S) => F(s.b) - F(s.a);

const T = {
  macro: { a: 0, b: 2.11 },
  duo: { a: 2.11, b: 4.07 },
  lid: { a: 4.07, b: 5.92 },
  chrome: { a: 5.92, b: 6.87 },
  timeline: { a: 6.87, b: 8.92 },
  scene: { a: 8.92, b: 10.96 },
  shapes: { a: 10.96, b: 15.16 },
  vivid: { a: 15.16, b: 17.37 },
  devices: { a: 17.37, b: 19.44 },
  claude: { a: 19.44, b: 21.69 },
  end: { a: 21.69, b: 24.9 },
  mark: { a: 24.9, b: 28.5 },
};

const Macro = () => {
  const L = len(T.macro);
  return (
    <Shot len={L} inF={24}>
      <Plate src="ph3/macro.mp4" from={0.6} zoom={[1.55, 1.75]} ox={58} oy={62} len={L} dx={-30} />
      <Shade />
      <Caption top={480}>
        <Words text="Record your app" at={26} out={L - 18} />
      </Caption>
    </Shot>
  );
};

const Duo = () => {
  const L = len(T.duo);
  return (
    <Shot len={L}>
      <Plate src="ph3/duo.mp4" from={1.5} zoom={[1.05, 1.16]} ox={62} oy={50} len={L} look="brightness(1.7) contrast(1.12) saturate(1.2)" />
      <Shade />
      <Caption>
        <Words text="Bezelcut films it in 3D" at={10} out={L - 16} />
      </Caption>
    </Shot>
  );
};

const Lid = () => {
  const L = len(T.lid);
  return (
    <Shot len={L}>
      <AbsoluteFill style={{ transform: "translateX(160px)" }}>
        <Plate src="ph3/lid.mp4" from={1.7} zoom={[1.2, 1.3]} ox={58} oy={52} len={L} />
      </AbsoluteFill>
      <Shade />
      <Caption>
        <Words text="On any device" at={10} out={L - 16} />
      </Caption>
    </Shot>
  );
};

const ChromeCard = () => {
  const L = len(T.chrome);
  const frame = useCurrentFrame();
  const out = interpolate(frame, [L - 12, L], [1, 0], clamp);
  return (
    <AbsoluteFill style={{ background: "#000", alignItems: "center", justifyContent: "center", opacity: out, filter: `blur(${(1 - out) * 14}px)` }}>
      <Chrome text="Studio-grade 3D" size={150} />
    </AbsoluteFill>
  );
};

/** Two angles on the app, a hard cut halfway, one caption across both. */
const TwoAngles: React.FC<{ s: S; first: (len: number) => React.ReactNode; second: (len: number) => React.ReactNode; caption: React.ReactNode }> = ({ s, first, second, caption }) => {
  const L = len(s);
  const h = Math.round(L / 2);
  return (
    <AbsoluteFill style={{ background: "#000" }}>
      <Sequence durationInFrames={h}>
        <Shot len={h} inF={10} outF={2}>{first(h)}</Shot>
      </Sequence>
      <Sequence from={h}>
        <Shot len={L - h} inF={3} outF={8}>{second(L - h)}</Shot>
      </Sequence>
      {caption}
    </AbsoluteFill>
  );
};

const Timeline = () => {
  const L = len(T.timeline);
  return (
    <TwoAngles
      s={T.timeline}
      first={(l) => (
        <>
          <UIPlate src="ph3/ui-edit1.jpg" len={l} rx={52} ry={0} rz={-9} scale={[1.9, 2.0]} x={[-120, -220]} y={[-640, -655]} focus={[70, 78]} />
          <Shade side="center" k={0.9} />
        </>
      )}
      second={(l) => (
        <>
          <UIPlate src="ph3/ui-edit1.jpg" len={l} rx={34} ry={24} rz={6} scale={[2.5, 2.6]} x={[-1500, -1580]} y={[-700, -720]} focus={[72, 76]} maskAngle={160} />
          <Shade side="center" k={0.9} />
        </>
      )}
      caption={
        <>
          <AbsoluteFill style={{ background: "radial-gradient(ellipse 34% 20% at 50% 50%, rgba(0,0,0,0.75), transparent)" }} />
          <Sequence durationInFrames={Math.round(L / 2)}>
            <Caption center>
              <Words text="It edits itself" at={10} out={Math.round(L / 2) - 10} align="center" size={88} />
            </Caption>
          </Sequence>
          <Sequence from={Math.round(L / 2)}>
            <Caption center>
              <Words text="Cuts pauses, zooms on taps" at={2} out={L - Math.round(L / 2) - 16} align="center" size={80} />
            </Caption>
          </Sequence>
        </>
      }
    />
  );
};

const Scene = () => {
  const L = len(T.scene);
  return (
    <TwoAngles
      s={T.scene}
      first={(l) => (
        <>
          <UIPlate src="ph3/ui-scene.jpg" len={l} rx={28} ry={-30} rz={-4} scale={[1.75, 1.85]} x={[-900, -960]} y={[-140, -165]} focus={[62, 70]} maskAngle={100} />
          <Shade />
        </>
      )}
      second={(l) => (
        <>
          <UIPlate src="ph3/ui-scene.jpg" len={l} rx={14} ry={18} rz={2} scale={[1.5, 1.58]} x={[-340, -400]} y={[170, 160]} focus={[55, 62]} maskAngle={100} />
          <Shade k={0.92} />
        </>
      )}
      caption={
        <>
          <Sequence durationInFrames={Math.round(L / 2)}>
            <Caption>
              <Words text="Set the scene" at={10} out={Math.round(L / 2) - 10} />
            </Caption>
          </Sequence>
          <Sequence from={Math.round(L / 2)}>
            <Caption>
              <Words text="Any desk, any light" at={2} out={L - Math.round(L / 2) - 16} />
            </Caption>
          </Sequence>
        </>
      }
    />
  );
};

const SHAPES = [
  { src: "ph3/fmt-9x16.mp4", w: 428, h: 760, at: 10.96, label: "9:16", zoom: 1.25 },
  { src: "ph3/fmt-4x5.mp4", w: 584, h: 730, at: 12.35, label: "4:5", zoom: 1.4 },
  { src: "ph3/fmt-1x1.mp4", w: 700, h: 700, at: 12.7, label: "1:1", zoom: 1.55 },
  { src: "ph3/fmt-16x9.mp4", w: 1230, h: 692, at: 13.05, label: "16:9", zoom: 1.85 },
];

/** One recording becomes every shape: a single frame that springs through the formats. */
const Shapes = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const L = len(T.shapes);
  const base = F(T.shapes.a);
  const rel = (s: number) => F(s) - base;
  let w = SHAPES[0].w;
  let h = SHAPES[0].h;
  const mix: number[] = [1, 0, 0, 0];
  for (let i = 1; i < SHAPES.length; i++) {
    const p = spring({ frame: frame - rel(SHAPES[i].at), fps, config: { damping: 16, stiffness: 190 } });
    w += (SHAPES[i].w - SHAPES[i - 1].w) * p;
    h += (SHAPES[i].h - SHAPES[i - 1].h) * p;
    const c = Math.min(1, Math.max(0, p * 1.6));
    for (let k = 0; k < i; k++) mix[k] *= 1 - c;
    mix[i] = c;
  }
  const idx = SHAPES.reduce((k, sh, i) => (frame >= rel(sh.at) ? i : k), 0);
  const swap = rel(12.01);
  const cam = interpolate(frame, [rel(13.05), L], [1.0, 1.07], clamp);
  const cy = 600;
  return (
    <Shot len={L} inF={14}>
      <AbsoluteFill style={{ transform: `scale(${cam})` }}>
        <div style={{ position: "absolute", left: 960 - w / 2, top: cy - h / 2, width: w, height: h, borderRadius: 30, overflow: "hidden", background: "#0a0a0a", boxShadow: "0 0 0 1.5px rgba(255,255,255,0.22), 0 40px 120px rgba(0,0,0,0.8)" }}>
          {SHAPES.map((sh, i) => (
            <AbsoluteFill key={sh.src} style={{ opacity: mix[i] }}>
              <Video src={staticFile(sh.src)} muted trimBefore={F(1.6)} objectFit="cover" style={{ width: "100%", height: "100%", transform: `scale(${sh.zoom})`, transformOrigin: "50% 22%" }} />
            </AbsoluteFill>
          ))}
          <div style={{ position: "absolute", left: 26, top: 22, fontFamily: MONO, fontWeight: 600, fontSize: 34, color: "#fff", background: "rgba(0,0,0,0.55)", padding: "6px 16px", borderRadius: 12, opacity: frame >= swap - 6 ? 1 : 0 }}>
            {SHAPES[idx].label}
          </div>
        </div>
      </AbsoluteFill>
      <Sequence durationInFrames={swap}>
        <div style={{ position: "absolute", left: 0, right: 0, top: 70 }}>
          <Words text="One recording" at={8} out={swap - 14} align="center" size={84} />
        </div>
      </Sequence>
      <Sequence from={swap}>
        <div style={{ position: "absolute", left: 0, right: 0, top: 70 }}>
          <Words text="Every shape" at={0} out={L - swap - 16} align="center" size={84} />
        </div>
      </Sequence>
    </Shot>
  );
};

const Vivid = () => {
  const L = len(T.vivid);
  return (
    <Shot len={L} inF={6}>
      <Plate src="ph3/vivid.mp4" from={0.9} zoom={[1.08, 1.18]} ox={50} oy={50} len={L} />
      <Shade k={0.35} />
      <Caption>
        <Words text="In your colours" at={8} out={L - 16} />
      </Caption>
    </Shot>
  );
};

const FLASH = [
  { src: "ph3/d-galaxy.mp4", at: 17.37, ox: 50, oy: 45, from: 0.6 },
  { src: "ph3/d-pixel.mp4", at: 17.72, ox: 50, oy: 50, from: 0.8 },
  { src: "ph3/d-watch.mp4", at: 18.06, ox: 52, oy: 50, from: 0.8 },
  { src: "ph3/lid.mp4", at: 18.41, ox: 55, oy: 50, from: 3.0 },
  { src: "ph3/duo.mp4", at: 18.75, ox: 60, oy: 50, from: 3.3 },
  { src: "ph3/d-promax.mp4", at: 19.1, ox: 49, oy: 50, from: 0.8 },
];

const Devices = () => {
  const frame = useCurrentFrame();
  const L = len(T.devices);
  const base = F(T.devices.a);
  const idx = FLASH.reduce((k, f, i) => (frame >= F(f.at) - base ? i : k), 0);
  const fl = FLASH[idx];
  const start = F(fl.at) - base;
  const end = idx < FLASH.length - 1 ? F(FLASH[idx + 1].at) - base : L;
  return (
    <AbsoluteFill style={{ background: "#000" }}>
      <Sequence from={start} durationInFrames={end - start} key={idx}>
        <Shot len={end - start} inF={3} outF={2}>
          <Plate src={fl.src} from={fl.from} zoom={[1.04, 1.1]} ox={fl.ox} oy={fl.oy} len={end - start} dx={240} />
        </Shot>
      </Sequence>
      <Shade k={0.75} />
      <Caption>
        <div style={{ width: 640 }}><Words text="iPhone, Android, Mac, Watch" at={4} out={L - 14} size={80} /></div>
      </Caption>
    </AbsoluteFill>
  );
};

const Claude = () => {
  const frame = useCurrentFrame();
  const L = len(T.claude);
  const l1 = "claude mcp add bezelcut -- \\";
  const l2 = '  "/Applications/Bezelcut.app/Contents/MacOS/bezelcut-mcp"';
  const cmd = l1 + l2;
  const typed = Math.floor(interpolate(frame, [14, 14 + cmd.length * 0.75], [0, cmd.length], clamp));
  const t = interpolate(frame, [0, L], [0, 1], clamp);
  const mask = `linear-gradient(180deg, rgba(0,0,0,0.35) 0%, #000 22%, #000 88%, rgba(0,0,0,0.35) 100%)`;
  const term = (
    <div style={{ width: 1600, height: 600, borderRadius: 28, background: "#0b0b0d", boxShadow: "0 0 0 1px rgba(255,255,255,0.09)", padding: "44px 56px", fontFamily: MONO, fontSize: 42, lineHeight: 1.5, color: "rgba(255,255,255,0.9)" }}>
      <div style={{ display: "flex", gap: 12, marginBottom: 40 }}>
        {["#FF5F57", "#FEBC2E", "#28C840"].map((c) => (
          <div key={c} style={{ width: 16, height: 16, borderRadius: 8, background: c }} />
        ))}
      </div>
      <div style={{ color: "rgba(255,255,255,0.35)" }}># one line, and your agent can film your app</div>
      <div style={{ whiteSpace: "pre" }}>
        <span style={{ color: "#D97757" }}>$ </span>
        {l1.slice(0, typed)}
        {typed > l1.length && <br />}
        {typed > l1.length && <span style={{ whiteSpace: "pre" }}>{l2.slice(0, typed - l1.length)}</span>}
        <span style={{ opacity: frame % 36 < 18 ? 1 : 0 }}>▍</span>
      </div>
      <div style={{ marginTop: 24, color: "rgba(255,255,255,0.45)", opacity: typed >= cmd.length ? 1 : 0 }}>Added stdio MCP server bezelcut to local config</div>
    </div>
  );
  return (
    <Shot len={L}>
      <AbsoluteFill style={{ perspective: 1400 }}>
        <div style={{ position: "absolute", left: 160, top: 360, transformStyle: "preserve-3d", transform: `translateX(${-30 * t}px) rotateX(10deg) rotateY(-8deg) rotateZ(-1deg) scale(${1.12 + 0.04 * t})` }}>
          <div style={{ position: "absolute", filter: "blur(10px)", opacity: 0.5 }}>{term}</div>
          <div style={{ position: "relative", WebkitMaskImage: mask, maskImage: mask }}>{term}</div>
        </div>
      </AbsoluteFill>
      <AbsoluteFill style={{ background: "radial-gradient(ellipse 85% 80% at 50% 55%, transparent 45%, rgba(0,0,0,0.85) 100%)" }} />
      <Caption left={210} top={120}>
        <Words text="Or let Claude make it" at={8} out={L - 16} size={84} />
      </Caption>
    </Shot>
  );
};

const End = () => {
  const L = len(T.end);
  return (
    <Shot len={L} outF={14}>
      <AbsoluteFill style={{ transform: "translateX(400px)" }}>
        <Plate src="ph3/endphone.mp4" from={1.5} zoom={[1.45, 1.55]} ox={50} oy={42} len={L} />
      </AbsoluteFill>
      <Shade k={0.6} />
      <Caption left={170} top={400}>
        <div style={{ width: 760 }}>
          <Words text="Your app, filmed" at={F(0.35)} out={L - 22} size={112} weight={700} />
        </div>
      </Caption>
    </Shot>
  );
};

const Mark = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const L = len(T.mark);
  const halves = spring({ frame: frame - 4, fps, config: { damping: 18, stiffness: 80 } });
  const fade = interpolate(frame, [L - 40, L - 4], [1, 0], clamp);
  const half = (side: "a" | "b") => {
    const clip = side === "a" ? "polygon(0 0, 61% 0, 37% 100%, 0 100%)" : "polygon(63% 0, 100% 0, 100% 100%, 39% 100%)";
    const d = (1 - halves) * (side === "a" ? -1 : 1);
    return (
      <Img
        src={staticFile("icon.png")}
        style={{ position: "absolute", inset: 0, width: "100%", height: "100%", clipPath: clip, transform: `translate(${d * 50}px, ${-d * 120}px)`, opacity: Math.min(1, halves * 2), filter: `blur(${(1 - halves) * 8}px)` }}
      />
    );
  };
  return (
    <AbsoluteFill style={{ background: "#000", alignItems: "center", justifyContent: "center", opacity: fade }}>
      <div style={{ display: "flex", alignItems: "center", gap: 30 }}>
        <div style={{ position: "relative", width: 104, height: 104 }}>
          {half("a")}
          {half("b")}
        </div>
        <Words text="Bezelcut" at={22} size={104} weight={700} />
      </div>
      <div style={{ height: 44 }} />
      <Words text="For Mac · Free to try · bezelcut.com" at={50} size={58} weight={500} color="rgba(255,255,255,0.78)" align="center" />
      <div style={{ height: 28 }} />
      <div style={{ fontFamily: SFT, fontSize: 44, fontWeight: 500, color: "rgba(255,255,255,0.68)", opacity: interpolate(frame, [80, 100], [0, 1], clamp), letterSpacing: "0.02em" }}>
        Launch week · <span style={{ color: "#FFB02E", fontFamily: MONO, letterSpacing: "0.1em" }}>PRODUCTHUNT</span> · 25% off
      </div>
    </AbsoluteFill>
  );
};

// ---------------------------------------------------------------- film

const At: React.FC<{ s: S; name: string; children: React.ReactNode }> = ({ s, name, children }) => (
  <Sequence from={F(s.a)} durationInFrames={len(s)} name={name}>
    {children}
  </Sequence>
);

export const PHLaunchFilm3: React.FC = () => {
  const frame = useCurrentFrame();
  const vol = interpolate(frame, [0, 18, PH3_FRAMES - 90, PH3_FRAMES], [0, 1, 1, 0], clamp);
  return (
    <AbsoluteFill style={{ background: "#000" }}>
      <Audio src={staticFile("soundtrack.wav")} trimBefore={F(14)} volume={vol} />
      <At s={T.macro} name="Macro"><Macro /></At>
      <At s={T.duo} name="Duo"><Duo /></At>
      <At s={T.lid} name="Lid"><Lid /></At>
      <At s={T.chrome} name="Chrome"><ChromeCard /></At>
      <At s={T.timeline} name="Timeline"><Timeline /></At>
      <At s={T.scene} name="Scene"><Scene /></At>
      <At s={T.shapes} name="Shapes"><Shapes /></At>
      <At s={T.vivid} name="Vivid"><Vivid /></At>
      <At s={T.devices} name="Devices"><Devices /></At>
      <At s={T.claude} name="Claude"><Claude /></At>
      <At s={T.end} name="End"><End /></At>
      <At s={T.mark} name="Mark"><Mark /></At>
    </AbsoluteFill>
  );
};
