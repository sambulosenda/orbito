import React from "react";
import {
  AbsoluteFill,
  Easing,
  Img,
  interpolate,
  spring,
  staticFile,
  useCurrentFrame,
  useVideoConfig,
} from "remotion";
import { Audio, Video } from "@remotion/media";
import { TransitionSeries, linearTiming } from "@remotion/transitions";
import { fade } from "@remotion/transitions/fade";
import { bodyFont, colors, displayFont, monoFont } from "./PHTheme";

const FADE_F = 20;
const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
const easeOut = Easing.bezier(0.16, 1, 0.3, 1);

const useReveal = (delay: number, dur = 28) => {
  const frame = useCurrentFrame();
  return interpolate(frame, [delay, delay + dur], [0, 1], { ...clamp, easing: easeOut });
};

/** 1. Opening Hook (295 frames) */
const SceneHook: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const l1 = useReveal(14, 30);
  const l2 = useReveal(48, 30);
  const sub = useReveal(110, 30);
  const dot = spring({ frame: frame - 82, fps, config: { damping: 11, stiffness: 150 } });

  return (
    <AbsoluteFill
      style={{
        backgroundColor: colors.ink,
        backgroundImage:
          "radial-gradient(1100px 680px at 50% 45%, rgba(59, 63, 216, 0.32), transparent 70%)",
        alignItems: "center",
        justifyContent: "center",
        fontFamily: bodyFont,
        color: colors.white,
        padding: 120,
      }}
    >
      <div style={{ textAlign: "center", maxWidth: 1620 }}>
        <div
          style={{
            fontFamily: displayFont,
            fontSize: 84,
            fontWeight: 700,
            letterSpacing: "-0.035em",
            lineHeight: 1.08,
            opacity: l1,
            transform: `translateY(${(1 - l1) * 28}px)`,
          }}
        >
          You shipped the feature.
        </div>
        <div
          style={{
            fontFamily: displayFont,
            fontSize: 84,
            fontWeight: 700,
            letterSpacing: "-0.035em",
            lineHeight: 1.08,
            marginTop: 10,
            color: colors.amber,
            opacity: l2,
            transform: `translateY(${(1 - l2) * 28}px)`,
            display: "inline-flex",
            alignItems: "baseline",
            whiteSpace: "nowrap",
            gap: 6,
          }}
        >
          <span>Turn the recording into a 3D demo</span>
          <span
            style={{
              display: "inline-block",
              width: 18,
              height: 18,
              borderRadius: 99,
              backgroundColor: colors.white,
              transform: `scale(${Math.max(0, dot)})`,
            }}
          />
        </div>
        <div
          style={{
            marginTop: 44,
            fontSize: 32,
            color: "rgba(255, 255, 255, 0.72)",
            opacity: sub,
            transform: `translateY(${(1 - sub) * 18}px)`,
          }}
        >
          Native Mac app · Rust + Metal · 100% offline
        </div>
      </div>
    </AbsoluteFill>
  );
};

