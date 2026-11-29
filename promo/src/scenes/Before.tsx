import React from "react";
import { AbsoluteFill, interpolate, staticFile, useCurrentFrame } from "remotion";
import { Video } from "@remotion/media";
import { Lines, Underline, headline, muted, paper, sans, useEnter } from "../theme";

// Where the raw recording sits. The next scene picks it up from exactly here.
export const RAW = { left: 210, top: 136, width: 350, height: 761 };
export const rawStyle: React.CSSProperties = {
  position: "absolute",
  ...RAW,
  borderRadius: 14,
  boxShadow: "0 0 0 1px rgba(27,26,23,0.14)",
};

export const Before: React.FC = () => {
  const frame = useCurrentFrame();
  const p = useEnter(10, 54);
  const leave = interpolate(frame, [226, 260], [1, 0], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });
  return (
    <AbsoluteFill style={{ backgroundColor: paper }}>
      <Video
        name="Raw recording"
        src={staticFile("raw.mp4")}
        muted
        style={{ ...rawStyle, opacity: p, translate: `0px ${(1 - p) * 30}px` }}
      />
      <div
        style={{
          position: "absolute",
          left: RAW.left,
          width: RAW.width,
          top: RAW.top + RAW.height + 18,
          fontFamily: sans,
          fontSize: 24,
          color: muted,
          textAlign: "center",
          opacity: p * leave,
        }}
      >
        Screen Recording.mov
      </div>
      <AbsoluteFill style={{ justifyContent: "center", paddingLeft: 710, opacity: leave }}>
        <Lines
          delay={40}
          style={{ ...headline, fontSize: 96 }}
          lines={[
            "A raw screen recording",
            <>
              doesn’t{" "}
              <span style={{ position: "relative", fontStyle: "italic", display: "inline-block" }}>
                show
                <Underline delay={110} />
              </span>{" "}
              it.
            </>,
          ]}
        />
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
