import React from "react";
import {
  AbsoluteFill,
  Img,
  Sequence,
  interpolate,
  staticFile,
  useCurrentFrame,
} from "remotion";
import { Video } from "@remotion/media";
import { ease, paper } from "../theme";
import { FILE_FRAMES } from "./File";
import { ClickRing, Pointer, Seg, clamp, glide, settle, shown, track } from "./kit";

// The real Orbito window (captured from the running app at 2x), 1440 x 900 points. Nothing is
// said over it: a camera goes from one part of the window to the next, close enough to read,
// and the window's own words carry the story. Everything below is placed in window points.
const W = 1440;
const H = 900;
const CANVAS = { left: 20, top: 72, width: 1098.5, height: 618 };
const SHEET = { left: 480.5, top: 89.5, width: 479, height: 719 };
// The picture inside the "Exported" popover (measured from the capture): the exported video
// plays in it, and the scene ends with it filling the frame.
const PREVIEW = { left: 1123, top: 81.5, width: 308 };

// Frames within the scene, which starts at 9.0 s. Each lands on a note of the piano recording:
// the drop at 10.72 s, the template at 13.38 s, Export at 18.04 s, the export itself at 20.84 s
// and done at 22.98 s. The scene ends at 27.02 s, where the tune returns.
export const DROP = 103;
export const PICK = 263;
export const OPEN_EXPORT = 542;
export const START_EXPORT = 710;
export const DONE = 839;
export const DEMO_FRAMES = 1081;

// The camera: the point of the window at the centre of the picture, and how many points wide
// the picture is. A segment that starts where the last one did not end is a cut.
const camera: Seg[] = [
  // The empty window, as the recording is carried in.
  { from: 0, to: 110, a: [720, 440, 1380], b: [720, 422, 1290], easing: settle },
  // The canvas, as the phone appears in it.
  { from: 110, to: 172, a: [720, 422, 1290], b: [566, 381, 1136], easing: glide },
  { from: 172, to: 236, a: [566, 381, 1136], b: [566, 381, 1104] },
  // The templates along the bottom of the window.
  { from: 236, to: 292, a: [385, 792, 800], b: [385, 792, 778] },
  // Back up to the canvas for what the template did.
  { from: 292, to: 356, a: [385, 792, 778], b: [566, 381, 1136], easing: glide },
  { from: 356, to: 505, a: [566, 381, 1136], b: [566, 381, 1076] },
  // The Export button, top right.
  { from: 505, to: 556, a: [1160, 150, 780], b: [1166, 147, 758] },
  // The export sheet, read from top to bottom.
  { from: 556, to: 584, a: [720, 285, 840], b: [720, 285, 834] },
  { from: 584, to: 692, a: [720, 285, 834], b: [720, 590, 800], easing: glide },
  { from: 692, to: 722, a: [720, 590, 800], b: [720, 590, 796] },
  // The phone and the progress bar together.
  { from: 722, to: 850, a: [930, 250, 1060], b: [950, 245, 1012] },
  // The "Exported" popover, and then into its picture.
  { from: 850, to: 912, a: [950, 245, 1012], b: [1277, 216, 760], easing: glide },
  { from: 912, to: 990, a: [1277, 216, 760], b: [1277, 214, 744] },
  {
    from: 990,
    to: DEMO_FRAMES - 1,
    a: [1277, 214, 744],
    b: [PREVIEW.left + PREVIEW.width / 2, PREVIEW.top + (PREVIEW.width * 9) / 32, PREVIEW.width],
    easing: glide,
  },
];

// The recording being carried in, and the pointer. The pointer leaves the frame between jobs.
const carried: Seg[] = [{ from: 0, to: 96, a: [180, 560], b: [720, 300], easing: settle }];
const pointer: Seg[] = [
  { from: 0, to: 96, a: [196, 606], b: [732, 338], easing: settle },
  { from: 108, to: 170, a: [732, 338], b: [560, 730], easing: glide },
  { from: 236, to: 257, a: [430, 652], b: [112, 818], easing: settle },
  { from: 505, to: 534, a: [1212, 238], b: [1384, 32], easing: settle },
  { from: 556, to: 590, a: [1030, 170], b: [1030, 178] },
  { from: 590, to: 698, a: [1030, 178], b: [909, 779], easing: glide },
];

