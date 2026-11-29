import React from "react";
import {
  AbsoluteFill,
  spring,
  useCurrentFrame,
  useVideoConfig,
} from "remotion";
import { Drift, Words, accent, headline, paper } from "../theme";

export const Opening: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  // The full stop is the dot from the icon: it drops in last and settles with a small bounce.
  const drop = spring({
    frame: frame - 96,
    fps,
    config: { damping: 9, stiffness: 140, mass: 0.7 },
  });
  return (
    <AbsoluteFill style={{ backgroundColor: paper }}>
      <Drift frames={298}>
        <AbsoluteFill
          style={{ justifyContent: "center", alignItems: "center" }}
        >
          <div
            style={{
              ...headline,
              fontSize: 124,
              display: "flex",
              alignItems: "baseline",
            }}
          >
            <Words text="You made something good" delay={24} stagger={10} />
            <div
              style={{
                width: 22,
                height: 22,
                borderRadius: 11,
                backgroundColor: accent,
                marginLeft: -22,
                opacity: frame < 96 ? 0 : 1,
                translate: `0px ${(1 - drop) * -90}px`,
              }}
            />
          </div>
        </AbsoluteFill>
      </Drift>
    </AbsoluteFill>
  );
};
