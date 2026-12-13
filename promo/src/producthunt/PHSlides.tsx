import React from "react";
import { AbsoluteFill, Img, interpolate, staticFile, useCurrentFrame } from "remotion";
import { BrandHeader, bodyFont, colors, displayFont, monoFont } from "./PHTheme";

export const PH_SLIDE_W = 1270;
export const PH_SLIDE_H = 760;

/** Slide 1: Hero Before -> After (1270x760) */
export const PHSlide1Hero: React.FC = () => (
  <AbsoluteFill
    style={{
      backgroundColor: colors.white,
      backgroundImage:
        "radial-gradient(900px 560px at 82% 52%, rgba(59, 63, 216, 0.12), transparent 70%), radial-gradient(500px 400px at 14% 92%, rgba(255, 176, 46, 0.10), transparent 65%)",
      padding: "46px 56px",
      display: "flex",
      flexDirection: "column",
      justifyContent: "space-between",
      fontFamily: bodyFont,
    }}
  >
    <BrandHeader badge="Native Mac App · Rust + Metal · 100% Offline" />

    <div
      style={{
        display: "flex",
        alignItems: "center",
        gap: 48,
        flex: 1,
        marginTop: 24,
      }}
    >
      {/* Left copy */}
      <div style={{ flex: "0 0 510px", display: "flex", flexDirection: "column", gap: 20 }}>
        <div
          style={{
            fontFamily: displayFont,
            fontSize: 56,
            fontWeight: 700,
            lineHeight: 1.05,
            letterSpacing: "-0.035em",
            color: colors.ink,
          }}
        >
          Turn any screen recording into a{" "}
          <span style={{ color: colors.blue }}>3D app demo.</span>
        </div>

        <div
          style={{
            fontSize: 21,
            lineHeight: 1.42,
            color: colors.slate,
            maxWidth: 470,
          }}
        >
          Drop in an iPhone, Android, iPad or Mac recording. Bezelcut trims pauses, zooms in on every tap and blurs private test info on the first pass.
        </div>

        <div style={{ display: "flex", flexWrap: "wrap", gap: 10, marginTop: 6 }}>
          {[
            "iOS Simulator & USB iPhone",
            "Mac Windows",
            "Auto Tap Zooms",
            "Free to use · $49 once",
          ].map((label) => (
            <div
              key={label}
              style={{
                padding: "9px 14px",
                borderRadius: 10,
                backgroundColor: colors.surface,
                border: `1px solid ${colors.rule}`,
                fontSize: 14,
                fontWeight: 600,
                color: colors.ink,
              }}
            >
              {label}
            </div>
          ))}
        </div>
      </div>

      {/* Right Before -> After visual */}
      <div
        style={{
          flex: 1,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          gap: 22,
          height: 530,
        }}
      >
        {/* Before */}
        <div
          style={{
            display: "flex",
            flexDirection: "column",
            alignItems: "center",
            gap: 12,
          }}
        >
          <div
            style={{
              width: 214,
              height: 452,
              borderRadius: 24,
              overflow: "hidden",
              border: `2px solid ${colors.rule}`,
              boxShadow: "0 16px 36px rgba(12, 13, 36, 0.10)",
              backgroundColor: "#000",
            }}
          >
            <Img
              src={staticFile("ph/before-raw.webp")}
              style={{ width: "100%", height: "100%", objectFit: "cover" }}
            />
          </div>
          <div style={{ fontSize: 14, fontWeight: 600, color: colors.slate }}>
            Raw recording (26 s)
          </div>
        </div>

        {/* Arrow */}
        <div
          style={{
            width: 52,
            height: 52,
            borderRadius: 999,
            backgroundColor: colors.ink,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            flexShrink: 0,
            boxShadow: "0 10px 24px rgba(12, 13, 36, 0.22)",
          }}
        >
          <svg width="24" height="24" viewBox="0 0 24 24">
            <path
              d="M5 12h14M13 6l6 6-6 6"
              fill="none"
              stroke={colors.amber}
              strokeWidth="2.5"
              strokeLinecap="round"
              strokeLinejoin="round"
            />
          </svg>
        </div>

        {/* After */}
        <div
          style={{
            display: "flex",
            flexDirection: "column",
            alignItems: "center",
            gap: 12,
          }}
        >
          <div
            style={{
              width: 288,
              height: 500,
              borderRadius: 26,
              overflow: "hidden",
              border: "2px solid rgba(59, 63, 216, 0.28)",
              boxShadow: "0 28px 60px rgba(12, 13, 36, 0.24)",
              backgroundColor: colors.ink,
            }}
          >
            <Img
              src={staticFile("ph/fmt-9x16.webp")}
              style={{ width: "100%", height: "100%", objectFit: "cover" }}
            />
          </div>
          <div style={{ fontSize: 14, fontWeight: 700, color: colors.ink }}>
            First export by Bezelcut (9 s)
          </div>
        </div>
      </div>
    </div>
  </AbsoluteFill>
);