export const Demo: React.FC = () => {
  const frame = useCurrentFrame();
  const fadeIn = (at: number, length = 14) => interpolate(frame, [at, at + length], [0, 1], clamp);

  const [cx, cy, cw] = track(frame, camera, 2);
  const s = 1920 / cw;

  const [fx, fy] = track(frame, carried);
  const carry = interpolate(frame, [0, 96], [0, 1], { ...clamp, easing: settle });
  const taken = interpolate(frame, [96, 112], [0, 1], clamp);
  const fileScale = (0.7 - 0.34 * carry) * (1 - 0.45 * taken);

  const [px, py] = track(frame, pointer);
  const pointerOpacity =
    shown(frame, 0, 166, 14) + shown(frame, 236, 346) + shown(frame, 505, 726, 10);

  const sheet = fadeIn(OPEN_EXPORT + 2) - fadeIn(START_EXPORT + 2, 12);
  const progress = interpolate(frame, [START_EXPORT + 4, DONE - 2], [0.1, 1], clamp);
  const press = (at: number) => interpolate(frame, [at - 2, at + 1, at + 11], [0, 1, 0], clamp);
  const pop = interpolate(frame, [DONE + 2, DONE + 20], [0, 1], { ...clamp, easing: ease });

  const full: React.CSSProperties = { position: "absolute", left: 0, top: 0, width: W, height: H };
  // The "Exported" capture is 20 points wider: the popover overhangs the window.
  const wide: React.CSSProperties = { ...full, width: 1460 };
  // The clips are laid out at their own size and scaled down, so they stay sharp close up.
  const clip: React.CSSProperties = {
    position: "absolute",
    left: 0,
    top: 0,
    width: 1920,
    height: 1080,
    transformOrigin: "0 0",
  };
  const canvasClip: React.CSSProperties = { ...clip, scale: CANVAS.width / 1920 };

  return (
    <AbsoluteFill style={{ backgroundColor: paper }}>
      <div
        style={{
          position: "absolute",
          left: 0,
          top: 0,
          width: W,
          height: H,
          transformOrigin: "0 0",
          transform: `translate(${960 - cx * s}px, ${540 - cy * s}px) scale(${s})`,
        }}
      >
        <div
          style={{
            ...full,
            borderRadius: 18,
            boxShadow: "0 36px 80px rgba(70,52,20,0.24), 0 0 0 0.5px rgba(27,26,23,0.22)",
          }}
        />
        <div style={{ ...full, borderRadius: 18, overflow: "hidden", backgroundColor: "#1f1f1f" }}>
          <Img name="Empty window" src={staticFile("ui-empty.png")} style={full} />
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
            style={{ ...full, opacity: fadeIn(DROP, 6) }}
          />
          {/* Three captures of the export under way: the time left counts down in them. */}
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
          {/* The bar itself is redrawn over theirs, so that it fills smoothly. */}
          <div
            style={{
              position: "absolute",
              left: 1099.5,
              top: 21.5,
              width: 81,
              height: 9,
              borderRadius: 4.5,
              backgroundColor: "#EEEEEE",
              overflow: "hidden",
              opacity: fadeIn(START_EXPORT + 1, 5),
            }}
          >
            <div
              style={{
                width: Math.max(9, 81 * progress),
                height: 9,
                borderRadius: 4.5,
                backgroundColor: "#E0383E",
              }}
            />
          </div>
          {/* The toolbar once the export is done. */}
          <Img
            name="Exported toolbar"
            src={staticFile("ui-done.png")}
            style={{ ...wide, opacity: fadeIn(DONE, 8), clipPath: "inset(0px 20px 848px 0px)" }}
          />

          {/* A pressed button darkens for a moment. */}
          <div
            style={{
              position: "absolute",
              left: 1333.5,
              top: 8.5,
              width: 98,
              height: 36,
              borderRadius: 18,
              backgroundColor: "rgba(0,0,0,0.18)",
              opacity: press(OPEN_EXPORT),
            }}
          />

          <div
            style={{
              position: "absolute",
              ...CANVAS,
              borderRadius: 5,
              overflow: "hidden",
              opacity: fadeIn(DROP, 6),
            }}
          >
            <Sequence from={DROP} layout="none">
              <Video name="Canvas, first look" src={staticFile("canvasA.mp4")} muted style={canvasClip} />
            </Sequence>
            <Sequence from={PICK} layout="none">
              <Video
                name="Canvas, template"
                src={staticFile("canvasB.mp4")}
                muted
                style={{ ...canvasClip, opacity: fadeIn(PICK, 5) }}
              />
            </Sequence>
          </div>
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

          {/* The export sheet: the window dims as it does in the app (measured from the capture)
              and only the sheet itself is taken from it, so the canvas keeps playing behind. */}
          <div style={{ ...full, backgroundColor: "rgba(170,170,170,0.6)", opacity: sheet }} />
          <div
            style={{
              position: "absolute",
              ...SHEET,
              borderRadius: 16,
              overflow: "hidden",
              boxShadow: "0 30px 80px rgba(0,0,0,0.30), 0 0 0 0.5px rgba(0,0,0,0.18)",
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
            {/* The sheet was captured before the template was chosen and names the earlier motion
                after the file name; that part of the line is painted out (the sheet is white). */}
            <div
              style={{
                position: "absolute",
                left: 578 - SHEET.left,
                top: 129 - SHEET.top,
                width: 70,
                height: 16,
                backgroundColor: "#ffffff",
              }}
            />
            <div
              style={{
                position: "absolute",
                left: 876 - SHEET.left,
                top: 765 - SHEET.top,
                width: 64,
                height: 24,
                borderRadius: 6,
                backgroundColor: "rgba(0,0,0,0.18)",
                opacity: press(START_EXPORT),
              }}
            />
          </div>
        </div>

        {/* The "Exported" popover, which hangs over the window's edge, with the exported video
            playing where the app shows its picture. */}
        <div
          style={{
            ...wide,
            opacity: pop,
            scale: 0.92 + 0.08 * pop,
            transformOrigin: "1277px 48px",
          }}
        >
          <div
            style={{
              position: "absolute",
              left: 1107,
              top: 57,
              width: 340.5,
              height: 316,
              borderRadius: 25,
              boxShadow: "0 18px 50px rgba(0,0,0,0.26)",
            }}
          />
          <Img
            name="Exported popover"
            src={staticFile("ui-done.png")}
            style={{ ...wide, clipPath: "inset(57px 12.5px 527px 1107px round 25px)" }}
          />
          <Img
            name="Popover arrow"
            src={staticFile("ui-done.png")}
            style={{ ...wide, clipPath: "polygon(1264px 58px, 1277.5px 46.5px, 1291px 58px)" }}
          />
          <Sequence from={DONE} layout="none">
            <Video
              name="Exported video"
              src={staticFile("result.mp4")}
              muted
              style={{
                ...clip,
                left: PREVIEW.left,
                top: PREVIEW.top,
                scale: PREVIEW.width / 1920,
              }}
            />
          </Sequence>
        </div>

        <Video
          name="Recording, carried in"
          src={staticFile("raw.mp4")}
          trimBefore={FILE_FRAMES}
          muted
          style={{
            position: "absolute",
            left: fx - 150,
            top: fy - 326,
            width: 300,
            height: 652,
            borderRadius: 14,
            scale: fileScale,
            rotate: `${-5 * (1 - carry)}deg`,
            opacity: 1 - taken,
            boxShadow: "0 30px 70px rgba(0,0,0,0.5), 0 0 0 1px rgba(255,255,255,0.10)",
          }}
        />

        <ClickRing at={PICK} x={112} y={818} light />
        <ClickRing at={OPEN_EXPORT} x={1384} y={32} />
        <ClickRing at={START_EXPORT} x={909} y={779} />
        <Pointer
          x={px}
          y={py}
          opacity={Math.min(1, pointerOpacity)}
          clicks={[PICK, OPEN_EXPORT, START_EXPORT]}
        />
      </div>
    </AbsoluteFill>
  );
};