/** 2. Before -> After live video (365 frames) */
const SceneBeforeAfter: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const head = useReveal(8, 26);
  const leftIn = spring({ frame: frame - 18, fps, config: { damping: 16, stiffness: 120 } });
  const arrowIn = spring({ frame: frame - 42, fps, config: { damping: 14, stiffness: 140 } });
  const rightIn = spring({ frame: frame - 54, fps, config: { damping: 15, stiffness: 110 } });

  return (
    <AbsoluteFill
      style={{
        backgroundColor: colors.white,
        backgroundImage:
          "radial-gradient(1100px 700px at 78% 55%, rgba(59, 63, 216, 0.12), transparent 68%)",
        padding: "70px 100px",
        fontFamily: bodyFont,
        color: colors.ink,
        display: "flex",
        flexDirection: "column",
        justifyContent: "space-between",
      }}
    >
      <div
        style={{
          display: "flex",
          justifyContent: "space-between",
          alignItems: "flex-end",
          opacity: head,
          transform: `translateY(${(1 - head) * 18}px)`,
        }}
      >
        <div>
          <div style={{ fontFamily: displayFont, fontSize: 64, fontWeight: 700, letterSpacing: "-0.032em", lineHeight: 1.05 }}>
            The first export is already good.
          </div>
          <div style={{ fontSize: 26, color: colors.slate, marginTop: 10 }}>
            Pauses trimmed, taps zoomed, private details blurred — with one Undo.
          </div>
        </div>
        <div
          style={{
            padding: "10px 20px",
            borderRadius: 999,
            backgroundColor: colors.surface,
            border: `1px solid ${colors.rule}`,
            fontSize: 20,
            fontWeight: 600,
            color: colors.blue,
          }}
        >
          26 s raw → 9 s demo
        </div>
      </div>

      <div
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          gap: 56,
          flex: 1,
          marginTop: 26,
        }}
      >
        {/* Raw video */}
        <div
          style={{
            display: "flex",
            flexDirection: "column",
            alignItems: "center",
            gap: 16,
            opacity: leftIn,
            transform: `translateY(${(1 - leftIn) * 32}px)`,
          }}
        >
          <div
            style={{
              width: 310,
              height: 650,
              borderRadius: 34,
              overflow: "hidden",
              border: `2px solid ${colors.rule}`,
              boxShadow: "0 24px 50px rgba(12, 13, 36, 0.12)",
              backgroundColor: "#000",
            }}
          >
            <Video
              src={staticFile("ph/before-raw.mp4")}
              muted
              loop
              objectFit="cover"
              style={{ width: "100%", height: "100%" }}
            />
          </div>
          <div style={{ fontSize: 22, fontWeight: 600, color: colors.slate }}>Raw screen recording</div>
        </div>

        {/* Arrow */}
        <div
          style={{
            width: 84,
            height: 84,
            borderRadius: 99,
            backgroundColor: colors.ink,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            transform: `scale(${Math.max(0, arrowIn)})`,
            boxShadow: "0 14px 30px rgba(12, 13, 36, 0.25)",
          }}
        >
          <svg width="36" height="36" viewBox="0 0 24 24">
            <path
              d="M5 12h14M13 6l6 6-6 6"
              fill="none"
              stroke={colors.amber}
              strokeWidth="2.4"
              strokeLinecap="round"
              strokeLinejoin="round"
            />
          </svg>
        </div>

        {/* Staged 3D video */}
        <div
          style={{
            display: "flex",
            flexDirection: "column",
            alignItems: "center",
            gap: 16,
            opacity: rightIn,
            transform: `translateY(${(1 - rightIn) * 36}px) scale(${0.95 + 0.05 * rightIn})`,
          }}
        >
          <div
            style={{
              width: 400,
              height: 700,
              borderRadius: 36,
              overflow: "hidden",
              border: "2px solid rgba(59, 63, 216, 0.3)",
              boxShadow: "0 36px 80px rgba(12, 13, 36, 0.25)",
              backgroundColor: colors.ink,
            }}
          >
            <Video
              src={staticFile("ph/fmt-9x16.mp4")}
              muted
              loop
              objectFit="cover"
              style={{ width: "100%", height: "100%" }}
            />
          </div>
          <div style={{ fontSize: 22, fontWeight: 700, color: colors.ink }}>Staged by Bezelcut</div>
        </div>
      </div>
    </AbsoluteFill>
  );
};

/** 3. Full-bleed Hero 3D Tap Zooms (410 frames) */
const SceneHeroMotion: React.FC = () => {
  const frame = useCurrentFrame();
  const badge = useReveal(20, 26);
  const scale = interpolate(frame, [0, 410], [1.0, 1.05], clamp);

  return (
    <AbsoluteFill style={{ backgroundColor: colors.ink, overflow: "hidden" }}>
      <Video
        src={staticFile("ph/hero-film.mp4")}
        muted
        loop
        objectFit="cover"
        style={{
          width: "100%",
          height: "100%",
          transform: `scale(${scale})`,
        }}
      />
      <div
        style={{
          position: "absolute",
          left: 72,
          bottom: 64,
          padding: "22px 32px",
          borderRadius: 20,
          backgroundColor: "rgba(12, 13, 36, 0.78)",
          border: "1px solid rgba(255, 255, 255, 0.16)",
          backdropFilter: "blur(16px)",
          color: colors.white,
          fontFamily: bodyFont,
          opacity: badge,
          transform: `translateY(${(1 - badge) * 20}px)`,
        }}
      >
        <div style={{ fontFamily: displayFont, fontSize: 38, fontWeight: 700, letterSpacing: "-0.025em" }}>
          Camera moves in on every tap.
        </div>
        <div style={{ fontSize: 22, color: "rgba(255,255,255,0.76)", marginTop: 6 }}>
          Record Xcode Simulator, cabled iPhone/iPad, or any Mac window — 39 spring motions.
        </div>
      </div>
    </AbsoluteFill>
  );
};

