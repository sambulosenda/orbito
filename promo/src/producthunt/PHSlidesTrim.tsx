import React from "react";
import { AbsoluteFill, Img, staticFile } from "remotion";
import { BrandHeader, bodyFont, colors, displayFont, monoFont } from "./PHTheme";

/**
 * Trimmed Product Hunt gallery: one headline per slide, the product as big
 * as it fits, no bullets. 1270x760 each.
 */

const pad = "46px 56px";

const Headline: React.FC<{ children: React.ReactNode; size?: number; dark?: boolean; center?: boolean }> = ({
  children,
  size = 60,
  dark,
  center,
}) => (
  <div
    style={{
      fontFamily: displayFont,
      fontSize: size,
      fontWeight: 700,
      letterSpacing: "-0.035em",
      lineHeight: 1.02,
      color: dark ? colors.white : colors.ink,
      textAlign: center ? "center" : "left",
    }}
  >
    {children}
  </div>
);

const Sub: React.FC<{ children: React.ReactNode; dark?: boolean; center?: boolean }> = ({ children, dark, center }) => (
  <div
    style={{
      fontSize: 22,
      lineHeight: 1.35,
      color: dark ? "rgba(255,255,255,0.68)" : colors.slate,
      textAlign: center ? "center" : "left",
    }}
  >
    {children}
  </div>
);

const Light: React.FC<{ children: React.ReactNode; bg?: string }> = ({ children, bg }) => (
  <AbsoluteFill
    style={{
      backgroundColor: colors.white,
      backgroundImage: bg,
      padding: pad,
      display: "flex",
      flexDirection: "column",
      fontFamily: bodyFont,
    }}
  >
    {children}
  </AbsoluteFill>
);

const Dark: React.FC<{ children: React.ReactNode; bg?: string; base?: string }> = ({ children, bg, base }) => (
  <AbsoluteFill
    style={{
      backgroundColor: base ?? colors.ink,
      backgroundImage: bg,
      padding: pad,
      display: "flex",
      flexDirection: "column",
      fontFamily: bodyFont,
      color: colors.white,
    }}
  >
    {children}
  </AbsoluteFill>
);

const Window: React.FC<{ src: string; width: number; dark?: boolean }> = ({ src, width, dark }) => (
  <Img
    src={staticFile(src)}
    style={{
      width,
      display: "block",
      borderRadius: 14,
      border: dark ? "1px solid rgba(255,255,255,0.14)" : "1px solid rgba(12,13,36,0.10)",
      boxShadow: dark
        ? "0 30px 80px rgba(0,0,0,0.55)"
        : "0 30px 70px rgba(12,13,36,0.22), 0 6px 18px rgba(12,13,36,0.10)",
    }}
  />
);

const Caption: React.FC<{ children: React.ReactNode; strong?: boolean }> = ({ children, strong }) => (
  <div style={{ fontSize: 17, fontWeight: strong ? 700 : 600, color: strong ? colors.ink : colors.slate }}>
    {children}
  </div>
);

/** 1. Hero: raw recording in, 3D demo out. */
export const PHTrim1Hero: React.FC = () => (
  <Light bg="radial-gradient(900px 560px at 78% 55%, rgba(59, 63, 216, 0.13), transparent 70%)">
    <BrandHeader />
    <div style={{ flex: 1, display: "flex", alignItems: "center", gap: 44 }}>
      <div style={{ flex: "0 0 440px" }}>
        <Headline size={52}>
          <span style={{ whiteSpace: "nowrap" }}>Screen recording in.</span>
          <br />
          <span style={{ color: colors.blue, whiteSpace: "nowrap" }}>3D app demo out.</span>
        </Headline>
      </div>
      <div style={{ flex: 1, display: "flex", alignItems: "center", justifyContent: "center", gap: 26 }}>
        <div style={{ display: "flex", flexDirection: "column", alignItems: "center", gap: 14 }}>
          <div
            style={{
              width: 200,
              height: 435,
              borderRadius: 24,
              overflow: "hidden",
              border: `2px solid ${colors.rule}`,
              boxShadow: "0 16px 36px rgba(12, 13, 36, 0.10)",
            }}
          >
            <Img src={staticFile("ph/before-raw.webp")} style={{ width: "100%", height: "100%", objectFit: "cover" }} />
          </div>
          <Caption>Raw · 26 s</Caption>
        </div>
        <svg width="34" height="34" viewBox="0 0 24 24" style={{ flexShrink: 0 }}>
          <path d="M5 12h14M13 6l6 6-6 6" fill="none" stroke={colors.blue} strokeWidth="2.5" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
        <div style={{ display: "flex", flexDirection: "column", alignItems: "center", gap: 14 }}>
          <div
            style={{
              width: 380,
              height: 520,
              borderRadius: 26,
              overflow: "hidden",
              boxShadow: "0 30px 64px rgba(12, 13, 36, 0.28)",
            }}
          >
            <Img src={staticFile("ph/hero-film.webp")} style={{ width: "100%", height: "100%", objectFit: "cover" }} />
          </div>
          <Caption strong>Bezelcut's first cut · 9 s</Caption>
        </div>
      </div>
    </div>
  </Light>
);

