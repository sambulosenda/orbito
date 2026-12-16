import React from "react";
import { AbsoluteFill, Img, staticFile } from "remotion";
import { BrandHeader, bodyFont, colors, displayFont } from "./PHTheme";

/** Device lineup: every 3D body on one black stage (1270x760). */
const lineup: { img: string; h: number; label: string }[] = [
  { img: "ph4/lid.jpg", h: 232, label: "MacBook · lid opens" },
  { img: "ph4/promax.jpg", h: 316, label: "iPhone 18 Pro Max" },
  { img: "ph4/duo.jpg", h: 302, label: "iPhone Duo · folds" },
  { img: "ph4/watch.jpg", h: 214, label: "Apple Watch" },
  { img: "ph4/pixel.jpg", h: 316, label: "Pixel 10 Pro" },
  { img: "ph4/galaxy.jpg", h: 316, label: "Galaxy S26 Ultra" },
];

export const PHSlideDevices: React.FC = () => (
  <AbsoluteFill
    style={{
      backgroundColor: "#000",
      backgroundImage:
        "radial-gradient(900px 380px at 50% 100%, rgba(59, 63, 216, 0.22), transparent 70%)",
      padding: "46px 56px",
      display: "flex",
      flexDirection: "column",
      fontFamily: bodyFont,
      color: colors.white,
    }}
  >
    <BrandHeader dark badge="Drawn live in 3D · no model files" />

    <div style={{ marginTop: 34, display: "flex", alignItems: "flex-end", justifyContent: "space-between" }}>
      <div
        style={{
          fontFamily: displayFont,
          fontSize: 52,
          fontWeight: 700,
          letterSpacing: "-0.035em",
          lineHeight: 1.04,
        }}
      >
        Every device your app runs on.
      </div>
    </div>
    <div style={{ marginTop: 12, fontSize: 20, color: "rgba(255,255,255,0.7)" }}>
      iPhone, Android, Watch, foldable and Mac. Fold the Duo or open the lid right on the timeline.
    </div>

    <div
      style={{
        flex: 1,
        display: "flex",
        alignItems: "flex-end",
        justifyContent: "center",
        gap: 0,
        paddingBottom: 8,
      }}
    >
      {lineup.map((d) => (
        <div key={d.img} style={{ display: "flex", flexDirection: "column", alignItems: "center", gap: 10 }}>
          <Img src={staticFile(d.img)} style={{ height: d.h, display: "block", mixBlendMode: "screen", margin: "0 -14px" }} />
          <div style={{ fontSize: 14, fontWeight: 600, color: "rgba(255,255,255,0.82)", whiteSpace: "nowrap" }}>
            {d.label}
          </div>
        </div>
      ))}
    </div>

    <div
      style={{
        borderTop: "1px solid rgba(255,255,255,0.12)",
        paddingTop: 14,
        fontSize: 15,
        color: "rgba(255,255,255,0.6)",
      }}
    >
      Also iPad, Studio Display and Mac windows · Realistic, Flat or Screen-only styles
    </div>
  </AbsoluteFill>
);

const Shot: React.FC<{ src: string; width: number; dark?: boolean }> = ({ src, width, dark }) => (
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

const Point: React.FC<{ title: string; body: string; dark?: boolean }> = ({ title, body, dark }) => (
  <div style={{ display: "flex", flexDirection: "column", gap: 4 }}>
    <div style={{ fontSize: 18, fontWeight: 700, color: dark ? colors.white : colors.ink }}>{title}</div>
    <div style={{ fontSize: 15.5, lineHeight: 1.4, color: dark ? "rgba(255,255,255,0.66)" : colors.slate }}>
      {body}
    </div>
  </div>
);

/** Editor close-up: the real app window (1270x760). */
export const PHSlideEditor: React.FC = () => (
  <AbsoluteFill
    style={{
      backgroundColor: colors.surface,
      backgroundImage: "radial-gradient(800px 520px at 75% 55%, rgba(59, 63, 216, 0.10), transparent 70%)",
      padding: "46px 56px",
      display: "flex",
      flexDirection: "column",
      fontFamily: bodyFont,
    }}
  >
    <BrandHeader badge="Native SwiftUI editor" />
    <div style={{ flex: 1, display: "flex", alignItems: "center", gap: 40 }}>
      <div style={{ flex: "0 0 300px", display: "flex", flexDirection: "column", gap: 24 }}>
        <div
          style={{
            fontFamily: displayFont,
            fontSize: 44,
            fontWeight: 700,
            letterSpacing: "-0.035em",
            lineHeight: 1.04,
            color: colors.ink,
          }}
        >
          A real editor. Every choice stays editable.
        </div>
        <Point title="Timeline" body="Trims, tap zooms and camera moves you can drag." />
        <Point title="Look" body="Device, finish, size and framing in one panel." />
        <Point title="Auto-Blur" body="Emails, keys and card numbers found on-device." />
      </div>
      <Shot src="ph4/ui-edit1.jpg" width={818} />
    </div>
  </AbsoluteFill>
);

/** Export: the real destination picker (1270x760). */
export const PHSlideExport: React.FC = () => (
  <AbsoluteFill
    style={{
      backgroundColor: colors.ink,
      backgroundImage:
        "radial-gradient(760px 500px at 30% 50%, rgba(59, 63, 216, 0.30), transparent 65%), radial-gradient(500px 380px at 92% 90%, rgba(255, 176, 46, 0.12), transparent 65%)",
      padding: "46px 56px",
      display: "flex",
      flexDirection: "column",
      fontFamily: bodyFont,
      color: colors.white,
    }}
  >
    <BrandHeader dark badge="Batch export · up to 4K 60 fps" />
    <div style={{ flex: 1, display: "flex", alignItems: "center", gap: 40 }}>
      <Shot src="ph4/ui-export.jpg" width={818} dark />
      <div style={{ flex: 1, display: "flex", flexDirection: "column", gap: 24 }}>
        <div
          style={{
            fontFamily: displayFont,
            fontSize: 44,
            fontWeight: 700,
            letterSpacing: "-0.035em",
            lineHeight: 1.04,
          }}
        >
          One edit. Every destination.
        </div>
        <Point dark title="Tick and go" body="YouTube 4K, Reels, Instagram, website, README GIF and stills together." />
        <Point dark title="App Store checked" body="886×1920 and 1080×1920, 15–30 s rules checked before export." />
        <Point dark title="ProRes 4444" body="With alpha, for your own editor." />
      </div>
    </div>
  </AbsoluteFill>
);