/** 4. New in 1.5: Architectural 3D Studio Desks (470 frames) */
const SceneDesks: React.FC = () => {
  const frame = useCurrentFrame();
  const desks = [
    { src: "ph/desk-walnut.png", name: "Warm Desk", detail: "Oiled walnut · Acoustic slats · Golden hour" },
    { src: "ph/desk-loft.png", name: "Golden Loft", detail: "Smoked oak · Venetian blind sunset light" },
    { src: "ph/desk-obsidian.png", name: "Obsidian Desk", detail: "Nero Marquina slate · Studio Display" },
    { src: "ph/desk-daylight.png", name: "Daylight Desk", detail: "Scandinavian oak · Bright plaster wall" },
  ];

  const seg = 117; // ~1.95 s each across 470 frames
  const idx = Math.min(desks.length - 1, Math.floor(frame / seg));
  const local = frame - idx * seg;
  const zoom = interpolate(local, [0, seg], [1.02, 1.09], clamp);
  const panX = interpolate(local, [0, seg], [-12, 12], clamp);
  const pill = interpolate(local, [6, 24], [0, 1], { ...clamp, easing: easeOut });
  const topIn = useReveal(8, 24);

  return (
    <AbsoluteFill style={{ backgroundColor: colors.ink, overflow: "hidden", fontFamily: bodyFont }}>
      <Img
        src={staticFile(desks[idx].src)}
        style={{
          width: "100%",
          height: "100%",
          objectFit: "cover",
          transform: `scale(${zoom}) translateX(${panX}px)`,
        }}
      />
      {/* Top gradient scrim */}
      <div
        style={{
          position: "absolute",
          inset: 0,
          background:
            "linear-gradient(180deg, rgba(12,13,36,0.72) 0%, rgba(12,13,36,0) 32%, rgba(12,13,36,0) 68%, rgba(12,13,36,0.78) 100%)",
        }}
      />
      {/* Top title */}
      <div
        style={{
          position: "absolute",
          top: 56,
          left: 72,
          right: 72,
          display: "flex",
          justifyContent: "space-between",
          alignItems: "center",
          opacity: topIn,
        }}
      >
        <div
          style={{
            fontFamily: displayFont,
            fontSize: 52,
            fontWeight: 700,
            letterSpacing: "-0.03em",
            color: colors.white,
          }}
        >
          New in 1.5 — Architectural 3D Studio Desks
        </div>
        <div
          style={{
            padding: "10px 20px",
            borderRadius: 999,
            backgroundColor: "rgba(255, 176, 46, 0.2)",
            border: "1px solid rgba(255, 176, 46, 0.55)",
            color: colors.amber,
            fontSize: 20,
            fontWeight: 600,
          }}
        >
          16 editable templates
        </div>
      </div>

      {/* Bottom current desk pill */}
      <div
        style={{
          position: "absolute",
          bottom: 58,
          left: 72,
          right: 72,
          display: "flex",
          justifyContent: "space-between",
          alignItems: "flex-end",
        }}
      >
        <div
          style={{
            padding: "18px 26px",
            borderRadius: 18,
            backgroundColor: "rgba(12, 13, 36, 0.82)",
            border: "1px solid rgba(255, 255, 255, 0.16)",
            color: colors.white,
            opacity: pill,
            transform: `translateY(${(1 - pill) * 14}px)`,
          }}
        >
          <div style={{ fontFamily: displayFont, fontSize: 34, fontWeight: 700, color: colors.amber }}>
            {desks[idx].name}
          </div>
          <div style={{ fontSize: 20, color: "rgba(255,255,255,0.8)", marginTop: 4 }}>
            {desks[idx].detail}
          </div>
        </div>

        {/* Desk step dots */}
        <div style={{ display: "flex", gap: 10 }}>
          {desks.map((d, i) => (
            <div
              key={d.name}
              style={{
                width: i === idx ? 36 : 12,
                height: 12,
                borderRadius: 99,
                backgroundColor: i === idx ? colors.amber : "rgba(255,255,255,0.35)",
              }}
            />
          ))}
        </div>
      </div>
    </AbsoluteFill>
  );
};

