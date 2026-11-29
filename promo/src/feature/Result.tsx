import React from "react";
import { AbsoluteFill, Easing, interpolate, staticFile, useCurrentFrame } from "remotion";
import { Video } from "@remotion/media";
import { Words, headline } from "../theme";
import { DEMO_FRAMES, DONE } from "./Demo";

export const RESULT_FRAMES = 259;
const cream = "#FFF6E6";

// The exported video, now the whole picture. It carries straight on from the popover's preview
// at the end of the app scene (same clip, next frame), then grows from the left edge, which
// moves the phone right of centre and makes room for the one line said about it.
export const Result: React.FC = () => {
  const frame = useCurrentFrame();
  return (
    <AbsoluteFill style={{ backgroundColor: "#D98A3A" }}>
      <Video
        name="Exported video"
        src={staticFile("result.mp4")}
        trimBefore={DEMO_FRAMES - DONE}
        muted
        style={{
          position: "absolute",
          width: 1920,
          height: 1080,
          scale:
            interpolate(frame, [14, 112], [1, 1.1], {
              extrapolateLeft: "clamp",
              extrapolateRight: "clamp",
              easing: Easing.inOut(Easing.cubic),
            }) +
            0.02 * (frame / RESULT_FRAMES),
          transformOrigin: "0% 50%",
        }}
      />
      <AbsoluteFill style={{ justifyContent: "center", paddingLeft: 150 }}>
        <Words
          text={"A demo\nthat _*moves.*_"}
          delay={58}
          stagger={12}
          stroke={cream}
          style={{
            ...headline,
            fontSize: 132,
            color: cream,
            textShadow: "0 2px 30px rgba(90,40,0,0.25)",
          }}
        />
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