/** Slide 2: 3D Studio Desks & Realistic Hardware (1270x760) */
export const PHSlide2Desks: React.FC = () => (
  <AbsoluteFill
    style={{
      backgroundColor: colors.ink,
      backgroundImage:
        "radial-gradient(800px 500px at 80% 18%, rgba(255, 176, 46, 0.14), transparent 65%), radial-gradient(700px 500px at 15% 88%, rgba(59, 63, 216, 0.24), transparent 68%)",
      padding: "44px 54px",
      display: "flex",
      flexDirection: "column",
      justifyContent: "space-between",
      fontFamily: bodyFont,
      color: colors.white,
    }}
  >
    <BrandHeader dark badge="New in Bezelcut 1.5" />

    <div style={{ display: "flex", alignItems: "flex-end", justifyContent: "space-between", marginTop: 14 }}>
      <div>
        <div
          style={{
            fontFamily: displayFont,
            fontSize: 48,
            fontWeight: 700,
            letterSpacing: "-0.032em",
            lineHeight: 1.06,
          }}
        >
          Architectural 3D desks &amp; procedural hardware.
        </div>
        <div
          style={{
            fontSize: 19,
            color: "rgba(255, 255, 255, 0.72)",
            marginTop: 10,
          }}
        >
          16 templates including 7 studio desks, lighting moods, Silk &amp; Horizon backgrounds, whole-frame grain and lens blur.
        </div>
      </div>
    </div>

    {/* Visual grid: Big Walnut Hero on left, 3 crisp desk shots stacked/tiled on right */}
    <div style={{ display: "flex", gap: 18, marginTop: 22, flex: 1 }}>
      {/* Main hero desk */}
      <div
        style={{
          flex: "1.45",
          position: "relative",
          borderRadius: 20,
          overflow: "hidden",
          border: "1px solid rgba(255, 255, 255, 0.14)",
          boxShadow: "0 24px 60px rgba(0, 0, 0, 0.45)",
        }}
      >
        <Img
          src={staticFile("ph/desk-walnut.png")}
          style={{ width: "100%", height: "100%", objectFit: "cover" }}
        />
        <div
          style={{
            position: "absolute",
            left: 16,
            bottom: 16,
            padding: "6px 12px",
            borderRadius: 8,
            backgroundColor: "rgba(12, 13, 36, 0.78)",
            border: "1px solid rgba(255, 255, 255, 0.15)",
            fontSize: 13,
            fontWeight: 600,
          }}
        >
          Warm Desk · Studio Display
        </div>
      </div>

      {/* Right column: 2 stacked + bottom pair */}
      <div style={{ flex: "1", display: "flex", flexDirection: "column", gap: 18 }}>
        <div
          style={{
            flex: 1,
            position: "relative",
            borderRadius: 18,
            overflow: "hidden",
            border: "1px solid rgba(255, 255, 255, 0.14)",
          }}
        >
          <Img
            src={staticFile("ph/desk-loft.png")}
            style={{ width: "100%", height: "100%", objectFit: "cover" }}
          />
          <div
            style={{
              position: "absolute",
              left: 12,
              bottom: 12,
              padding: "5px 10px",
              borderRadius: 7,
              backgroundColor: "rgba(12, 13, 36, 0.78)",
              fontSize: 12,
              fontWeight: 600,
            }}
          >
            Golden Loft · Sunset mood
          </div>
        </div>
        <div style={{ flex: 1, display: "flex", gap: 18 }}>
          <div
            style={{
              flex: 1,
              position: "relative",
              borderRadius: 18,
              overflow: "hidden",
              border: "1px solid rgba(255, 255, 255, 0.14)",
            }}
          >
            <Img
              src={staticFile("ph/desk-phone.png")}
              style={{ width: "100%", height: "100%", objectFit: "cover" }}
            />
            <div
              style={{
                position: "absolute",
                left: 10,
                bottom: 10,
                padding: "4px 9px",
                borderRadius: 7,
                backgroundColor: "rgba(12, 13, 36, 0.78)",
                fontSize: 11.5,
                fontWeight: 600,
              }}
            >
              Obsidian · iPhone 18 Pro
            </div>
          </div>
          <div
            style={{
              flex: 1,
              position: "relative",
              borderRadius: 18,
              overflow: "hidden",
              border: "1px solid rgba(255, 255, 255, 0.14)",
            }}
          >
            <Img
              src={staticFile("ph/desk-daylight.png")}
              style={{ width: "100%", height: "100%", objectFit: "cover" }}
            />
            <div
              style={{
                position: "absolute",
                left: 10,
                bottom: 10,
                padding: "4px 9px",
                borderRadius: 7,
                backgroundColor: "rgba(12, 13, 36, 0.78)",
                fontSize: 11.5,
                fontWeight: 600,
              }}
            >
              Daylight Desk · Oak
            </div>
          </div>
        </div>
      </div>
    </div>

    {/* Bottom hardware strip */}
    <div
      style={{
        display: "flex",
        alignItems: "center",
        justifyContent: "space-between",
        marginTop: 18,
        paddingTop: 14,
        borderTop: "1px solid rgba(255, 255, 255, 0.12)",
        fontSize: 14,
        color: "rgba(255, 255, 255, 0.74)",
      }}
    >
      <span>
        <strong style={{ color: colors.amber }}>Procedural 3D bodies:</strong> iPhone 18 Pro · Foldable Duo · Pixel 10 Pro · Galaxy S26 Ultra · MacBook · Apple Watch · Studio Display
      </span>
      <span style={{ color: colors.white, fontWeight: 600 }}>Zero heavy 3D files</span>
    </div>
  </AbsoluteFill>
);

