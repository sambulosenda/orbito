import React from "react";
import { AbsoluteFill, Easing, interpolate, useCurrentFrame } from "remotion";
import { uiSans as sans } from "../theme";

// A made-up music app, drawn at 402 x 874 points and scaled 3x: the "screen recording" the site
// feeds to Orbito. A swipe along the carousel, then three taps: open the album, play, favourite.
// Tap times and places are mirrored in footage/tempo-taps.json.
export const SAMPLE_FPS = 60;
export const SAMPLE_FRAMES = 600;
const S = 3;
const T = { swipeA: 76, swipeB: 128, tapAlbum: 180, tapPlay: 312, tapHeart: 444 };

const bg = "#F6F5FA";
const ink = "#15131F";
const dim = "#8B8898";
const hair = "#E7E5EF";
const white = "#FFFFFF";
const rose = "#FF5E8A";

const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
const out = Easing.bezier(0.2, 0.9, 0.2, 1);
const soft = Easing.bezier(0.32, 0.72, 0, 1);
const num: React.CSSProperties = { fontVariantNumeric: "tabular-nums" };

const albums = [
  { title: "Soft Machines", artist: "Ines Okafor", time: "2:58" },
  { title: "Night Drive", artist: "Halcyon Fields", time: "3:42" },
  { title: "Tidewater", artist: "Marlow & June", time: "4:10" },
  { title: "Paper Moons", artist: "The Quiet Hours", time: "3:05" },
  { title: "Low Sun", artist: "Adaeze Bright", time: "2:47" },
];

// Cover art, drawn rather than photographed, so it holds up at any size.
const Cover: React.FC<{ kind: number; size: number | string; radius?: number; style?: React.CSSProperties }> = ({
  kind,
  size,
  radius = 0,
  style,
}) => {
  const id = `c${kind}`;
  const art = [
    <>
      <defs>
        <linearGradient id={`${id}a`} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#7C88FF" />
          <stop offset="1" stopColor="#3B3FD8" />
        </linearGradient>
      </defs>
      <rect width="100" height="100" fill={`url(#${id}a)`} />
      <circle cx="38" cy="44" r="27" fill="#FFF3D6" opacity="0.92" />
      <circle cx="62" cy="58" r="27" fill="#14124A" opacity="0.9" />
      <circle cx="50" cy="51" r="9" fill="#FFB02E" />
    </>,
    <>
      <defs>
        <linearGradient id={`${id}a`} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#170F4F" />
          <stop offset="0.55" stopColor="#6B28C9" />
          <stop offset="1" stopColor="#FF5E8A" />
        </linearGradient>
        <linearGradient id={`${id}b`} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#FFE08A" />
          <stop offset="1" stopColor="#FF7A59" />
        </linearGradient>
      </defs>
      <rect width="100" height="100" fill={`url(#${id}a)`} />
      {[
        [14, 16, 0.9],
        [78, 12, 0.7],
        [88, 30, 0.5],
        [30, 8, 0.5],
        [62, 22, 0.6],
      ].map(([x, y, o]) => (
        <circle key={`${x}`} cx={x} cy={y} r="0.9" fill="#fff" opacity={o} />
      ))}
      <circle cx="50" cy="54" r="25" fill={`url(#${id}b)`} />
      {[58, 64.5, 70, 74.5].map((y, i) => (
        <rect key={y} x="20" y={y} width="60" height={1.6 + i * 0.7} fill="#B63FA6" />
      ))}
      <rect x="0" y="79" width="100" height="21" fill="#170F4F" />
      {[-60, -30, -12, 0, 12, 30, 60].map((dx) => (
        <line key={dx} x1="50" y1="79" x2={50 + dx * 1.9} y2="100" stroke="#FF5E8A" strokeWidth="0.6" opacity="0.7" />
      ))}
      {[83, 88.5, 95.5].map((y) => (
        <line key={y} x1="0" y1={y} x2="100" y2={y} stroke="#FF5E8A" strokeWidth="0.6" opacity="0.7" />
      ))}
    </>,
    <>
      <defs>
        <linearGradient id={`${id}a`} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#19C6B1" />
          <stop offset="1" stopColor="#0A4F8A" />
        </linearGradient>
      </defs>
      <rect width="100" height="100" fill={`url(#${id}a)`} />
      {[18, 32, 46, 60, 74].map((r, i) => (
        <circle key={r} cx="50" cy="108" r={r} fill="none" stroke="#E9FFFB" strokeWidth="5" opacity={0.9 - i * 0.15} />
      ))}
    </>,
    <>
      <rect width="100" height="100" fill="#EDE6D8" />
      <circle cx="48" cy="50" r="28" fill="#15131F" />
      <circle cx="59" cy="43" r="24" fill="#EDE6D8" />
      <circle cx="76" cy="76" r="4" fill="#E5482F" />
    </>,
    <>
      <rect width="100" height="100" fill="#FF5A4D" />
      <path d="M 14 68 A 36 36 0 0 1 86 68 Z" fill="#FFF1DC" />
      <rect x="0" y="68" width="100" height="32" fill="#C7372F" />
      {[76, 84, 92].map((y) => (
        <rect key={y} x="22" y={y} width="56" height="2.4" fill="#FFF1DC" opacity="0.55" />
      ))}
    </>,
  ][kind];
  return (
    <svg
      viewBox="0 0 100 100"
      preserveAspectRatio="xMidYMid slice"
      style={{ width: size, height: size, borderRadius: radius, display: "block", flexShrink: 0, ...style }}
    >
      {art}
    </svg>
  );
};

