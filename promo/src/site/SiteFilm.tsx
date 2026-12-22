/**
 * The film behind "Play the film" on bezelcut.com: one light app on a pale grey floor,
 * the hero loop's look. Every device frame is a Bezelcut render of the Drift app.
 * The clips aren't in git: they, and the scripts that render them, are in
 * ~/Movies/Bezelcut/Site film (pass its public/ folder as --public-dir).
 * Music: soundtrack.wav from 14 s, so its drop lands at 13.05 s, on the last shape.
 */
import React from "react";
import { AbsoluteFill, Easing, Img, Sequence, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig } from "remotion";
import { Audio, Video } from "@remotion/media";
import { loadFont } from "@remotion/fonts";

const FPS = 60;
const F = (s: number) => Math.round(s * FPS);
export const SITE_FILM_FRAMES = F(28.5);
const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
const ease = Easing.bezier(0.22, 1, 0.36, 1);

const GREY = "#E8E7EA";
const INK = "#0E0E11";
const COBALT = "#2B36F0";
const DISPLAY = "Instrument Sans Film";
const MONO = "JetBrains Mono Film";
loadFont({ family: DISPLAY, url: staticFile("f/instrument-sans.woff2"), weight: "400 700" });
loadFont({ family: MONO, url: staticFile("f/jetbrains-mono.woff2"), weight: "400 500" });

const Words: React.FC<{ text: string; at?: number; out?: number; size?: number; color?: string; weight?: number; center?: boolean }> = ({ text, at = 0, out, size = 104, color = INK, weight = 650, center }) => {
  const frame = useCurrentFrame();
  const leave = out === undefined ? 0 : interpolate(frame, [out, out + 10], [0, 1], clamp);
  return (
    <div style={{ display: "flex", flexWrap: "wrap", justifyContent: center ? "center" : "flex-start", columnGap: size * 0.23, opacity: 1 - leave }}>
      {text.split(" ").map((w, i) => {
        const p = interpolate(frame, [at + i * 4, at + i * 4 + 26], [0, 1], { ...clamp, easing: ease });
        return (
          <span key={i} style={{ fontFamily: DISPLAY, fontSize: size, lineHeight: 1.04, fontWeight: weight, letterSpacing: "-0.045em", color, opacity: p, transform: `translateY(${(1 - p) * 26}px)`, display: "inline-block" }}>
            {w}
          </span>
        );
      })}
    </div>
  );
};

const Left: React.FC<{ children: React.ReactNode; width?: number }> = ({ children, width = 720 }) => (
  <AbsoluteFill style={{ justifyContent: "center", paddingLeft: 130 }}>
    <div style={{ width }}>{children}</div>
  </AbsoluteFill>
);

const Clip: React.FC<{ src: string; from?: number; zoom?: [number, number]; o?: string; len: number }> = ({ src, from = 0, zoom = [1, 1.04], o = "62% 50%", len }) => {
  const frame = useCurrentFrame();
  return (
    <AbsoluteFill style={{ transform: `scale(${interpolate(frame, [0, len], zoom, clamp)})`, transformOrigin: o }}>
      <Video src={staticFile(`f/${src}`)} muted trimBefore={F(from)} objectFit="cover" style={{ width: "100%", height: "100%" }} />
    </AbsoluteFill>
  );
};

type P = { len: number };

/** The raw take, flat; the next cut turns the same screen into a device. */
const Flat: React.FC<P> = ({ len }) => {
  const frame = useCurrentFrame();
  const p = interpolate(frame, [0, 30], [0, 1], { ...clamp, easing: ease });
  const s = interpolate(frame, [0, len], [1, 1.03]);
  return (
    <AbsoluteFill>
      <div style={{ position: "absolute", left: 1010, top: 90, width: 414, height: 900, borderRadius: 46, overflow: "hidden", background: "#fff", boxShadow: "0 30px 70px -30px rgba(14,14,17,0.28)", opacity: p, transform: `translateY(${(1 - p) * 60}px) scale(${s})` }}>
        <Video src={staticFile("f/flat.mp4")} muted objectFit="cover" style={{ width: "100%", height: "100%" }} />
      </div>
      <Left><Words text="Record your app." at={14} /></Left>
    </AbsoluteFill>
  );
};

const Shot: React.FC<P & { src: string; text?: string; from?: number; zoom?: [number, number]; o?: string; color?: string; width?: number; size?: number }> = ({ text, color, width, size, ...clip }) => (
  <AbsoluteFill>
    <Clip {...clip} />
    {text && <Left width={width}><Words text={text} at={6} color={color} size={size} /></Left>}
  </AbsoluteFill>
);