/** Slide 3: Every Shape at Once + App Store Preview Validation (1270x760) */
export const PHSlide3Formats: React.FC = () => (
  <AbsoluteFill
    style={{
      backgroundColor: colors.surface,
      padding: "46px 56px",
      display: "flex",
      flexDirection: "column",
      justifyContent: "space-between",
      fontFamily: bodyFont,
      color: colors.ink,
    }}
  >
    <BrandHeader badge="Batch Export · Up to 4K 60 fps" />

    <div style={{ marginTop: 18 }}>
      <div
        style={{
          fontFamily: displayFont,
          fontSize: 50,
          fontWeight: 700,
          letterSpacing: "-0.032em",
          lineHeight: 1.06,
        }}
      >
        One recording. Every shape at once.
      </div>
      <div style={{ fontSize: 19, color: colors.slate, marginTop: 10 }}>
        Each aspect ratio is recomposed for its own frame — never cropped. App Store preview sizes &amp; 15–30 s rules checked before export.
      </div>
    </div>

    {/* True-proportion format cards */}
    <div
      style={{
        display: "flex",
        alignItems: "flex-end",
        justifyContent: "space-between",
        gap: 24,
        marginTop: 22,
        flex: 1,
      }}
    >
      {[
        {
          img: "ph/fmt-16x9.webp",
          ratio: "16:9",
          sub: "YouTube & Web",
          w: 440,
          h: 248,
        },
        {
          img: "ph/fmt-1x1.webp",
          ratio: "1:1",
          sub: "Square Feeds",
          w: 256,
          h: 256,
        },
        {
          img: "ph/fmt-4x5.webp",
          ratio: "4:5",
          sub: "Social Posts",
          w: 224,
          h: 280,
        },
        {
          img: "ph/fmt-9x16.webp",
          ratio: "9:16",
          sub: "Reels & App Store",
          w: 196,
          h: 348,
        },
      ].map((item) => (
        <div
          key={item.ratio}
          style={{
            display: "flex",
            flexDirection: "column",
            alignItems: "center",
            gap: 12,
          }}
        >
          <div
            style={{
              width: item.w,
              height: item.h,
              borderRadius: 18,
              overflow: "hidden",
              border: `1.5px solid ${colors.rule}`,
              boxShadow: "0 18px 42px rgba(12, 13, 36, 0.14)",
              backgroundColor: colors.ink,
            }}
          >
            <Img
              src={staticFile(item.img)}
              style={{ width: "100%", height: "100%", objectFit: "cover" }}
            />
          </div>
          <div style={{ display: "flex", alignItems: "baseline", gap: 8 }}>
            <span style={{ fontFamily: displayFont, fontSize: 18, fontWeight: 700 }}>
              {item.ratio}
            </span>
            <span style={{ fontSize: 14, color: colors.slate }}>{item.sub}</span>
          </div>
        </div>
      ))}
    </div>

    {/* Bottom export chips */}
    <div
      style={{
        display: "flex",
        alignItems: "center",
        gap: 12,
        marginTop: 26,
        paddingTop: 18,
        borderTop: `1px solid ${colors.rule}`,
        flexWrap: "wrap",
      }}
    >
      <span style={{ fontSize: 14, fontWeight: 700, color: colors.slate, marginRight: 4 }}>
        ALSO EXPORTS
      </span>
      {[
        "App Store 886×1920 & 1080×1920 (15–30 s checked)",
        "ProRes 4444 with Alpha",
        "GitHub README GIFs",
        "PNG Stills",
        "10-bit HEVC & H.264",
      ].map((chip) => (
        <div
          key={chip}
          style={{
            padding: "8px 13px",
            borderRadius: 999,
            backgroundColor: colors.white,
            border: `1px solid ${colors.rule}`,
            fontSize: 13.5,
            fontWeight: 600,
            color: colors.ink,
          }}
        >
          {chip}
        </div>
      ))}
    </div>
  </AbsoluteFill>
);