const Icon: React.FC<{ d: string; size?: number; color?: string; fill?: boolean; width?: number }> = ({
  d,
  size = 24,
  color = ink,
  fill = false,
  width = 2.2,
}) => (
  <svg width={size} height={size} viewBox="0 0 24 24">
    <path
      d={d}
      fill={fill ? color : "none"}
      stroke={fill ? "none" : color}
      strokeWidth={width}
      strokeLinecap="round"
      strokeLinejoin="round"
    />
  </svg>
);
const playD = "M8 5.2 V18.8 L19 12 Z";
const heartD = "M12 20.5 C 4 15, 2.5 10.5, 2.5 8 a5 5 0 0 1 9.5 -2.2 A5 5 0 0 1 21.5 8 C 21.5 10.5, 20 15, 12 20.5 Z";

const StatusBar: React.FC<{ color: string }> = ({ color }) => (
  <div
    style={{
      position: "absolute",
      top: 0,
      left: 0,
      right: 0,
      height: 54,
      display: "flex",
      alignItems: "center",
      justifyContent: "space-between",
      padding: "8px 34px 0",
      fontWeight: 600,
      fontSize: 16,
      color,
      zIndex: 5,
    }}
  >
    <span>9:41</span>
    <div style={{ width: 26, height: 12, borderRadius: 4, border: `1.5px solid ${color}`, padding: 1.5 }}>
      <div style={{ width: "80%", height: "100%", borderRadius: 2, backgroundColor: color }} />
    </div>
  </div>
);

const CARD = 300;
const GAP = 14;

