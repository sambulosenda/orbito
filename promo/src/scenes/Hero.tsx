import React from "react";
import { AbsoluteFill, Easing, interpolate, staticFile, useCurrentFrame } from "remotion";
import { Video } from "@remotion/media";
import { Words, headline, sans, useEnter } from "../theme";

const cream = "#FFF6E6";

// The one scene in full colour: the app's canvas has just grown to fill the picture.
export const Hero: React.FC = () => {
  const frame = useCurrentFrame();
  const sub = useEnter(120, 48);
  return (
    <AbsoluteFill style={{ backgroundColor: "#D98A3A" }}>
      {/* The clip starts past the phone's entrance and at full size, so it meets the app's canvas
          (the same phone, centred) in the dissolve; it then grows from the left edge, which moves
          the phone right of centre and makes room for the words. */}
      <Video
        name="Hero clip"
        src={staticFile("hero.mp4")}
        trimBefore={72}
        muted
        style={{
          position: "absolute",
          width: 1920,
          height: 1080,
          scale:
            interpolate(frame, [10, 100], [1, 1.1], {
              extrapolateLeft: "clamp",
              extrapolateRight: "clamp",
              easing: Easing.inOut(Easing.cubic),
            }) +
            0.02 * (frame / 283),
          transformOrigin: "0% 50%",
        }}
      />
      <AbsoluteFill style={{ justifyContent: "center", paddingLeft: 150 }}>
        <Words
          text={"A demo\nthat _*moves.*_"}
          delay={56}
          stagger={12}
          stroke={cream}
          style={{ ...headline, fontSize: 132, color: cream, textShadow: "0 2px 30px rgba(90,40,0,0.25)" }}
        />
        <div
          style={{
            fontFamily: sans,
            fontSize: 38,
            lineHeight: 1.4,
            color: cream,
            marginTop: 40,
            opacity: sub * 0.86,
            translate: `0px ${(1 - sub) * 18}px`,
          }}
        >
          A phone in 3D, lit and
          <br />
          in motion, around your app.
        </div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