/** Slide 4: Built-in 33-tool Local MCP Server (1270x760) */
export const PHSlide4MCP: React.FC = () => (
  <AbsoluteFill
    style={{
      backgroundColor: colors.ink,
      backgroundImage:
        "radial-gradient(750px 500px at 20% 25%, rgba(59, 63, 216, 0.28), transparent 65%), radial-gradient(600px 420px at 85% 82%, rgba(255, 176, 46, 0.14), transparent 65%)",
      padding: "46px 56px",
      display: "flex",
      flexDirection: "column",
      justifyContent: "space-between",
      fontFamily: bodyFont,
      color: colors.white,
    }}
  >
    <BrandHeader dark badge="Built-in 33-Tool Local MCP Server" />

    <div style={{ display: "flex", gap: 44, alignItems: "center", flex: 1, marginTop: 22 }}>
      {/* Left: headline + terminal */}
      <div style={{ flex: "1.15", display: "flex", flexDirection: "column", gap: 20 }}>
        <div
          style={{
            fontFamily: displayFont,
            fontSize: 50,
            fontWeight: 700,
            letterSpacing: "-0.032em",
            lineHeight: 1.06,
          }}
        >
          Or let Claude Code &amp; Cursor cut the demo.
        </div>
        <div style={{ fontSize: 19, lineHeight: 1.45, color: "rgba(255, 255, 255, 0.74)" }}>
          Record an Xcode Simulator, detect taps, blur private details, inspect rendered frames via contact sheets, and export — 100% locally.
        </div>

        {/* One-line install terminal */}
        <div
          style={{
            backgroundColor: colors.term,
            border: `1px solid ${colors.termBorder}`,
            borderRadius: 16,
            padding: "18px 22px",
            display: "flex",
            flexDirection: "column",
            gap: 10,
          }}
        >
          <div style={{ display: "flex", gap: 7, alignItems: "center" }}>
            <span style={{ width: 10, height: 10, borderRadius: 99, backgroundColor: "#FF5F56" }} />
            <span style={{ width: 10, height: 10, borderRadius: 99, backgroundColor: "#FFBD2E" }} />
            <span style={{ width: 10, height: 10, borderRadius: 99, backgroundColor: "#27C93F" }} />
            <span
              style={{
                marginLeft: 8,
                fontSize: 12.5,
                fontFamily: monoFont,
                color: "rgba(255,255,255,0.48)",
              }}
            >
              One command in Claude Code · One click in Settings for Cursor
            </span>
          </div>
          <div
            style={{
              fontFamily: monoFont,
              fontSize: 14.5,
              lineHeight: 1.55,
              color: "#E8E9FF",
              wordBreak: "break-all",
            }}
          >
            <span style={{ color: colors.amber }}>$ </span>
            claude mcp add bezelcut --
            <br />
            &quot;/Applications/Bezelcut.app/Contents/MacOS/bezelcut-mcp&quot;
          </div>
        </div>

        {/* Agent log steps */}
        <div
          style={{
            display: "grid",
            gridTemplateColumns: "1fr 1fr",
            gap: 10,
          }}
        >
          {[
            ["make_videos_for_app", "Plays Simulator & cuts 3 videos"],
            ["analyze_recording", "Finds taps, pauses & PII to blur"],
            ["set_style", "3D desk, lighting mood & lens blur"],
            ["render_contact_sheet", "Visual QA before exporting"],
          ].map(([tool, desc]) => (
            <div
              key={tool}
              style={{
                padding: "11px 14px",
                borderRadius: 12,
                backgroundColor: "rgba(255, 255, 255, 0.05)",
                border: "1px solid rgba(255, 255, 255, 0.10)",
                display: "flex",
                flexDirection: "column",
                gap: 3,
              }}
            >
              <span style={{ fontFamily: monoFont, fontSize: 13, color: colors.amber }}>
                {tool}
              </span>
              <span style={{ fontSize: 13, color: "rgba(255, 255, 255, 0.72)" }}>{desc}</span>
            </div>
          ))}
        </div>
      </div>

      {/* Right: Rendered result + handoff card */}
      <div
        style={{
          flex: "0.85",
          display: "flex",
          flexDirection: "column",
          gap: 16,
        }}
      >
        <div
          style={{
            borderRadius: 20,
            overflow: "hidden",
            border: "1px solid rgba(255, 255, 255, 0.16)",
            boxShadow: "0 24px 60px rgba(0, 0, 0, 0.45)",
          }}
        >
          <Img
            src={staticFile("ph/desk-obsidian.png")}
            style={{ width: "100%", height: 295, objectFit: "cover" }}
          />
        </div>
        <div
          style={{
            display: "flex",
            alignItems: "center",
            gap: 16,
            padding: "16px 18px",
            borderRadius: 16,
            backgroundColor: "rgba(255, 255, 255, 0.06)",
            border: "1px solid rgba(255, 255, 255, 0.12)",
          }}
        >
          <Img
            src={staticFile("ph/fmt-1x1.webp")}
            style={{ width: 92, height: 92, borderRadius: 12, objectFit: "cover", flexShrink: 0 }}
          />
          <div style={{ display: "flex", flexDirection: "column", gap: 6 }}>
            <div style={{ fontFamily: displayFont, fontSize: 18, fontWeight: 600 }}>
              Hands back an editable project
            </div>
            <div style={{ fontSize: 14, lineHeight: 1.4, color: "rgba(255, 255, 255, 0.72)" }}>
              Every agent edit opens cleanly in Bezelcut&apos;s window with full timeline &amp; one-step Undo.
            </div>
          </div>
        </div>
      </div>
    </div>
  </AbsoluteFill>
);

