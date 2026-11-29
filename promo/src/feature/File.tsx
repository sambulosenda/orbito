import React from "react";
import { AbsoluteFill, Easing, interpolate, staticFile, useCurrentFrame } from "remotion";
import { Video } from "@remotion/media";
import { Drift, ease, muted, paper, sans, useEnter } from "../theme";
import { Pointer, clamp, settle, track } from "./kit";

export const FILE_FRAMES = 266;
const SIZE = { width: 331, height: 720 };

// The raw screen recording as a file on the desk. Nothing is said about it: the pointer picks it
// up and carries it off to the right, and the next scene catches it coming into Orbito's window.
export const FileScene: React.FC = () => {
  const frame = useCurrentFrame();
  const p = useEnter(10, 54);
  const lift = interpolate(frame, [208, 224], [0, 1], { ...clamp, easing: ease });
  const carry = interpolate(frame, [222, FILE_FRAMES], [0, 1], {
    ...clamp,
    easing: Easing.in(Easing.cubic),
  });
  const x = 960 + carry * 560;
  const y = 478 + carry * 120;
  const [px, py] =
    frame < 208
      ? track(frame, [{ from: 104, to: 168, a: [1660, 1170], b: [996, 590], easing: settle }])
      : [x + 36, y + 112];
  return (
    <AbsoluteFill style={{ backgroundColor: paper }}>
      <Drift frames={FILE_FRAMES} amount={0.025}>
        <Video
          name="Raw recording"
          src={staticFile("raw.mp4")}
          muted
          style={{
            position: "absolute",
            left: x - SIZE.width / 2,
            top: y - SIZE.height / 2,
            ...SIZE,
            borderRadius: 14,
            opacity: p,
            translate: `0px ${(1 - p) * 30}px`,
            scale: 1 - 0.06 * lift,
            rotate: `${-5 * lift}deg`,
            boxShadow: `0 ${34 * lift}px ${80 * lift}px rgba(60,42,12,${0.3 * lift}), 0 0 0 1px rgba(27,26,23,0.14)`,
          }}
        />
        <div
          style={{
            position: "absolute",
            left: 660,
            width: 600,
            top: 478 + SIZE.height / 2 + 20,
            fontFamily: sans,
            fontSize: 24,
            color: muted,
            textAlign: "center",
            opacity: p * (1 - lift),
          }}
        >
          Screen Recording.mov
        </div>
        <Pointer x={px} y={py} height={62} opacity={frame >= 104 ? 1 : 0} clicks={[212]} />
      </Drift>
    </AbsoluteFill>
  );
};
