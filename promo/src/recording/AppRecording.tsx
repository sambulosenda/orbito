import React from "react";
import { AbsoluteFill, Easing, interpolate, useCurrentFrame } from "remotion";
import { uiSans as sans } from "../theme";

// A made-up running app, drawn at 402 x 874 points and scaled 3x: the "screen recording" the
// promo feeds to Orbito. Tap times and places are mirrored in footage/taps.json.
export const REC_FPS = 60;
export const REC_FRAMES = 600;
const S = 3;
const T = { tapRun: 180, tapUnits: 312, tapBack: 444 };

const bg = "#0D0D0F";
const surface = "#1B1B1F";
const text = "#F6F4EE";
const dim = "#8E8C86";
const lime = "#FF9A3C"; // the accent (it began as lime)
const coral = "#5ED3C6";
const violet = "#A596FF";

const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
const out = Easing.bezier(0.2, 0.9, 0.2, 1);
const num: React.CSSProperties = { fontVariantNumeric: "tabular-nums", letterSpacing: -0.5 };

const week = [0.35, 0.6, 0.2, 0.75, 0.5, 0.95, 0.62];
const runs = [
  { name: "Morning run", sub: "Today · 5.2 km", time: "27:41", tint: lime },
  { name: "Evening ride", sub: "Yesterday · 18.4 km", time: "42:10", tint: coral },
  { name: "Trail run", sub: "Sunday · 8.1 km", time: "51:03", tint: violet },
];
const route =
  "M 44 236 C 70 200, 58 160, 96 150 S 150 190, 176 150 S 168 82, 214 76 S 262 128, 296 104 S 300 52, 330 44";

const glyphs = [
  "M4 20 C 8 10, 12 22, 16 12 S 22 8, 24 6",
  "M3 18 a4.5 4.5 0 1 0 9 0 a4.5 4.5 0 1 0 -9 0 M16 18 a4.5 4.5 0 1 0 9 0 a4.5 4.5 0 1 0 -9 0 M8 18 L12 9 L19 9 L20.5 18",
  "M3 22 L10 9 L14 16 L18 10 L25 22",
];

const Glyph: React.FC<{ tint: string; kind?: number }> = ({ tint, kind = 0 }) => (
  <div
    style={{
      width: 52,
      height: 52,
      borderRadius: 18,
      backgroundColor: tint,
      display: "flex",
      alignItems: "center",
      justifyContent: "center",
      flexShrink: 0,
    }}
  >
    <svg width={28} height={28} viewBox="0 0 28 28">
      <path d={glyphs[kind]} fill="none" stroke={bg} strokeWidth={2.6} strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  </div>
);

const StatusBar: React.FC = () => (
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
      color: text,
      zIndex: 5,
    }}
  >
    <span>9:41</span>
    <div style={{ width: 26, height: 12, borderRadius: 4, border: `1.5px solid ${text}`, padding: 1.5 }}>
      <div style={{ width: "80%", height: "100%", borderRadius: 2, backgroundColor: text }} />
    </div>
  </div>
);

