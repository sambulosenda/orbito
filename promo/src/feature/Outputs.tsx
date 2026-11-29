import React from "react";
import { AbsoluteFill, Sequence, interpolate, staticFile, useCurrentFrame } from "remotion";
import { Video } from "@remotion/media";
import { ClipCard, ink, muted, paper, sans, useEnter } from "../theme";
import { clamp, glide } from "./kit";

export const OUTPUTS_FRAMES = 552;
// 36.0 s, where the tune's last phrase begins: the picture steps back into a row of files.
const STEP_BACK = 280;

// Three of the formats listed in the app's export sheet, under the names it gives them.
const tiles = [
  { left: 158, top: 304, width: 800, height: 450, name: "YouTube 4K", spec: "16:9 · 3840×2160" },
  { left: 1014, top: 246, width: 406, height: 508, name: "Instagram Feed", spec: "4:5 · 1080×1350", clip: "o45.mp4" },
  { left: 1476, top: 246, width: 286, height: 508, name: "Reels & TikTok", spec: "9:16 · 1080×1920", clip: "o916.mp4" },
];

const Label: React.FC<{ index: number }> = ({ index }) => {
  const t = tiles[index];
  const p = useEnter(STEP_BACK + 72 + index * 10, 44);
  return (
    <div
      style={{
        position: "absolute",
        left: t.left - 40,
        width: t.width + 80,
        top: 754 + 22,
        textAlign: "center",
        fontFamily: sans,
        opacity: p,
        translate: `0px ${(1 - p) * 10}px`,
      }}
    >
      <div style={{ fontSize: 27, fontWeight: 500, color: ink }}>{t.name}</div>
      <div style={{ fontSize: 22, color: muted, marginTop: 6 }}>{t.spec}</div>
    </div>
  );
};

// A closer look at the exported video, which follows each tap and zooms in on it. Then it steps
// back to become one of three files: the same recording in the shapes the export sheet offered.
export const Outputs: React.FC = () => {
  const frame = useCurrentFrame();
  const p = interpolate(frame, [STEP_BACK, STEP_BACK + 62], [0, 1], { ...clamp, easing: glide });
  const first = tiles[0];
  const scale = 1 - p * (1 - first.width / 1920);
  return (
    <AbsoluteFill style={{ backgroundColor: paper }}>
      {tiles.slice(1).map((t, i) => (
        <div key={t.name} style={{ position: "absolute", left: t.left, top: t.top }}>
          <ClipCard width={t.width} height={t.height} delay={STEP_BACK + 40 + i * 12} style={{ borderRadius: 28 }}>
            <Sequence from={STEP_BACK + 40 + i * 12} layout="none">
              <Video
                name={t.name}
                src={staticFile(t.clip!)}
                muted
                style={{ width: "100%", height: "100%", objectFit: "cover" }}
              />
            </Sequence>
          </ClipCard>
        </div>
      ))}
      {/* Laid out at full size and scaled, so the clip is as sharp full-frame as it is small. */}
      <div
        style={{
          position: "absolute",
          left: 0,
          top: 0,
          width: 1920,
          height: 1080,
          overflow: "hidden",
          borderRadius: (28 * p) / scale,
          transformOrigin: "0 0",
          translate: `${first.left * p}px ${first.top * p}px`,
          scale,
        }}
      >
        <Video
          name="Following the taps"
          src={staticFile("tapzoom.mp4")}
          muted
          style={{ width: 1920, height: 1080 }}
        />
      </div>
      {tiles.map((t, i) => (
        <Label key={t.name} index={i} />
      ))}
    </AbsoluteFill>
  );
};
