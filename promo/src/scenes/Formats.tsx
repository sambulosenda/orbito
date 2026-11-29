import React from "react";
import { AbsoluteFill, staticFile } from "remotion";
import { Video } from "@remotion/media";
import { ClipCard, Words, headline, muted, paper, sans, useEnter } from "../theme";

const Tile: React.FC<{
  clip: string;
  label: string;
  width: number;
  height: number;
  delay: number;
}> = ({ clip, label, width, height, delay }) => {
  const p = useEnter(delay + 20, 40);
  return (
    <div>
      <ClipCard width={width} height={height} delay={delay} style={{ borderRadius: 28 }}>
        <Video
          name={label}
          src={staticFile(clip)}
          muted
          style={{ width: "100%", height: "100%", objectFit: "cover" }}
        />
      </ClipCard>
      <div
        style={{
          fontFamily: sans,
          fontSize: 28,
          color: muted,
          marginTop: 22,
          textAlign: "center",
          opacity: p,
        }}
      >
        {label}
      </div>
    </div>
  );
};

const Sub: React.FC = () => {
  const p = useEnter(70, 48);
  return (
    <div style={{ fontFamily: sans, fontSize: 36, color: muted, margin: "22px 0 54px", opacity: p }}>
      Up to 4K at 60 frames a second, rendered on your Mac.
    </div>
  );
};

export const Formats: React.FC = () => (
  <AbsoluteFill
    style={{
      backgroundColor: paper,
      alignItems: "center",
      justifyContent: "center",
    }}
  >
    <Words
      text="One recording. _*Every*_ format."
      delay={10}
      stagger={9}
      style={{ ...headline, fontSize: 96 }}
    />
    <Sub />
    <div style={{ display: "flex", alignItems: "flex-end", gap: 56 }}>
      <Tile clip="f169.mp4" label="16:9" width={800} height={450} delay={40} />
      <Tile clip="f11.mp4" label="1:1" width={450} height={450} delay={52} />
      <Tile clip="f916.mp4" label="9:16" width={286} height={508} delay={64} />
    </div>
  </AbsoluteFill>
);