/** Slide 5: Fast. Private. $49 Once. (1270x760) */
export const PHSlide5Pricing: React.FC = () => (
  <AbsoluteFill
    style={{
      backgroundColor: colors.white,
      backgroundImage:
        "radial-gradient(800px 460px at 50% 0%, rgba(59, 63, 216, 0.09), transparent 70%)",
      padding: "48px 58px",
      display: "flex",
      flexDirection: "column",
      justifyContent: "space-between",
      fontFamily: bodyFont,
      color: colors.ink,
    }}
  >
    <BrandHeader badge="macOS 14+ · Apple Silicon" />

    <div style={{ textAlign: "center", marginTop: 18 }}>
      <div
        style={{
          fontFamily: displayFont,
          fontSize: 56,
          fontWeight: 700,
          letterSpacing: "-0.035em",
          lineHeight: 1.06,
        }}
      >
        Free to use. <span style={{ color: colors.blue }}>$49 once</span> to remove the mark.
      </div>
      <div style={{ fontSize: 21, color: colors.slate, marginTop: 14 }}>
        Every feature works without paying or signing up. No subscription, no cloud, no catch.
      </div>
    </div>

    {/* Three big measured stat cards */}
    <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr 1fr", gap: 22, marginTop: 26 }}>
      {[
        {
          num: "0",
          title: "files uploaded",
          desc: "Recordings, captions, blur detection and exports stay on your Mac. No account or analytics.",
          accent: false,
        },
        {
          num: "3.4 s",
          title: "for a 12.5 s 1080p60 demo",
          desc: "Custom Rust + Metal engine on Apple silicon. Measured on an M4 Pro. Up to 4K 60 fps.",
          accent: false,
        },
        {
          num: "$49",
          title: "paid once · up to 3 Macs",
          desc: "Removes the small corner mark. Commercial & client work, all 1.x updates, 15-day refund.",
          accent: true,
        },
      ].map((card) => (
        <div
          key={card.title}
          style={{
            padding: "30px 28px",
            borderRadius: 22,
            backgroundColor: card.accent ? colors.ink : colors.surface,
            border: card.accent ? "1px solid rgba(255, 176, 46, 0.35)" : `1px solid ${colors.rule}`,
            color: card.accent ? colors.white : colors.ink,
            display: "flex",
            flexDirection: "column",
            gap: 10,
          }}
        >
          <div
            style={{
              fontFamily: displayFont,
              fontSize: 58,
              fontWeight: 700,
              letterSpacing: "-0.04em",
              lineHeight: 1,
              color: card.accent ? colors.amber : colors.blue,
            }}
          >
            {card.num}
          </div>
          <div
            style={{
              fontFamily: displayFont,
              fontSize: 21,
              fontWeight: 600,
              letterSpacing: "-0.02em",
              marginTop: 4,
            }}
          >
            {card.title}
          </div>
          <div
            style={{
              fontSize: 15.5,
              lineHeight: 1.48,
              color: card.accent ? "rgba(255, 255, 255, 0.76)" : colors.slate,
            }}
          >
            {card.desc}
          </div>
        </div>
      ))}
    </div>

    {/* Bottom PH launch offer bar */}
    <div
      style={{
        display: "flex",
        alignItems: "center",
        justifyContent: "space-between",
        padding: "20px 26px",
        borderRadius: 18,
        backgroundColor: "#FFF4DE",
        border: "1px solid rgba(255, 176, 46, 0.55)",
        marginTop: 24,
      }}
    >
      <div style={{ display: "flex", alignItems: "center", gap: 14 }}>
        <Img src={staticFile("icon.png")} style={{ width: 42, height: 42, borderRadius: 10 }} />
        <div>
          <div style={{ fontFamily: displayFont, fontSize: 20, fontWeight: 700, color: colors.ink }}>
            Product Hunt Launch Week: 25% off ($36.75 once)
          </div>
          <div style={{ fontSize: 15, color: colors.slate }}>
            Download free at <strong style={{ color: colors.ink }}>bezelcut.com</strong> — enter code at checkout
          </div>
        </div>
      </div>
      <div
        style={{
          padding: "10px 18px",
          borderRadius: 10,
          backgroundColor: colors.ink,
          color: colors.amber,
          fontFamily: monoFont,
          fontSize: 17,
          fontWeight: 600,
          letterSpacing: "0.06em",
        }}
      >
        PRODUCTHUNT
      </div>
    </div>
  </AbsoluteFill>
);