/** 5. Every Device Live Bento (380 frames) */
const SceneDevices: React.FC = () => {
  const head = useReveal(8, 26);
  const c1 = useReveal(18, 26);
  const c2 = useReveal(32, 26);
  const c3 = useReveal(46, 26);

  return (
    <AbsoluteFill
      style={{
        backgroundColor: colors.ink,
        padding: "68px 84px",
        fontFamily: bodyFont,
        color: colors.white,
        display: "flex",
        flexDirection: "column",
        justifyContent: "space-between",
      }}
    >
      <div style={{ opacity: head, transform: `translateY(${(1 - head) * 18}px)` }}>
        <div style={{ fontFamily: displayFont, fontSize: 60, fontWeight: 700, letterSpacing: "-0.032em" }}>
          Procedural 3D hardware. Zero model files.
        </div>
        <div style={{ fontSize: 25, color: "rgba(255,255,255,0.72)", marginTop: 8 }}>
          iPhone 18 Pro · Foldable Duo · Pixel 10 Pro · Galaxy S26 Ultra · Apple Watch · MacBook · Studio Display · Mac Windows
        </div>
      </div>

      <div style={{ display: "grid", gridTemplateColumns: "1.25fr 1fr 1.25fr", gap: 26, flex: 1, marginTop: 34 }}>
        {[
          { src: "ph/feat-duo.mp4", title: "Foldable iPhone Duo", sub: "Folds mid-take with outer cover screen", op: c1 },
          { src: "ph/feat-watch.mp4", title: "Apple Watch & Ultra", sub: "Lit and turned in 3D at 4K60", op: c2 },
          { src: "ph/mac-window.mp4", title: "Clean Mac Windows", sub: "Click tracking & automatic zoom", op: c3 },
        ].map((card) => (
          <div
            key={card.title}
            style={{
              borderRadius: 24,
              overflow: "hidden",
              border: "1px solid rgba(255,255,255,0.14)",
              backgroundColor: "#141530",
              display: "flex",
              flexDirection: "column",
              opacity: card.op,
              transform: `translateY(${(1 - card.op) * 28}px)`,
            }}
          >
            <div style={{ flex: 1, overflow: "hidden", backgroundColor: "#000" }}>
              <Video
                src={staticFile(card.src)}
                muted
                loop
                objectFit="cover"
                style={{ width: "100%", height: "100%" }}
              />
            </div>
            <div style={{ padding: "22px 24px" }}>
              <div style={{ fontFamily: displayFont, fontSize: 26, fontWeight: 700 }}>{card.title}</div>
              <div style={{ fontSize: 18, color: "rgba(255,255,255,0.7)", marginTop: 4 }}>{card.sub}</div>
            </div>
          </div>
        ))}
      </div>
    </AbsoluteFill>
  );
};

/** 6. Every Shape at Once (360 frames) */
const SceneFormats: React.FC = () => {
  const head = useReveal(8, 24);
  const cards = [
    { src: "ph/fmt-16x9.mp4", ratio: "16:9", sub: "YouTube & Web", w: 620, h: 350, delay: 16 },
    { src: "ph/fmt-1x1.mp4", ratio: "1:1", sub: "Square Feeds", w: 360, h: 360, delay: 28 },
    { src: "ph/fmt-4x5.mp4", ratio: "4:5", sub: "Social Posts", w: 310, h: 390, delay: 40 },
    { src: "ph/fmt-9x16.mp4", ratio: "9:16", sub: "Reels & App Store", w: 280, h: 495, delay: 52 },
  ];

  return (
    <AbsoluteFill
      style={{
        backgroundColor: colors.surface,
        padding: "68px 84px",
        fontFamily: bodyFont,
        color: colors.ink,
        display: "flex",
        flexDirection: "column",
        justifyContent: "space-between",
      }}
    >
      <div style={{ opacity: head, transform: `translateY(${(1 - head) * 18}px)` }}>
        <div style={{ fontFamily: displayFont, fontSize: 64, fontWeight: 700, letterSpacing: "-0.032em" }}>
          One recording. Every shape at once.
        </div>
        <div style={{ fontSize: 26, color: colors.slate, marginTop: 10 }}>
          App Store previews (886×1920 &amp; 1080×1920, 15–30 s checked), ProRes 4444 α, README GIFs &amp; 4K 60 fps.
        </div>
      </div>

      <div
        style={{
          display: "flex",
          alignItems: "flex-end",
          justifyContent: "space-between",
          flex: 1,
          marginTop: 20,
        }}
      >
        {cards.map((c) => {
          const p = useReveal(c.delay, 26);
          return (
            <div
              key={c.ratio}
              style={{
                display: "flex",
                flexDirection: "column",
                alignItems: "center",
                gap: 14,
                opacity: p,
                transform: `translateY(${(1 - p) * 28}px)`,
              }}
            >
              <div
                style={{
                  width: c.w,
                  height: c.h,
                  borderRadius: 24,
                  overflow: "hidden",
                  border: `2px solid ${colors.rule}`,
                  boxShadow: "0 24px 50px rgba(12,13,36,0.14)",
                  backgroundColor: colors.ink,
                }}
              >
                <Video
                  src={staticFile(c.src)}
                  muted
                  loop
                  objectFit="cover"
                  style={{ width: "100%", height: "100%" }}
                />
              </div>
              <div style={{ display: "flex", gap: 10, alignItems: "baseline" }}>
                <span style={{ fontFamily: displayFont, fontSize: 26, fontWeight: 700 }}>{c.ratio}</span>
                <span style={{ fontSize: 20, color: colors.slate }}>{c.sub}</span>
              </div>
            </div>
          );
        })}
      </div>
    </AbsoluteFill>
  );
};