const Home: React.FC<{ frame: number; pressed: number }> = ({ frame, pressed }) => {
  // The finger drags the carousel one card along, with a little overshoot as it settles.
  const slide = interpolate(frame, [T.swipeA, T.swipeB], [0, 1], { ...clamp, easing: Easing.bezier(0.3, 1.25, 0.4, 1) });
  // Already on screen at the first frame: that frame is the poster wherever the video can't play.
  const rise = (_i: number) => 1;
  return (
    <AbsoluteFill style={{ backgroundColor: bg }}>
      <div style={{ position: "absolute", top: 64, left: 22, right: 22, display: "flex", alignItems: "center" }}>
        <div style={{ flex: 1 }}>
          <div style={{ fontSize: 15, color: dim, fontWeight: 500 }}>Good evening</div>
          <div style={{ fontSize: 34, fontWeight: 700, color: ink, letterSpacing: -1.1, marginTop: 1 }}>Listen now</div>
        </div>
        <div
          style={{
            width: 44,
            height: 44,
            borderRadius: 22,
            background: "linear-gradient(135deg, #FFC24A, #FF5E8A)",
            color: white,
            fontSize: 16,
            fontWeight: 700,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
          }}
        >
          AB
        </div>
      </div>

      <div style={{ position: "absolute", top: 142, left: 22, display: "flex", gap: 8 }}>
        {["For you", "New", "Charts", "Moods"].map((c, i) => (
          <div
            key={c}
            style={{
              height: 36,
              padding: "0 16px",
              borderRadius: 18,
              display: "flex",
              alignItems: "center",
              fontSize: 15,
              fontWeight: 600,
              backgroundColor: i === 0 ? ink : white,
              color: i === 0 ? white : ink,
              boxShadow: i === 0 ? "none" : `inset 0 0 0 1px ${hair}`,
            }}
          >
            {c}
          </div>
        ))}
      </div>

      <div style={{ position: "absolute", top: 198, left: 0, right: 0, height: 336 }}>
        {[0, 1, 2].map((i) => {
          const a = albums[i];
          const off = i - slide; // 0 = centred
          const focus = 1 - Math.min(1, Math.abs(off));
          const enter = rise(i);
          return (
            <div
              key={a.title}
              style={{
                position: "absolute",
                left: 51 + off * (CARD + GAP),
                top: 0,
                width: CARD,
                height: 336,
                borderRadius: 36,
                overflow: "hidden",
                scale: (0.93 + 0.07 * focus) * (0.94 + 0.06 * enter) * (i === 1 ? 1 - 0.03 * pressed : 1),
                opacity: enter,
                boxShadow: `0 ${10 + 14 * focus}px ${24 + 26 * focus}px -14px rgba(40, 20, 90, ${0.25 + 0.3 * focus})`,
              }}
            >
              <Cover kind={i} size="100%" style={{ position: "absolute", inset: 0, height: "100%" }} />
              <div
                style={{
                  position: "absolute",
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 150,
                  background: "linear-gradient(transparent, rgba(12, 6, 36, 0.78))",
                }}
              />
              <div style={{ position: "absolute", left: 22, bottom: 22, right: 92, color: white }}>
                <div style={{ fontSize: 13, fontWeight: 600, opacity: 0.8 }}>Album</div>
                <div style={{ fontSize: 26, fontWeight: 700, letterSpacing: -0.7, marginTop: 2 }}>{a.title}</div>
                <div style={{ fontSize: 15, fontWeight: 500, opacity: 0.8, marginTop: 1 }}>{a.artist}</div>
              </div>
              <div
                style={{
                  position: "absolute",
                  right: 20,
                  bottom: 22,
                  width: 56,
                  height: 56,
                  borderRadius: 28,
                  backgroundColor: white,
                  display: "flex",
                  alignItems: "center",
                  justifyContent: "center",
                }}
              >
                <Icon d={playD} fill size={26} />
              </div>
            </div>
          );
        })}
      </div>

      <div style={{ position: "absolute", top: 550, left: 0, right: 0, display: "flex", justifyContent: "center", gap: 6 }}>
        {[0, 1, 2].map((i) => {
          const on = 1 - Math.min(1, Math.abs(i - slide));
          return <div key={i} style={{ width: 6 + 12 * on, height: 6, borderRadius: 3, backgroundColor: ink, opacity: 0.2 + 0.8 * on }} />;
        })}
      </div>

      <div style={{ position: "absolute", top: 580, left: 22, right: 22, display: "flex", justifyContent: "space-between", alignItems: "baseline" }}>
        <div style={{ fontSize: 20, fontWeight: 700, color: ink, letterSpacing: -0.4 }}>Jump back in</div>
        <div style={{ fontSize: 15, fontWeight: 600, color: dim }}>See all</div>
      </div>
      <div style={{ position: "absolute", top: 618, left: 22, right: 22 }}>
        {[3, 4, 2].map((k, i) => {
          const a = albums[k];
          const e = rise(i + 3);
          return (
            <div
              key={a.title}
              style={{
                height: 68,
                display: "flex",
                alignItems: "center",
                gap: 14,
                borderBottom: `1px solid ${hair}`,
                opacity: e,
                translate: `0px ${(1 - e) * 18}px`,
              }}
            >
              <Cover kind={k} size={50} radius={14} />
              <div style={{ flex: 1 }}>
                <div style={{ fontSize: 17, fontWeight: 600, color: ink, letterSpacing: -0.2 }}>{a.title}</div>
                <div style={{ fontSize: 14, color: dim, marginTop: 2 }}>{a.artist}</div>
              </div>
              <div style={{ ...num, fontSize: 15, fontWeight: 500, color: dim }}>{a.time}</div>
            </div>
          );
        })}
      </div>

      <div
        style={{
          position: "absolute",
          left: 16,
          right: 16,
          top: 778,
          height: 62,
          borderRadius: 31,
          backgroundColor: white,
          boxShadow: `0 14px 30px -12px rgba(40, 20, 90, 0.3), inset 0 0 0 1px ${hair}`,
          display: "flex",
          alignItems: "center",
          justifyContent: "space-around",
          padding: "0 18px",
        }}
      >
        <div style={{ width: 46, height: 46, borderRadius: 23, backgroundColor: ink, display: "flex", alignItems: "center", justifyContent: "center" }}>
          <Icon d="M4 11 L12 4 L20 11 V20 H4 Z" fill color={white} size={22} />
        </div>
        {[
          "M10.5 17.5 a7 7 0 1 1 0 -14 a7 7 0 0 1 0 14 M16 16 L20.5 20.5",
          "M5 4 V20 M10 4 V20 M14.5 5 L19.5 19.5",
          "M12 11 a4 4 0 1 0 0 -8 a4 4 0 0 0 0 8 M4 21 a8 8 0 0 1 16 0",
        ].map((d) => (
          <Icon key={d} d={d} color={dim} size={25} width={2.3} />
        ))}
      </div>
    </AbsoluteFill>
  );
};