/** The real editor window, tilted on the same floor. */
const Editor: React.FC<P> = ({ len }) => {
  const frame = useCurrentFrame();
  const t = interpolate(frame, [0, len], [0, 1], { ...clamp, easing: Easing.out(Easing.quad) });
  return (
    <AbsoluteFill style={{ perspective: 2200 }}>
      <Img
        src={staticFile("f/ui-edit.webp")}
        style={{ position: "absolute", left: 830, top: 30, width: 1600, height: 1000, borderRadius: 22, boxShadow: "0 60px 110px -40px rgba(14,14,17,0.45)", transformOrigin: "0% 50%", transform: `translateX(${40 - 70 * t}px) rotateY(${-20 + 4 * t}deg) rotateX(5deg) scale(${1 + 0.03 * t})` }}
      />
      <Left width={600}>
        <Sequence layout="none" durationInFrames={Math.round(len / 2)}><Words text="It edits itself." at={6} size={96} /></Sequence>
        <Sequence layout="none" from={Math.round(len / 2)}><Words text="Waits cut. Taps zoomed." at={0} size={96} /></Sequence>
      </Left>
    </AbsoluteFill>
  );
};

/** Wordless: both rooms are framed alike, so day to night is a match cut. */
const Desks: React.FC<P> = ({ len }) => {
  const h = Math.round(len / 2);
  return (
    <AbsoluteFill>
      <Sequence durationInFrames={h}><Clip len={h} src="day.mp4" from={0.25} zoom={[1.06, 1.08]} o="50% 50%" /></Sequence>
      <Sequence from={h}><Clip len={len - h} src="night.mp4" from={0.25} zoom={[1.08, 1.1]} o="50% 50%" /></Sequence>
    </AbsoluteFill>
  );
};

const SHAPES = [
  { src: "fmt-9x16", w: 422, h: 750, at: 0, label: "9:16" },
  { src: "fmt-4x5", w: 600, h: 750, at: 1.39, label: "4:5" },
  { src: "fmt-1x1", w: 750, h: 750, at: 1.74, label: "1:1" },
  { src: "fmt-16x9", w: 1333, h: 750, at: 2.09, label: "16:9" },
];

const Shapes: React.FC<P> = ({ len }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  let w = SHAPES[0].w;
  const mix = [1, 0, 0, 0];
  for (let i = 1; i < SHAPES.length; i++) {
    const p = spring({ frame: frame - F(SHAPES[i].at), fps, config: { damping: 20, stiffness: 190 } });
    w += (SHAPES[i].w - SHAPES[i - 1].w) * p;
    mix[i] = Math.min(1, Math.max(0, p * 2));
  }
  const now = SHAPES.reduce((k, s, i) => (frame >= F(s.at) ? i : k), 0);
  const swap = F(1.05);
  return (
    <AbsoluteFill>
      <div style={{ position: "absolute", left: 0, right: 0, top: 62 }}>
        <Sequence layout="none" durationInFrames={swap}><Words center text="One recording." at={4} size={96} /></Sequence>
        <Sequence layout="none" from={swap}><Words center text="Every shape." size={96} /></Sequence>
      </div>
      <div style={{ position: "absolute", left: 960 - w / 2, top: 230, width: w, height: 750, borderRadius: 34, overflow: "hidden", transform: `scale(${interpolate(frame, [F(2.09), len], [1, 1.03], clamp)})` }}>
        {SHAPES.map((s, i) => (
          // Each clip keeps its own shape while the frame moves, so no phone is stretched.
          <div key={s.src} style={{ position: "absolute", left: "50%", top: 0, width: Math.max(w, s.w), height: 750, transform: "translateX(-50%)", opacity: mix[i] }}>
            <Video src={staticFile(`f/${s.src}.mp4`)} muted objectFit="cover" style={{ width: "100%", height: "100%" }} />
          </div>
        ))}
      </div>
      <div style={{ position: "absolute", left: 0, right: 0, bottom: 34, textAlign: "center", fontFamily: DISPLAY, fontWeight: 600, fontSize: 38, color: "#5D5D66" }}>{SHAPES[now].label}</div>
    </AbsoluteFill>
  );
};

const RUN: { src: string; at: number; from: number; zoom: number; o: string }[] = [
  { src: "android.mp4", at: 0, from: 1.4, zoom: 1.12, o: "64% 30%" },
  { src: "watch.mp4", at: 0.69, from: 1.2, zoom: 1.0, o: "50% 50%" },
  { src: "mac.mp4", at: 1.04, from: 2.2, zoom: 1.1, o: "66% 50%" },
  { src: "back.mp4", at: 1.38, from: 0.8, zoom: 1.1, o: "62% 40%" },
  { src: "promax.mp4", at: 1.73, from: 1.6, zoom: 1.1, o: "64% 40%" },
];

const Devices: React.FC<P> = ({ len }) => (
  <AbsoluteFill>
    {RUN.map((r, i) => {
      const a = F(r.at);
      const b = i + 1 < RUN.length ? F(RUN[i + 1].at) : len;
      return (
        <Sequence key={r.src} from={a} durationInFrames={b - a}>
          <Clip len={b - a} src={r.src} from={r.from} zoom={[r.zoom, r.zoom + 0.02]} o={r.o} />
        </Sequence>
      );
    })}
    <Left width={530}><Words text="iPhone, Android, Mac, Watch." at={4} size={92} /></Left>
  </AbsoluteFill>
);

