import React from "react";
import { AbsoluteFill, staticFile } from "remotion";
import { Video } from "@remotion/media";
import { ClipCard, Lines, headline, paper } from "../theme";

export const FeatureTaps: React.FC = () => (
  <AbsoluteFill
    style={{
      backgroundColor: paper,
      flexDirection: "row",
      alignItems: "center",
      justifyContent: "space-between",
      padding: "0 130px 0 170px",
    }}
  >
    <Lines
      delay={24}
      style={{ ...headline, fontSize: 92 }}
      lines={[
        "It follows every tap,",
        <>
          and <i>zooms in</i> for you.
        </>,
      ]}
    />
    <ClipCard width={820} height={820} delay={6}>
      <Video
        name="Taps clip"
        src={staticFile("taps.mp4")}
        muted
        style={{ width: "100%", height: "100%", objectFit: "cover" }}
      />
    </ClipCard>
  </AbsoluteFill>
);
