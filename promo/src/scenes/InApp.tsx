import React from "react";
import {
  AbsoluteFill,
  Easing,
  Img,
  Sequence,
  interpolate,
  staticFile,
  useCurrentFrame,
} from "remotion";
import { Video } from "@remotion/media";
import { ease, headline, paper, useEnter } from "../theme";
import { RAW, rawStyle } from "./Before";

// The real Orbito window (captured from the running app at 2x), 1440 x 900 points, with the phone
// clips Orbito rendered playing in its canvas. Everything inside it is placed in window points.
const W = 1440;
const H = 900;
const STAGE = { left: 320, top: 214, width: 1280 };
const K = STAGE.width / W;
const CANVAS = { left: 20, top: 72, width: 1098.5, height: 618 };
const SHEET = { left: 480.5, top: 89.5, width: 479, height: 719 };

// Frames within the scene. It starts at 9.0 s, where the piano's opening tune comes round again,
// and each of these lands on a note of the recording: the drop at 10.72 s, the pick at 13.38 s,
// Export as the middle section begins (18.04 s), the export itself on its high point (20.84 s)
// and done as that eases (22.98 s). The window then grows through the pause before the tune
// returns. audio/build.sh places its sounds by the same times.
export const BEFORE_FRAMES = 266;
export const DROP = 103;
export const PICK = 263;
export const OPEN_EXPORT = 542;
export const START_EXPORT = 710;
export const DONE = 839;
export const FILL = 958;
const FILL_FRAMES = 108;

const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;
const glide = Easing.inOut(Easing.cubic);

const Caption: React.FC<{
  from: number;
  to: number;
  children: React.ReactNode;
}> = ({ from, to, children }) => {
  const frame = useCurrentFrame();
  const p =
    interpolate(frame, [from, from + 30], [0, 1], { ...clamp, easing: ease }) -
    interpolate(frame, [to - 20, to], [0, 1], clamp);
  return (
    <div
      style={{
        ...headline,
        position: "absolute",
        top: 84,
        left: 0,
        right: 0,
        textAlign: "center",
        fontSize: 68,
        opacity: p,
        translate: `0px ${(1 - Math.min(1, p * 2)) * 14}px`,
      }}
    >
      {children}
    </div>
  );
};

const ClickRing: React.FC<{ at: number; x: number; y: number }> = ({
  at,
  x,
  y,
}) => {
  const frame = useCurrentFrame();
  const p = interpolate(frame, [at, at + 26], [0, 1], clamp);
  if (p <= 0 || p >= 1) return null;
  const size = 20 + 50 * p;
  return (
    <div
      style={{
        position: "absolute",
        left: x - size / 2,
        top: y - size / 2,
        width: size,
        height: size,
        borderRadius: size,
        border: "3px solid rgba(27,26,23,0.5)",
        opacity: 1 - p,
      }}
    />
  );
};