/** 7. 33-Tool Local MCP Server (325 frames) */
const SceneMCP: React.FC = () => {
  const frame = useCurrentFrame();
  const head = useReveal(8, 24);
  const steps = [
    { tool: "make_videos_for_app", note: "Plays Simulator & cuts Reel, App Store & Web clips", at: 38 },
    { tool: "analyze_recording", note: "Detects taps, pauses & private emails/keys to blur", at: 80 },
    { tool: "set_style", note: "Obsidian Desk · Studio Display · lens blur", at: 122 },
    { tool: "render_contact_sheet", note: "Visually verifies every frame before export", at: 164 },
    { tool: "export_project", note: "16:9, 9:16 & App Store preview ready (3.4 s)", at: 206 },
  ];

  return (
    <AbsoluteFill
      style={{
        backgroundColor: colors.ink,
        backgroundImage:
          "radial-gradient(900px 600px at 20% 25%, rgba(59, 63, 216, 0.28), transparent 65%)",
        padding: "70px 92px",
        fontFamily: bodyFont,
        color: colors.white,
        display: "flex",
        flexDirection: "column",
        justifyContent: "space-between",
      }}
    >
      <div style={{ opacity: head }}>
        <div style={{ fontSize: 22, fontWeight: 600, color: colors.amber, letterSpacing: "0.02em" }}>
          BUILT-IN 33-TOOL LOCAL MCP SERVER
        </div>
        <div style={{ fontFamily: displayFont, fontSize: 64, fontWeight: 700, letterSpacing: "-0.032em", marginTop: 8 }}>
          Or let Claude Code &amp; Cursor cut the demo.
        </div>
      </div>

      <div style={{ display: "flex", gap: 48, alignItems: "center", flex: 1, marginTop: 26 }}>
        {/* Left: terminal + stepped tool calls */}
        <div style={{ flex: "1.15", display: "flex", flexDirection: "column", gap: 22 }}>
          <div
            style={{
              backgroundColor: colors.term,
              border: `1px solid ${colors.termBorder}`,
              borderRadius: 20,
              padding: "24px 28px",
              fontFamily: monoFont,
              fontSize: 20,
              color: "#E8E9FF",
            }}
          >
            <span style={{ color: colors.amber }}>$ </span>
            claude mcp add bezelcut -- &quot;/Applications/Bezelcut.app/Contents/MacOS/bezelcut-mcp&quot;
          </div>

          <div style={{ display: "flex", flexDirection: "column", gap: 14 }}>
            {steps.map((s) => {
              const p = interpolate(frame, [s.at, s.at + 20], [0, 1], { ...clamp, easing: easeOut });
              return (
                <div
                  key={s.tool}
                  style={{
                    display: "flex",
                    alignItems: "center",
                    justifyContent: "space-between",
                    padding: "16px 22px",
                    borderRadius: 14,
                    backgroundColor: "rgba(255,255,255,0.06)",
                    border: "1px solid rgba(255,255,255,0.11)",
                    opacity: p,
                    transform: `translateX(${(1 - p) * -24}px)`,
                  }}
                >
                  <span style={{ fontFamily: monoFont, fontSize: 21, color: colors.amber }}>{s.tool}</span>
                  <span style={{ fontSize: 20, color: "rgba(255,255,255,0.78)" }}>{s.note}</span>
                </div>
              );
            })}
          </div>
        </div>

        {/* Right: rendered preview */}
        <div
          style={{
            flex: "0.85",
            borderRadius: 26,
            overflow: "hidden",
            border: "1px solid rgba(255,255,255,0.18)",
            boxShadow: "0 30px 70px rgba(0,0,0,0.5)",
          }}
        >
          <Img src={staticFile("ph/desk-obsidian.png")} style={{ width: "100%", height: 520, objectFit: "cover" }} />
        </div>
      </div>
    </AbsoluteFill>
  );
};