const Home: React.FC<{ frame: number; pressed: number }> = ({ frame, pressed }) => {
  const km = interpolate(frame, [8, 80], [0, 24.6], { ...clamp, easing: out });
  return (
    <AbsoluteFill style={{ backgroundColor: bg }}>
      <div style={{ position: "absolute", top: 66, left: 22, right: 22, display: "flex", alignItems: "center" }}>
        <div style={{ flex: 1 }}>
          <div style={{ fontSize: 15, color: dim, fontWeight: 500 }}>Thursday</div>
          <div style={{ fontSize: 34, fontWeight: 700, color: text, letterSpacing: -1 }}>Today</div>
        </div>
        <div
          style={{
            width: 44,
            height: 44,
            borderRadius: 16,
            background: `linear-gradient(135deg, ${violet}, ${coral})`,
          }}
        />
      </div>

      <div
        style={{
          position: "absolute",
          top: 140,
          left: 16,
          right: 16,
          height: 216,
          borderRadius: 34,
          backgroundColor: lime,
          color: bg,
          padding: "22px 24px",
        }}
      >
        <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
          <div style={{ fontSize: 16, fontWeight: 600 }}>This week</div>
          <div
            style={{
              fontSize: 13,
              fontWeight: 700,
              padding: "5px 9px",
              borderRadius: 8,
              backgroundColor: bg,
              color: lime,
            }}
          >
            +12%
          </div>
        </div>
        <div style={{ ...num, fontSize: 84, fontWeight: 700, letterSpacing: -4, lineHeight: 1, marginTop: 14 }}>
          {km.toFixed(1)}
          <span style={{ fontSize: 24, fontWeight: 600, letterSpacing: 0, marginLeft: 6 }}>km</span>
        </div>
        <div style={{ position: "absolute", left: 24, right: 24, bottom: 20, height: 46, display: "flex", alignItems: "flex-end", gap: 8 }}>
          {week.map((v, i) => {
            const grow = interpolate(frame, [14 + i * 5, 60 + i * 5], [0, 1], { ...clamp, easing: out });
            return (
              <div
                key={i}
                style={{
                  flex: 1,
                  height: `${Math.max(8, v * 100 * grow)}%`,
                  borderRadius: 6,
                  backgroundColor: bg,
                  opacity: i === 5 ? 1 : 0.22,
                }}
              />
            );
          })}
        </div>
      </div>

      <div style={{ position: "absolute", top: 380, left: 22, right: 22, display: "flex", justifyContent: "space-between" }}>
        <div style={{ fontSize: 20, fontWeight: 700, color: text, letterSpacing: -0.3 }}>Recent</div>
        <div style={{ fontSize: 15, fontWeight: 600, color: dim }}>See all</div>
      </div>
      <div style={{ position: "absolute", top: 420, left: 16, right: 16, display: "flex", flexDirection: "column", gap: 12 }}>
        {runs.map((r, i) => (
          <div
            key={r.name}
            style={{
              height: 84,
              borderRadius: 26,
              backgroundColor: surface,
              display: "flex",
              alignItems: "center",
              padding: "0 18px 0 16px",
              gap: 14,
              scale: i === 0 ? 1 - 0.035 * pressed : 1,
            }}
          >
            <Glyph tint={r.tint} kind={i} />
            <div style={{ flex: 1 }}>
              <div style={{ fontSize: 18, fontWeight: 600, color: text }}>{r.name}</div>
              <div style={{ fontSize: 14, color: dim, marginTop: 3 }}>{r.sub}</div>
            </div>
            <div style={{ ...num, fontSize: 20, fontWeight: 700, color: text }}>{r.time}</div>
          </div>
        ))}
      </div>

      <div
        style={{
          position: "absolute",
          left: 92,
          right: 92,
          top: 776,
          height: 62,
          borderRadius: 31,
          backgroundColor: surface,
          display: "flex",
          alignItems: "center",
          justifyContent: "space-around",
          padding: "0 14px",
        }}
      >
        <div
          style={{
            width: 44,
            height: 44,
            borderRadius: 22,
            backgroundColor: lime,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
          }}
        >
          <svg width={22} height={22} viewBox="0 0 22 22">
            <path d="M3 10 L11 3 L19 10 V19 H3 Z" fill={bg} />
          </svg>
        </div>
        {[
          "M4 19 V11 M11 19 V4 M18 19 V8",
          "M11 20 C 5 13, 4 10, 4 8 a7 7 0 0 1 14 0 C 18 10, 17 13, 11 20 Z",
          "M11 10 a4 4 0 1 0 0 -8 a4 4 0 0 0 0 8 M3 20 a8 8 0 0 1 16 0",
        ].map((d) => (
          <svg key={d} width={24} height={24} viewBox="0 0 22 22">
            <path d={d} fill="none" stroke={dim} strokeWidth={2.4} strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        ))}
      </div>
    </AbsoluteFill>
  );
};