/** 2. MCP: let your coding agent cut it. */
export const PHTrim2MCP: React.FC = () => (
  <Dark bg="radial-gradient(750px 500px at 20% 30%, rgba(59, 63, 216, 0.30), transparent 65%), radial-gradient(600px 420px at 85% 85%, rgba(255, 176, 46, 0.12), transparent 65%)">
    <BrandHeader dark badge="Built-in MCP server" />
    <div style={{ flex: 1, display: "flex", alignItems: "center", gap: 44 }}>
      <div style={{ flex: "0 0 560px", display: "flex", flexDirection: "column", gap: 34 }}>
        <Headline dark size={60}>
          Or let Claude Code cut the demo.
        </Headline>
        <div
          style={{
            backgroundColor: colors.term,
            border: `1px solid ${colors.termBorder}`,
            borderRadius: 16,
            padding: "22px 26px",
            fontFamily: monoFont,
            fontSize: 19,
            lineHeight: 1.55,
            color: "#E8E9FF",
          }}
        >
          <span style={{ color: colors.amber }}>$ </span>claude mcp add bezelcut --
          <br />
          <span style={{ color: "rgba(232,233,255,0.75)" }}>"/Applications/Bezelcut.app/…/bezelcut-mcp"</span>
        </div>
      </div>
      <Img
        src={staticFile("ph/desk-obsidian.png")}
        style={{
          flex: 1,
          minWidth: 0,
          borderRadius: 18,
          border: "1px solid rgba(255,255,255,0.12)",
          boxShadow: "0 30px 80px rgba(0,0,0,0.5)",
        }}
      />
    </div>
  </Dark>
);

/** 3. Device lineup. */
const lineup: { img: string; h: number; label: string }[] = [
  { img: "ph4/lid.jpg", h: 250, label: "MacBook" },
  { img: "ph4/promax.jpg", h: 340, label: "iPhone 18 Pro Max" },
  { img: "ph4/duo.jpg", h: 325, label: "iPhone Duo" },
  { img: "ph4/watch.jpg", h: 230, label: "Apple Watch" },
  { img: "ph4/pixel.jpg", h: 340, label: "Pixel 10 Pro" },
  { img: "ph4/galaxy.jpg", h: 340, label: "Galaxy S26 Ultra" },
];

export const PHTrim3Devices: React.FC = () => (
  <Dark base="#000" bg="radial-gradient(900px 380px at 50% 100%, rgba(59, 63, 216, 0.22), transparent 70%)">
    <BrandHeader dark />
    <div style={{ marginTop: 30 }}>
      <Headline dark size={60}>
        Every device your app runs on.
      </Headline>
    </div>
    <div style={{ flex: 1, display: "flex", alignItems: "flex-end", justifyContent: "center" }}>
      {lineup.map((d) => (
        <div key={d.img} style={{ display: "flex", flexDirection: "column", alignItems: "center", gap: 12 }}>
          <Img
            src={staticFile(d.img)}
            style={{ height: d.h, display: "block", mixBlendMode: "screen", margin: "0 -16px" }}
          />
          <div style={{ fontSize: 16, fontWeight: 600, color: "rgba(255,255,255,0.8)", whiteSpace: "nowrap" }}>
            {d.label}
          </div>
        </div>
      ))}
    </div>
  </Dark>
);

/** 4. Studio desks. */
const Tile: React.FC<{ src: string; label: string; style?: React.CSSProperties }> = ({ src, label, style }) => (
  <div style={{ position: "relative", borderRadius: 18, overflow: "hidden", ...style }}>
    <Img src={staticFile(src)} style={{ width: "100%", height: "100%", objectFit: "cover", display: "block" }} />
    <div
      style={{
        position: "absolute",
        left: 16,
        bottom: 14,
        padding: "6px 12px",
        borderRadius: 999,
        backgroundColor: "rgba(12,13,36,0.72)",
        fontSize: 15,
        fontWeight: 600,
      }}
    >
      {label}
    </div>
  </div>
);