// A waveform that is the same every render: heights from a fixed recipe, not chance.
const BARS = 46;
const wave = Array.from({ length: BARS }, (_, i) => 0.3 + 0.7 * Math.abs(Math.sin(i * 1.31) * Math.cos(i * 0.47 + 1) + 0.25 * Math.sin(i * 3.1)));

const Player: React.FC<{ frame: number; playing: number; pressPlay: number; pressHeart: number }> = ({
  frame,
  playing,
  pressPlay,
  pressHeart,
}) => {
  const since = Math.max(0, frame - T.tapPlay) / SAMPLE_FPS;
  const progress = playing > 0 ? since / 222 : 0;
  const coverScale = interpolate(playing, [0, 1], [0.86, 1]);
  const loved = interpolate(frame, [T.tapHeart, T.tapHeart + 5], [0, 1], clamp);
  const pop = interpolate(frame, [T.tapHeart, T.tapHeart + 9, T.tapHeart + 26], [1, 1.42, 1], { ...clamp, easing: out });
  const burst = interpolate(frame, [T.tapHeart + 2, T.tapHeart + 30], [0, 1], { ...clamp, easing: out });
  const toast =
    interpolate(frame, [T.tapHeart + 12, T.tapHeart + 36], [0, 1], { ...clamp, easing: out }) -
    interpolate(frame, [T.tapHeart + 118, T.tapHeart + 140], [0, 1], { ...clamp, easing: Easing.in(Easing.cubic) });
  const secs = Math.floor(since);
  return (
    <AbsoluteFill style={{ background: "linear-gradient(180deg, #2A1670 0%, #3B1B83 34%, #1B0F45 72%, #120A30 100%)", color: white }}>
      {/* The cover's own light, brighter once it plays. */}
      <div
        style={{
          position: "absolute",
          left: 20,
          top: 110,
          width: 362,
          height: 330,
          borderRadius: 181,
          background: "radial-gradient(closest-side, rgba(255, 94, 138, 0.55), rgba(255, 94, 138, 0))",
          opacity: 0.35 + 0.65 * playing,
          scale: 0.9 + 0.2 * playing,
        }}
      />
      <div style={{ position: "absolute", top: 60, left: 183, width: 36, height: 5, borderRadius: 3, backgroundColor: white, opacity: 0.35 }} />
      <div style={{ position: "absolute", top: 80, left: 20, right: 20, display: "flex", alignItems: "center", justifyContent: "space-between" }}>
        <div style={{ width: 40, height: 40, borderRadius: 20, backgroundColor: "rgba(255,255,255,0.12)", display: "flex", alignItems: "center", justifyContent: "center" }}>
          <Icon d="M6 9.5 L12 15.5 L18 9.5" color={white} size={22} width={2.4} />
        </div>
        <div style={{ textAlign: "center" }}>
          <div style={{ fontSize: 12, fontWeight: 600, opacity: 0.6 }}>Playing from</div>
          <div style={{ fontSize: 14, fontWeight: 600 }}>For you</div>
        </div>
        <div style={{ width: 40, height: 40, borderRadius: 20, backgroundColor: "rgba(255,255,255,0.12)", display: "flex", alignItems: "center", justifyContent: "center", gap: 3.5 }}>
          {[0, 1, 2].map((i) => (
            <div key={i} style={{ width: 4, height: 4, borderRadius: 2, backgroundColor: white }} />
          ))}
        </div>
      </div>

      <div
        style={{
          position: "absolute",
          left: 71,
          top: 140,
          width: 260,
          height: 260,
          borderRadius: 30,
          overflow: "hidden",
          scale: coverScale,
          boxShadow: `0 ${18 + 22 * playing}px ${40 + 30 * playing}px -18px rgba(0, 0, 0, 0.75)`,
        }}
      >
        <Cover kind={1} size={260} />
      </div>

      <div style={{ position: "absolute", top: 424, left: 26, right: 26, display: "flex", alignItems: "center" }}>
        <div style={{ flex: 1 }}>
          <div style={{ fontSize: 28, fontWeight: 700, letterSpacing: -0.8 }}>Night Drive</div>
          <div style={{ fontSize: 17, fontWeight: 500, opacity: 0.62, marginTop: 2 }}>Halcyon Fields</div>
        </div>
        {/* The third tap lands here. */}
        <div style={{ position: "relative", width: 48, height: 48, display: "flex", alignItems: "center", justifyContent: "center", scale: 1 - 0.1 * pressHeart }}>
          <div
            style={{
              position: "absolute",
              inset: -6,
              borderRadius: 30,
              border: `2px solid ${rose}`,
              opacity: burst > 0 ? 1 - burst : 0,
              scale: 0.5 + 0.9 * burst,
            }}
          />
          <div style={{ scale: pop, display: "flex" }}>
            {loved > 0.5 ? <Icon d={heartD} fill color={rose} size={30} /> : <Icon d={heartD} color={white} size={30} width={2} />}
          </div>
        </div>
      </div>

      <div style={{ position: "absolute", top: 502, left: 26, right: 26, height: 50, display: "flex", alignItems: "center", gap: 3.2 }}>
        {wave.map((h, i) => {
          const live = 0.62 + 0.38 * Math.sin(frame * 0.2 + i * 1.7) * Math.sin(frame * 0.11 + i * 0.63);
          const k = h * (1 - playing + playing * live);
          const played = i / BARS < progress + 0.001 && playing > 0;
          return (
            <div
              key={i}
              style={{
                flex: 1,
                height: `${Math.max(8, k * 100)}%`,
                borderRadius: 3,
                backgroundColor: white,
                opacity: played ? 1 : 0.3 + 0.25 * playing * live,
              }}
            />
          );
        })}
      </div>
      <div style={{ ...num, position: "absolute", top: 560, left: 26, right: 26, display: "flex", justifyContent: "space-between", fontSize: 13, fontWeight: 600, opacity: 0.6 }}>
        <span>0:{String(secs).padStart(2, "0")}</span>
        <span>
          -3:{String(42 - secs).padStart(2, "0")}
        </span>
      </div>

      <div style={{ position: "absolute", top: 592, left: 26, right: 26, height: 76, display: "flex", alignItems: "center", justifyContent: "space-between" }}>
        <Icon d="M4 7 H7 C 12 7, 12 17, 17 17 H20 M17.5 14.5 L20 17 L17.5 19.5 M4 17 H7 C 9 17, 10 15.6, 11 14 M13.6 9.6 C 14.6 8, 15.6 7, 17 7 H20 M17.5 4.5 L20 7 L17.5 9.5" color={white} size={24} width={2} />
        <Icon d="M19 5.5 V18.5 L9 12 Z M5.5 6 V18" fill color={white} size={34} />
        {/* The second tap lands here, mid-screen: play. */}
        <div
          style={{
            width: 76,
            height: 76,
            borderRadius: 38,
            backgroundColor: white,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            scale: 1 - 0.08 * pressPlay,
            boxShadow: `0 0 ${40 * playing}px rgba(255, 255, 255, ${0.35 * playing})`,
          }}
        >
          {playing > 0.5 ? (
            <div style={{ display: "flex", gap: 8 }}>
              <div style={{ width: 8, height: 28, borderRadius: 3, backgroundColor: ink }} />
              <div style={{ width: 8, height: 28, borderRadius: 3, backgroundColor: ink }} />
            </div>
          ) : (
            <Icon d={playD} fill size={36} />
          )}
        </div>
        <Icon d="M5 5.5 V18.5 L15 12 Z M18.5 6 V18" fill color={white} size={34} />
        <Icon d="M5 9 H16 a3 3 0 0 1 3 3 V13 M16.5 6.5 L19 9 M19 15 H8 a3 3 0 0 1 -3 -3 V11 M7.5 17.5 L5 15" color={white} size={24} width={2} />
      </div>

      <div
        style={{
          position: "absolute",
          top: 694,
          left: 16,
          right: 16,
          height: 76,
          borderRadius: 26,
          backgroundColor: "rgba(255,255,255,0.1)",
          display: "flex",
          alignItems: "center",
          padding: "0 16px 0 12px",
          gap: 14,
        }}
      >
        <Cover kind={2} size={52} radius={16} />
        <div style={{ flex: 1 }}>
          <div style={{ fontSize: 12, fontWeight: 600, opacity: 0.6 }}>Up next</div>
          <div style={{ fontSize: 17, fontWeight: 600, marginTop: 1 }}>Tidewater</div>
        </div>
        <Icon d="M4 7 H20 M4 12 H14 M4 17 H11 M17 14 V20 L21 17 Z" color={white} size={24} width={2} />
      </div>

      <div style={{ position: "absolute", top: 796, left: 60, right: 60, display: "flex", justifyContent: "space-between", opacity: 0.6 }}>
        <Icon d="M4 6 H20 V15 H15 M9 15 H4 Z M12 13 L16.5 20 H7.5 Z" color={white} size={24} width={2} />
        <Icon d="M5 6 H19 M5 11 H19 M5 16 H13" color={white} size={24} width={2} />
        <Icon d="M12 4 V14 M8 8 L12 4 L16 8 M5 13 V19 H19 V13" color={white} size={24} width={2} />
      </div>

      <div
        style={{
          position: "absolute",
          top: 58,
          left: 0,
          right: 0,
          display: "flex",
          justifyContent: "center",
          opacity: toast,
          translate: `0px ${(1 - toast) * -30}px`,
        }}
      >
        <div
          style={{
            height: 44,
            padding: "0 18px 0 14px",
            borderRadius: 22,
            backgroundColor: white,
            color: ink,
            fontSize: 15,
            fontWeight: 600,
            display: "flex",
            alignItems: "center",
            gap: 8,
            boxShadow: "0 14px 30px -10px rgba(0,0,0,0.5)",
          }}
        >
          <Icon d={heartD} fill color={rose} size={18} />
          Added to Favourites
        </div>
      </div>
    </AbsoluteFill>
  );
};

