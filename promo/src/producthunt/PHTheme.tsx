import React from "react";
import { staticFile } from "remotion";
import { loadFont } from "@remotion/fonts";

export const displayFont = "Instrument Sans PH";
export const bodyFont = "DM Sans PH";
export const monoFont = "JetBrains Mono PH";

loadFont({
  family: displayFont,
  url: staticFile("ph/fonts/instrument-sans.woff2"),
  weight: "500 700",
  style: "normal",
});

loadFont({
  family: bodyFont,
  url: staticFile("ph/fonts/dm-sans.woff2"),
  weight: "400 700",
  style: "normal",
});

loadFont({
  family: monoFont,
  url: staticFile("ph/fonts/jetbrains-mono.woff2"),
  weight: "400 500",
  style: "normal",
});

export const colors = {
  blue: "#3B3FD8",
  amber: "#FFB02E",
  ink: "#0C0D24",
  slate: "#5A5B72",
  surface: "#F4F4F8",
  white: "#FFFFFF",
  rule: "#E3E3EC",
  term: "#151633",
  termBorder: "rgba(255, 255, 255, 0.12)",
};

export const BrandHeader: React.FC<{ dark?: boolean; badge?: string }> = ({
  dark = false,
  badge,
}) => (
  <div
    style={{
      display: "flex",
      alignItems: "center",
      justifyContent: "space-between",
      width: "100%",
    }}
  >
    <div style={{ display: "flex", alignItems: "center", gap: 12 }}>
      <img
        src={staticFile("icon.png")}
        style={{ width: 36, height: 36, borderRadius: 9 }}
      />
      <span
        style={{
          fontFamily: displayFont,
          fontSize: 22,
          fontWeight: 600,
          letterSpacing: "-0.02em",
          color: dark ? colors.white : colors.ink,
        }}
      >
        Bezelcut
      </span>
    </div>
    {badge ? (
      <div
        style={{
          padding: "7px 14px",
          borderRadius: 999,
          backgroundColor: dark ? "rgba(255, 176, 46, 0.14)" : "#ECECFE",
          border: dark
            ? "1px solid rgba(255, 176, 46, 0.35)"
            : "1px solid rgba(59, 63, 216, 0.18)",
          fontFamily: bodyFont,
          fontSize: 14,
          fontWeight: 600,
          color: dark ? colors.amber : colors.blue,
          letterSpacing: "-0.01em",
        }}
      >
        {badge}
      </div>
    ) : null}
  </div>
);