export const PHTrim4Desks: React.FC = () => (
  <Dark bg="radial-gradient(800px 500px at 15% 10%, rgba(59, 63, 216, 0.22), transparent 65%)">
    <BrandHeader dark />
    <div style={{ marginTop: 26, marginBottom: 26 }}>
      <Headline dark size={56}>
        Studio desks, lit like a photo shoot.
      </Headline>
    </div>
    <div style={{ flex: 1, display: "flex", gap: 14, minHeight: 0 }}>
      <Tile src="ph/desk-walnut.png" label="Warm Desk" style={{ flex: 1.75 }} />
      <div style={{ flex: 1, display: "flex", flexDirection: "column", gap: 14 }}>
        <Tile src="ph/desk-loft.png" label="Golden Loft" style={{ flex: 1 }} />
        <Tile src="ph/desk-daylight.png" label="Daylight Oak" style={{ flex: 1 }} />
      </div>
    </div>
  </Dark>
);

/** 5. Editor. */
export const PHTrim5Editor: React.FC = () => (
  <Light bg="radial-gradient(800px 520px at 75% 55%, rgba(59, 63, 216, 0.10), transparent 70%)">
    <BrandHeader />
    <div style={{ flex: 1, display: "flex", alignItems: "center", gap: 40 }}>
      <div style={{ flex: "0 0 290px" }}>
        <Headline size={54}>A real Mac editor.</Headline>
      </div>
      <Window src="ph4/ui-edit1.jpg" width={828} />
    </div>
  </Light>
);

/** 6. Export. */
export const PHTrim6Export: React.FC = () => (
  <Dark bg="radial-gradient(760px 500px at 30% 50%, rgba(59, 63, 216, 0.30), transparent 65%)">
    <BrandHeader dark />
    <div style={{ flex: 1, display: "flex", alignItems: "center", gap: 40 }}>
      <Window src="ph4/ui-export.jpg" width={828} dark />
      <div style={{ flex: 1, display: "flex", flexDirection: "column", gap: 18 }}>
        <Headline dark size={54}>
          One edit. Every format.
        </Headline>
        <Sub dark>YouTube, Reels, web and GIF, in one go.</Sub>
      </div>
    </div>
  </Dark>
);

/** 7. Pricing. */
const Stat: React.FC<{ big: string; small: string; accent?: boolean }> = ({ big, small, accent }) => (
  <div
    style={{
      flex: 1,
      padding: "34px 30px",
      borderRadius: 22,
      backgroundColor: accent ? colors.ink : colors.surface,
      border: accent ? "none" : `1px solid ${colors.rule}`,
      display: "flex",
      flexDirection: "column",
      gap: 8,
    }}
  >
    <div
      style={{
        fontFamily: displayFont,
        fontSize: 76,
        fontWeight: 700,
        letterSpacing: "-0.04em",
        lineHeight: 1,
        color: accent ? colors.amber : colors.blue,
      }}
    >
      {big}
    </div>
    <div style={{ fontSize: 22, fontWeight: 600, color: accent ? colors.white : colors.ink }}>{small}</div>
  </div>
);

export const PHTrim7Pricing: React.FC = () => (
  <Light bg="radial-gradient(900px 400px at 50% 0%, rgba(59, 63, 216, 0.09), transparent 70%)">
    <BrandHeader />
    <div style={{ flex: 1, display: "flex", flexDirection: "column", justifyContent: "center", gap: 40 }}>
      <Headline size={64} center>
        Free to use. <span style={{ color: colors.blue }}>$49 once.</span>
      </Headline>
      <div style={{ display: "flex", gap: 20 }}>
        <Stat big="0" small="files uploaded" />
        <Stat big="3.4 s" small="to render a 1080p60 demo" />
        <Stat big="3 Macs" small="one licence · no subscription" accent />
      </div>
      <div
        style={{
          alignSelf: "center",
          display: "flex",
          alignItems: "center",
          gap: 16,
          padding: "12px 14px 12px 24px",
          borderRadius: 999,
          backgroundColor: "#FFF3DC",
          border: "1px solid rgba(255,176,46,0.5)",
        }}
      >
        <div style={{ fontSize: 21, fontWeight: 700, color: colors.ink }}>Launch week: 25% off</div>
        <div
          style={{
            padding: "8px 16px",
            borderRadius: 999,
            backgroundColor: colors.ink,
            color: colors.amber,
            fontFamily: monoFont,
            fontWeight: 500,
            fontSize: 19,
            letterSpacing: "0.06em",
          }}
        >
          PRODUCTHUNT
        </div>
      </div>
    </div>
  </Light>
);