/** 8. Closing CTA (325 frames — icon lands right on the final chord) */
const SceneClosing: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const icon = spring({ frame: frame - 18, fps, config: { damping: 14, stiffness: 120 } });
  const title = useReveal(40, 26);
  const sub = useReveal(68, 28);
  const offer = useReveal(102, 28);

  return (
    <AbsoluteFill
      style={{
        backgroundColor: colors.white,
        backgroundImage:
          "radial-gradient(1000px 620px at 50% 42%, rgba(59, 63, 216, 0.10), transparent 70%)",
        alignItems: "center",
        justifyContent: "center",
        fontFamily: bodyFont,
        color: colors.ink,
      }}
    >
      <div style={{ display: "flex", flexDirection: "column", alignItems: "center", textAlign: "center" }}>
        <Img
          src={staticFile("icon.png")}
          style={{
            width: 176,
            height: 176,
            borderRadius: 40,
            transform: `scale(${0.75 + 0.25 * Math.max(0, icon)})`,
            opacity: Math.max(0, icon),
            boxShadow: "0 24px 60px rgba(12, 13, 36, 0.22)",
          }}
        />
        <div
          style={{
            fontFamily: displayFont,
            fontSize: 108,
            fontWeight: 700,
            letterSpacing: "-0.04em",
            lineHeight: 1.02,
            marginTop: 28,
            opacity: title,
            transform: `translateY(${(1 - title) * 20}px)`,
          }}
        >
          Bezelcut
        </div>
        <div
          style={{
            fontSize: 34,
            color: colors.slate,
            marginTop: 14,
            opacity: sub,
            transform: `translateY(${(1 - sub) * 16}px)`,
          }}
        >
          Free to use · <strong style={{ color: colors.ink }}>$49 once</strong> (3 Macs) · 0 files uploaded
        </div>
        <div
          style={{
            marginTop: 34,
            display: "flex",
            alignItems: "center",
            gap: 18,
            padding: "16px 30px",
            borderRadius: 999,
            backgroundColor: colors.ink,
            color: colors.white,
            fontSize: 26,
            fontWeight: 600,
            opacity: offer,
            transform: `translateY(${(1 - offer) * 14}px)`,
          }}
        >
          <span>bezelcut.com</span>
          <span style={{ color: "rgba(255,255,255,0.35)" }}>·</span>
          <span style={{ color: colors.amber, fontFamily: monoFont, fontSize: 23 }}>
            PRODUCTHUNT (25% off)
          </span>
        </div>
      </div>
    </AbsoluteFill>
  );
};

const cut = (
  <TransitionSeries.Transition
    presentation={fade()}
    timing={linearTiming({ durationInFrames: FADE_F })}
  />
);

// 8 scenes summing to 2930 - 7*20 = 2790 frames (46.50 s @ 60 fps, exact match to soundtrack.wav)
export const PH_LAUNCH_FRAMES = 2790;

export const PHLaunchVideo: React.FC = () => (
  <>
    <Audio src={staticFile("soundtrack.wav")} />
    <TransitionSeries>
      <TransitionSeries.Sequence durationInFrames={295} name="Hook">
        <SceneHook />
      </TransitionSeries.Sequence>
      {cut}
      <TransitionSeries.Sequence durationInFrames={365} name="Before and After">
        <SceneBeforeAfter />
      </TransitionSeries.Sequence>
      {cut}
      <TransitionSeries.Sequence durationInFrames={410} name="Tap Zooms">
        <SceneHeroMotion />
      </TransitionSeries.Sequence>
      {cut}
      <TransitionSeries.Sequence durationInFrames={470} name="3D Desks">
        <SceneDesks />
      </TransitionSeries.Sequence>
      {cut}
      <TransitionSeries.Sequence durationInFrames={380} name="Devices">
        <SceneDevices />
      </TransitionSeries.Sequence>
      {cut}
      <TransitionSeries.Sequence durationInFrames={360} name="Formats">
        <SceneFormats />
      </TransitionSeries.Sequence>
      {cut}
      <TransitionSeries.Sequence durationInFrames={325} name="MCP">
        <SceneMCP />
      </TransitionSeries.Sequence>
      {cut}
      <TransitionSeries.Sequence durationInFrames={325} name="Closing">
        <SceneClosing />
      </TransitionSeries.Sequence>
    </TransitionSeries>
  </>
);