/** Animated 240x240 Product Hunt thumbnail (seamless 2s loop @ 20fps = 40 frames) */
export const PHThumbnail: React.FC = () => {
  const frame = useCurrentFrame();
  const angle = interpolate(frame, [0, 40], [0, 360]);
  const pulse = 1 + 0.025 * Math.sin((frame / 40) * Math.PI * 2);

  return (
    <AbsoluteFill
      style={{
        backgroundColor: colors.ink,
        alignItems: "center",
        justifyContent: "center",
        overflow: "hidden",
      }}
    >
      {/* Subtle rotating amber-indigo ambient sweep */}
      <div
        style={{
          position: "absolute",
          width: 300,
          height: 300,
          borderRadius: "50%",
          background:
            "conic-gradient(from 0deg, rgba(255,176,46,0.42), rgba(59,63,216,0.35), rgba(12,13,36,0), rgba(255,176,46,0.42))",
          transform: `rotate(${angle}deg)`,
          filter: "blur(24px)",
        }}
      />
      <Img
        src={staticFile("icon.png")}
        // The icon file carries its own margin and shadow: 244 px puts its body at 196 px.
        style={{
          width: 244,
          height: 244,
          transform: `scale(${pulse})`,
        }}
      />
    </AbsoluteFill>
  );
};