export const InApp: React.FC = () => {
  const frame = useCurrentFrame();
  const enter = useEnter(0, 56);
  const fadeIn = (at: number, length = 14) =>
    interpolate(frame, [at, at + length], [0, 1], clamp);
  const ramp = (from: number, to: number) =>
    interpolate(frame, [from, to], [0, 1], { ...clamp, easing: glide });

  // The recording from the scene before flies into the window's drop area.
  const fly = ramp(16, DROP);
  const target = { x: STAGE.left + 720 * K, y: STAGE.top + 410 * K };
  const flyX = fly * (target.x - (RAW.left + RAW.width / 2));
  const flyY =
    fly * (target.y - (RAW.top + RAW.height / 2)) -
    Math.sin(fly * Math.PI) * 60;

  // Pointer path, in window points: the Showcase template, the Export button, the sheet's Export.
  const times = [195, 251, 480, 534, 640, 700, 730, 790];
  const cx = interpolate(
    frame,
    times,
    [760, 109, 109, 1382, 1382, 907, 907, 1010],
    { ...clamp, easing: glide },
  );
  const cy = interpolate(frame, times, [960, 815, 815, 30, 30, 779, 779, 880], {
    ...clamp,
    easing: glide,
  });
  const pointer = fadeIn(195) - fadeIn(750, 30);

  // The camera inside the window: four moves, each from its own corner or centre. Every move is
  // back at full view before the next begins, so the change of centre never shows.
  const moves = [
    {
      until: 395,
      origin: "0% 100%",
      amount: 0.3,
      on: ramp(195, 247) - ramp(330, 390),
    }, // the templates
    {
      until: 545,
      origin: "0% 26.8%",
      amount: 0.275,
      on: ramp(400, 456) - ramp(486, 538),
    }, // the canvas alone: toolbar and thumbnails out of frame
    {
      until: 800,
      origin: "50% 50%",
      amount: 0.2,
      on: ramp(556, 650) - ramp(722, 780),
    }, // the formats
    {
      until: Infinity,
      origin: "100% 0%",
      amount: 0.34,
      on: ramp(DONE + 10, DONE + 54) - ramp(FILL - 12, FILL + 20),
    },
  ];
  const move = moves.find((m) => frame < m.until) ?? moves[moves.length - 1];
  const zoom = 1 + move.amount * move.on;

  // The ending: the finished popover is put away and the window grows until its canvas is the
  // whole picture.
  const dismiss = fadeIn(FILL - 26, 16);
  const fill = ramp(FILL, FILL + FILL_FRAMES);
  const canvasCentre = {
    x: (CANVAS.left + CANVAS.width / 2) * K,
    y: (CANVAS.top + CANVAS.height / 2) * K,
  };
  const fillScale = 1 + fill * (1920 / (CANVAS.width * K) - 1);

  const sheet = fadeIn(OPEN_EXPORT + 2) - fadeIn(START_EXPORT + 2, 12);
  const full: React.CSSProperties = {
    position: "absolute",
    left: 0,
    top: 0,
    width: W,
    height: H,
  };
  const wide: React.CSSProperties = { ...full, width: 1460 };
  const canvas: React.CSSProperties = {
    position: "absolute",
    ...CANVAS,
    objectFit: "cover",
    borderRadius: 5,
  };

  return (
    <AbsoluteFill style={{ backgroundColor: paper }}>
      <Caption from={20} to={190}>
        Drop it into Orbito.
      </Caption>
      <Caption from={200} to={394}>
        Pick a template.
      </Caption>
      <Caption from={402} to={516}>
        The motion is done for you.
      </Caption>
      <Caption from={524} to={DONE + 4}>
        Export for wherever it’s going.
      </Caption>
      <Caption from={DONE + 8} to={FILL + 10}>
        Done in seconds.
      </Caption>

      <div
        style={{
          position: "absolute",
          left: STAGE.left,
          top: STAGE.top,
          width: STAGE.width,
          height: H * K,
          borderRadius: 20 * (1 - fill),
          overflow: "hidden",
          boxShadow:
            "0 50px 90px rgba(70,52,20,0.20), 0 0 0 1px rgba(27,26,23,0.10)",
          opacity: enter,
          translate: `${fill * (960 - STAGE.left - canvasCentre.x)}px ${(1 - enter) * 50 + fill * (540 - STAGE.top - canvasCentre.y)}px`,
          scale: fillScale,
          transformOrigin: `${canvasCentre.x}px ${canvasCentre.y}px`,
          backgroundColor: "#1f1f1f",
        }}
      >
        <div style={{ width: W, height: H, scale: K, transformOrigin: "0 0" }}>
          <div
            style={{
              width: W,
              height: H,
              position: "relative",
              scale: zoom,
              transformOrigin: move.origin,
            }}
          >
            <Img
              name="Empty window"
              src={staticFile("ui-empty.png")}
              style={full}
            />
            {/* The empty window lists recently opened files; keep those out of the video. */}
            <div
              style={{
                position: "absolute",
                left: 500,
                top: 536,
                width: 440,
                height: 190,
                backgroundColor: "#212121",
              }}
            />
            <Img
              name="Loaded window"
              src={staticFile("ui-loaded.png")}
              style={{ ...full, opacity: fadeIn(DROP) }}
            />
            {/* Three captures of the export under way: only the bar in the toolbar differs. */}
            <Img
              name="Exporting, start"
              src={staticFile("ui-progress1.png")}
              style={{ ...full, opacity: fadeIn(START_EXPORT, 4) }}
            />
            <Img
              name="Exporting, middle"
              src={staticFile("ui-progress2.png")}
              style={{ ...full, opacity: fadeIn(START_EXPORT + 44, 8) }}
            />
            <Img
              name="Exporting, end"
              src={staticFile("ui-progress3.png")}
              style={{ ...full, opacity: fadeIn(START_EXPORT + 88, 8) }}
            />
            {/* This capture is 20 points wider: the finished popover overhangs the window. */}
            <Img
              name="Exported window"
              src={staticFile("ui-done.png")}
              style={{ ...wide, opacity: fadeIn(DONE, 10) }}
            />
            <Img
              name="Popover put away"
              src={staticFile("ui-loaded.png")}
              style={{ ...full, opacity: dismiss }}
            />

            <Sequence from={DROP} layout="none">
              <Video
                name="Canvas, first look"
                src={staticFile("canvasA.mp4")}
                muted
                style={{ ...canvas, opacity: fadeIn(DROP) }}
              />
            </Sequence>
            <Sequence from={PICK} layout="none">
              <Video
                name="Canvas, template"
                src={staticFile("canvasB.mp4")}
                muted
                style={{ ...canvas, opacity: fadeIn(PICK, 20) }}
              />
            </Sequence>
            <div
              style={{
                position: "absolute",
                left: 19,
                top: 761,
                width: 180,
                height: 103,
                borderRadius: 10,
                border: "3px solid #E5343C",
                opacity: fadeIn(PICK, 8),
              }}
            />
            {/* The popover again, above the canvas clip it overlaps. */}
            <Img
              name="Exported popover"
              src={staticFile("ui-done.png")}
              style={{
                ...wide,
                opacity: fadeIn(DONE, 10) - dismiss,
                clipPath: "inset(52px 12px 524px 1104px round 26px)",
              }}
            />

            {/* The export sheet: the window dims as it does in the app (measured from the capture)
                and only the sheet itself is taken from it, so the canvas keeps playing behind. */}
            <div
              style={{
                ...full,
                backgroundColor: "rgba(170,170,170,0.6)",
                opacity: sheet,
              }}
            />
            <div
              style={{
                position: "absolute",
                ...SHEET,
                borderRadius: 16,
                overflow: "hidden",
                boxShadow:
                  "0 30px 80px rgba(0,0,0,0.30), 0 0 0 0.5px rgba(0,0,0,0.18)",
                opacity: sheet,
                scale: 0.97 + 0.03 * sheet,
                transformOrigin: "50% 0%",
              }}
            >
              <Img
                name="Export sheet"
                src={staticFile("ui-sheet.png")}
                style={{ ...full, left: -SHEET.left, top: -SHEET.top }}
              />
            </div>

            <ClickRing at={PICK} x={109} y={815} />
            <ClickRing at={OPEN_EXPORT} x={1382} y={30} />
            <ClickRing at={START_EXPORT} x={907} y={779} />

            <svg
              width={30}
              height={36}
              viewBox="0 0 30 36"
              style={{
                position: "absolute",
                left: cx - 3,
                top: cy - 2,
                opacity: pointer,
              }}
            >
              <path
                d="M4 3 L4 27 L10.5 21.5 L15 31.5 L19 29.7 L14.6 20 L23 20 Z"
                fill="#111"
                stroke="white"
                strokeWidth={2}
                strokeLinejoin="round"
              />
            </svg>
          </div>
        </div>
      </div>

      <Video
        name="Raw recording, flying in"
        src={staticFile("raw.mp4")}
        trimBefore={BEFORE_FRAMES}
        muted
        style={{
          ...rawStyle,
          translate: `${flyX}px ${flyY}px`,
          scale: 1 - 0.74 * fly,
          rotate: `${Math.sin(fly * Math.PI) * -7}deg`,
          opacity: 1 - fadeIn(DROP - 4, 12),
          boxShadow: `0 ${30 * fly}px ${70 * fly}px rgba(0,0,0,${0.35 * fly}), 0 0 0 1px rgba(27,26,23,0.14)`,
        }}
      />
    </AbsoluteFill>
  );
};