const Detail: React.FC<{ local: number; units: number; pressed: number }> = ({ local, units, pressed }) => {
  const draw = interpolate(local, [36, 120], [0, 1], { ...clamp, easing: Easing.inOut(Easing.cubic) });
  const miles = units > 0.5;
  // Figures that change with the unit dip out and back as they swap.
  const swap = 1 - Math.sin(units * Math.PI) * 0.75;
  return (
    <AbsoluteFill style={{ backgroundColor: bg }}>
      <div
        style={{
          position: "absolute",
          top: 60,
          left: 20,
          width: 44,
          height: 44,
          borderRadius: 16,
          backgroundColor: surface,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
        }}
      >
        <svg width={12} height={20} viewBox="0 0 12 20">
          <path d="M10 2 L2 10 L10 18" fill="none" stroke={text} strokeWidth={2.6} strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      </div>
      <div style={{ position: "absolute", top: 71, left: 0, right: 0, textAlign: "center", fontSize: 17, fontWeight: 600, color: text }}>
        Morning run
      </div>

      <div
        style={{
          position: "absolute",
          top: 122,
          left: 16,
          right: 16,
          height: 240,
          borderRadius: 34,
          backgroundColor: surface,
          overflow: "hidden",
          backgroundImage:
            "linear-gradient(rgba(255,255,255,0.045) 1px, transparent 1px), linear-gradient(90deg, rgba(255,255,255,0.045) 1px, transparent 1px)",
          backgroundSize: "37px 37px",
        }}
      >
        <svg width={370} height={240} viewBox="0 0 370 280">
          <path d={route} fill="none" stroke={lime} strokeOpacity={0.18} strokeWidth={16} strokeLinecap="round" pathLength={1} strokeDasharray={1} strokeDashoffset={1 - draw} />
          <path d={route} fill="none" stroke={lime} strokeWidth={5.5} strokeLinecap="round" pathLength={1} strokeDasharray={1} strokeDashoffset={1 - draw} />
          <circle cx={44} cy={236} r={8} fill={bg} stroke={lime} strokeWidth={4} />
          <circle cx={330} cy={44} r={9} fill={lime} opacity={draw > 0.98 ? 1 : 0} />
        </svg>
      </div>

      <div style={{ position: "absolute", top: 378, left: 24, right: 24, color: text, textAlign: "center" }}>
        <div style={{ fontSize: 15, color: dim, fontWeight: 500 }}>Distance</div>
        <div style={{ ...num, fontSize: 76, fontWeight: 700, letterSpacing: -3.5, lineHeight: 1.05 }}>
          {interpolate(units, [0, 1], [5.2, 3.2]).toFixed(1)}
          <span style={{ fontSize: 24, fontWeight: 600, letterSpacing: 0, marginLeft: 6, color: dim }}>
            {miles ? "mi" : "km"}
          </span>
        </div>
        {/* The second tap lands here, in the middle of the screen: kilometres to miles. */}
        <div
          style={{
            position: "relative",
            width: 104,
            height: 38,
            margin: "8px auto 0",
            borderRadius: 19,
            backgroundColor: surface,
            scale: 1 - 0.05 * pressed,
          }}
        >
          <div
            style={{
              position: "absolute",
              top: 4,
              left: 4 + units * 48,
              width: 48,
              height: 30,
              borderRadius: 15,
              backgroundColor: lime,
            }}
          />
          {["km", "mi"].map((u, i) => (
            <div
              key={u}
              style={{
                position: "absolute",
                top: 4,
                left: 4 + i * 48,
                width: 48,
                height: 30,
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
                fontSize: 14,
                fontWeight: 700,
                color: (i === 1) === miles ? bg : dim,
              }}
            >
              {u}
            </div>
          ))}
        </div>
      </div>

      <div style={{ position: "absolute", top: 546, left: 16, right: 16, display: "flex", gap: 10 }}>
        {[
          ["Time", "27:41", 1],
          ["Pace", miles ? "8’33”" : "5’19”", swap],
          ["Climb", miles ? "157 ft" : "48 m", swap],
        ].map(([k, v, o]) => (
          <div key={k} style={{ flex: 1, backgroundColor: surface, borderRadius: 22, padding: "14px 16px" }}>
            <div style={{ fontSize: 13, color: dim, fontWeight: 500 }}>{k}</div>
            <div style={{ ...num, fontSize: 21, color: text, fontWeight: 700, marginTop: 5, opacity: o as number }}>{v}</div>
          </div>
        ))}
      </div>

      <div style={{ position: "absolute", top: 650, left: 24, right: 24 }}>
        <div style={{ fontSize: 15, color: dim, fontWeight: 500, marginBottom: 12 }}>Splits</div>
        {[0.82, 0.74, 0.9, 0.68, 0.78].map((v, i) => {
          const grow = interpolate(local, [50 + i * 7, 100 + i * 7], [0, 1], { ...clamp, easing: out });
          return (
            <div key={i} style={{ height: 8, borderRadius: 4, backgroundColor: surface, marginBottom: 8 }}>
              <div
                style={{
                  width: `${v * 100 * grow}%`,
                  height: "100%",
                  borderRadius: 4,
                  backgroundColor: i === 2 ? lime : "#4A4A50",
                }}
              />
            </div>
          );
        })}
      </div>

      <div
        style={{
          position: "absolute",
          top: 776,
          left: 16,
          right: 16,
          height: 60,
          borderRadius: 30,
          backgroundColor: lime,
          color: bg,
          fontSize: 18,
          fontWeight: 700,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
        }}
      >
        Share run
      </div>
    </AbsoluteFill>
  );
};

const press = (frame: number, at: number) => interpolate(frame, [at - 3, at + 3, at + 14], [0, 1, 0], clamp);

export const AppRecording: React.FC = () => {
  const frame = useCurrentFrame();
  const push =
    interpolate(frame, [T.tapRun + 8, T.tapRun + 40], [0, 1], { ...clamp, easing: out }) -
    interpolate(frame, [T.tapBack + 6, T.tapBack + 38], [0, 1], { ...clamp, easing: out });
  return (
    <AbsoluteFill style={{ backgroundColor: bg }}>
      <div
        style={{
          width: 402,
          height: 874,
          scale: S,
          transformOrigin: "0 0",
          position: "relative",
          overflow: "hidden",
          fontFamily: sans,
        }}
      >
        <AbsoluteFill style={{ translate: `${-push * 120}px 0px`, opacity: 1 - push * 0.4 }}>
          <Home frame={frame} pressed={press(frame, T.tapRun)} />
        </AbsoluteFill>
        <AbsoluteFill style={{ translate: `${(1 - push) * 402}px 0px` }}>
          <Detail
            local={frame - T.tapRun}
            units={interpolate(frame, [T.tapUnits + 4, T.tapUnits + 30], [0, 1], { ...clamp, easing: out })}
            pressed={press(frame, T.tapUnits)}
          />
        </AbsoluteFill>
        <StatusBar />
        <div
          style={{
            position: "absolute",
            bottom: 8,
            left: 134,
            width: 134,
            height: 5,
            borderRadius: 3,
            backgroundColor: text,
          }}
        />
      </div>
    </AbsoluteFill>
  );
};