const Agent: React.FC<P> = () => {
  const frame = useCurrentFrame();
  const ask = "Film my app. Zoom in on every tap.";
  const typed = Math.floor(interpolate(frame, [12, 58], [0, ask.length], clamp));
  const rows = [["analyze_recording", "4 taps found"], ["apply_board", "Camera moves, cuts"], ["export_project", "Ready"]];
  return (
    <AbsoluteFill>
      <Left width={600}><Words text="Or let your agent do it." at={4} /></Left>
      <div style={{ position: "absolute", left: 860, top: 270, width: 930, height: 540, borderRadius: 36, background: "#fff", boxShadow: "0 40px 90px -40px rgba(14,14,17,0.28)", padding: 48 }}>
        <div style={{ background: "#F1F1F4", borderRadius: 20, padding: "28px 32px", fontFamily: DISPLAY, fontWeight: 500, fontSize: 40, letterSpacing: "-0.02em", color: INK, height: 104 }}>
          {ask.slice(0, typed)}<span style={{ color: COBALT, opacity: typed < ask.length ? 1 : 0 }}>|</span>
        </div>
        {rows.map(([a, b], i) => {
          const p = interpolate(frame, [64 + i * 14, 80 + i * 14], [0, 1], { ...clamp, easing: ease });
          return (
            <div key={a} style={{ display: "flex", justifyContent: "space-between", padding: "30px 8px", borderBottom: i < 2 ? "2px solid #EDEDF0" : "none", opacity: p, transform: `translateY(${(1 - p) * 16}px)` }}>
              <span style={{ fontFamily: MONO, fontSize: 32, color: i === 2 ? COBALT : INK }}>{a}</span>
              <span style={{ fontFamily: DISPLAY, fontSize: 34, color: "#5D5D66" }}>{b}</span>
            </div>
          );
        })}
      </div>
    </AbsoluteFill>
  );
};

const Mark: React.FC<P> = ({ len }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const p = spring({ frame, fps, config: { damping: 20, stiffness: 110 } });
  return (
    <AbsoluteFill style={{ background: "#fff", alignItems: "center", justifyContent: "center", opacity: 1 }}>
      <div style={{ display: "flex", alignItems: "center", gap: 34 }}>
        <Img src={staticFile("f/icon.png")} style={{ width: 132, height: 132, opacity: Math.min(1, p * 1.5), transform: `scale(${0.8 + 0.2 * p})` }} />
        <Words text="Bezelcut" at={6} size={136} />
      </div>
      <div style={{ height: 40 }} />
      <Words center text="Free to try on Mac. bezelcut.com" at={24} size={52} weight={500} color="#5D5D66" />
      <div style={{ width: len, height: 0 }} />
    </AbsoluteFill>
  );
};

// Cuts sit on the music's beats, the same marks the launch film used.
const CUTS: { a: number; b: number; el: (len: number) => React.ReactNode }[] = [
  { a: 0, b: 2.11, el: (l) => <Flat len={l} /> },
  { a: 2.11, b: 4.07, el: (l) => <Shot len={l} src="phone.mp4" from={1.1} zoom={[1.26, 1.36]} o="62% 34%" text={"Bezelcut films it in\u00a03D."} width={440} size={100} /> },
  { a: 4.07, b: 5.92, el: (l) => <Shot len={l} src="mac.mp4" from={0.5} o="66% 55%" text="On any device." width={560} /> },
  { a: 5.92, b: 6.87, el: (l) => <Shot len={l} src="back.mp4" from={0.8} zoom={[1.5, 1.58]} o="62% 30%" /> },
  { a: 6.87, b: 8.92, el: (l) => <Editor len={l} /> },
  { a: 8.92, b: 10.96, el: (l) => <Desks len={l} /> },
  { a: 10.96, b: 15.16, el: (l) => <Shapes len={l} /> },
  { a: 15.16, b: 17.37, el: (l) => <Shot len={l} src="colour.mp4" from={0.7} zoom={[1.12, 1.2]} o="66% 40%" text="In your colours." color="#fff" /> },
  { a: 17.37, b: 19.44, el: (l) => <Devices len={l} /> },
  { a: 19.44, b: 21.69, el: (l) => <Agent len={l} /> },
  { a: 21.69, b: 24.9, el: (l) => <Shot len={l} src="duo.mp4" from={1.0} o="66% 50%" text="Your app, filmed." width={560} size={112} /> },
  { a: 24.9, b: 28.5, el: (l) => <Mark len={l} /> },
];

export const SiteFilm: React.FC = () => {
  const frame = useCurrentFrame();
  return (
    <AbsoluteFill style={{ background: GREY }}>
      <Audio src={staticFile("f/soundtrack.wav")} trimBefore={F(14)} volume={interpolate(frame, [0, 18, SITE_FILM_FRAMES - 90, SITE_FILM_FRAMES], [0, 1, 1, 0], clamp)} />
      {CUTS.map((c) => (
        <Sequence key={c.a} from={F(c.a)} durationInFrames={F(c.b) - F(c.a)} style={{ background: GREY }}>
          {c.el(F(c.b) - F(c.a))}
        </Sequence>
      ))}
    </AbsoluteFill>
  );
};