const press = (frame: number, at: number) => interpolate(frame, [at - 3, at + 3, at + 14], [0, 1, 0], clamp);

export const SampleApp: React.FC = () => {
  const frame = useCurrentFrame();
  const sheet = interpolate(frame, [T.tapAlbum + 8, T.tapAlbum + 46], [0, 1], { ...clamp, easing: soft });
  // Play settles with a small overshoot, the way a sprung cover would.
  const playing = interpolate(frame, [T.tapPlay + 3, T.tapPlay + 16, T.tapPlay + 30], [0, 1.06, 1], { ...clamp, easing: out });
  const chrome = sheet > 0.5 ? white : ink;
  return (
    <AbsoluteFill style={{ backgroundColor: "#000" }}>
      <div
        style={{
          width: 402,
          height: 874,
          scale: S,
          transformOrigin: "0 0",
          position: "relative",
          overflow: "hidden",
          fontFamily: sans,
          backgroundColor: "#000",
        }}
      >
        <AbsoluteFill
          style={{
            scale: 1 - 0.07 * sheet,
            borderRadius: 40 * sheet,
            overflow: "hidden",
            opacity: 1 - 0.45 * sheet,
          }}
        >
          <Home frame={frame} pressed={press(frame, T.tapAlbum)} />
        </AbsoluteFill>
        {sheet > 0 ? (
          <AbsoluteFill
            style={{
              translate: `0px ${(1 - sheet) * 874}px`,
              borderRadius: sheet < 1 ? 40 : 0,
              overflow: "hidden",
            }}
          >
            <Player frame={frame} playing={playing} pressPlay={press(frame, T.tapPlay)} pressHeart={press(frame, T.tapHeart)} />
          </AbsoluteFill>
        ) : null}
        <StatusBar color={chrome} />
        <div
          style={{
            position: "absolute",
            bottom: 8,
            left: 134,
            width: 134,
            height: 5,
            borderRadius: 3,
            backgroundColor: chrome,
          }}
        />
      </div>
    </AbsoluteFill>
  );
};
