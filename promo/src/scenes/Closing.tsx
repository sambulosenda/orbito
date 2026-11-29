import React from "react";
import {
  AbsoluteFill,
  Img,
  interpolate,
  staticFile,
  useCurrentFrame,
} from "remotion";
import {
  Drift,
  Orbit,
  Words,
  headline,
  muted,
  paper,
  sans,
  useEnter,
} from "../theme";

export const Closing: React.FC = () => {
  const frame = useCurrentFrame();
  const icon = useEnter(64, 70);
  const sub = useEnter(150, 50);
  // The pen draws one last orbit, and the icon (whose own ring it is) resolves out of it.
  const ring = interpolate(frame, [84, 130], [1, 0], {
    extrapolateLeft: "clamp",
    extrapolateRight: "clamp",
  });
  return (
    <AbsoluteFill style={{ backgroundColor: paper }}>
      <Drift frames={382}>
        <AbsoluteFill
          style={{ alignItems: "center", justifyContent: "center" }}
        >
          <div style={{ position: "relative", width: 250, height: 250 }}>
            <div style={{ opacity: ring }}>
              <Orbit
                width={330}
                height={190}
                delay={10}
                duration={70}
                style={{ left: -40, top: 40, rotate: "-14deg" }}
              />
            </div>
            <Img
              name="App icon"
              src={staticFile("icon.png")}
              style={{
                position: "absolute",
                width: 250,
                height: 250,
                opacity: icon,
                scale: 0.86 + 0.14 * icon,
                filter: `blur(${(1 - icon) * 14}px)`,
              }}
            />
          </div>
          <Words
            text="Orbito"
            delay={104}
            style={{ ...headline, fontSize: 150, marginTop: 26 }}
          />
          <div
            style={{
              fontFamily: sans,
              fontSize: 40,
              color: muted,
              marginTop: 20,
              opacity: sub,
              translate: `0px ${(1 - sub) * 18}px`,
            }}
          >
            Turn a screen recording into a demo.
          </div>
        </AbsoluteFill>
      </Drift>
    </AbsoluteFill>
  );
};
