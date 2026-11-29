import React from "react";
import { staticFile } from "remotion";
import { Audio } from "@remotion/media";
import { TransitionSeries, linearTiming } from "@remotion/transitions";
import { fade } from "@remotion/transitions/fade";
import { Finish } from "../theme";
import { Opening } from "../scenes/Opening";
import { Closing } from "../scenes/Closing";
import { FILE_FRAMES, FileScene } from "./File";
import { DEMO_FRAMES, Demo } from "./Demo";
import { RESULT_FRAMES, Result } from "./Result";
import { OUTPUTS_FRAMES, Outputs } from "./Outputs";

const FADE = 24;
const dissolve = (
  <TransitionSeries.Transition presentation={fade()} timing={linearTiming({ durationInFrames: FADE })} />
);

// The product-feature cut: the same story and the same piano recording as Promo, told the way a
// product video shows software. After the opening line nothing is explained in captions: the
// camera stays close on the real window, a large pointer does the work, and the window's own
// words (the format list, "Exported in 9.4 s") say what a caption would have. Three lines of
// type in all: the opening, one over the finished video, and the name at the end.
//
// The cuts sit on the same notes as Promo's: the file at 4.76 s, the app at 9.0 s, the finished
// video at 27.02 s, the closer look at 31.34 s (its step back into three files at 36.0 s) and
// the ending at 40.34 s. Only the first and last changes are dissolves; the rest are cuts, each
// carried by something that continues across it.
export const FEATURE_FRAMES = 298 + FILE_FRAMES + DEMO_FRAMES + RESULT_FRAMES + OUTPUTS_FRAMES + 382 - 2 * FADE;

export const Feature: React.FC = () => (
  <>
    <Audio src={staticFile("soundtrack.wav")} />
    <TransitionSeries>
      <TransitionSeries.Sequence durationInFrames={298} name="Opening">
        <Opening />
      </TransitionSeries.Sequence>
      {dissolve}
      <TransitionSeries.Sequence durationInFrames={FILE_FRAMES} name="The recording">
        <FileScene />
      </TransitionSeries.Sequence>
      <TransitionSeries.Sequence durationInFrames={DEMO_FRAMES} name="In the app">
        <Demo />
      </TransitionSeries.Sequence>
      <TransitionSeries.Sequence durationInFrames={RESULT_FRAMES} name="The exported video">
        <Result />
      </TransitionSeries.Sequence>
      <TransitionSeries.Sequence durationInFrames={OUTPUTS_FRAMES} name="Taps and formats">
        <Outputs />
      </TransitionSeries.Sequence>
      {dissolve}
      <TransitionSeries.Sequence durationInFrames={382} name="Closing">
        <Closing />
      </TransitionSeries.Sequence>
    </TransitionSeries>
    <Finish />
  </>
);
