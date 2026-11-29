import React from "react";
import { staticFile } from "remotion";
import { Audio } from "@remotion/media";
import { TransitionSeries, linearTiming } from "@remotion/transitions";
import { fade } from "@remotion/transitions/fade";
import { Finish } from "./theme";
import { Opening } from "./scenes/Opening";
import { Before } from "./scenes/Before";
import { InApp } from "./scenes/InApp";
import { Hero } from "./scenes/Hero";
import { FeatureTaps } from "./scenes/Feature";
import { Formats } from "./scenes/Formats";
import { Closing } from "./scenes/Closing";

export const FADE = 24;
const cut = (
  <TransitionSeries.Transition presentation={fade()} timing={linearTiming({ durationInFrames: FADE })} />
);

// The picture is cut to the piano recording (see audio/build.sh for what it is and how it is
// assembled). Each change of scene sits on a phrase of the music: Before at 4.76 s, the app at
// 9.0 s as the tune comes round again, the colour scene at 27.02 s as it returns after the
// pause, taps at 31.34 s, formats at 36.0 s and the ending at 40.34 s, so that the name arrives
// with the last chord (42.58 s). Before runs straight into the app scene (the recording carries
// across the cut); the other five changes are 24-frame fades centred on those times.
export const PROMO_FRAMES = 2910 - 5 * FADE;

export const Promo: React.FC = () => (
  <>
    <Audio src={staticFile("soundtrack.wav")} />
    <TransitionSeries>
      <TransitionSeries.Sequence durationInFrames={298} name="Opening">
        <Opening />
      </TransitionSeries.Sequence>
      {cut}
      <TransitionSeries.Sequence durationInFrames={266} name="Before">
        <Before />
      </TransitionSeries.Sequence>
      <TransitionSeries.Sequence durationInFrames={1093} name="In the app">
        <InApp />
      </TransitionSeries.Sequence>
      {cut}
      <TransitionSeries.Sequence durationInFrames={283} name="Hero">
        <Hero />
      </TransitionSeries.Sequence>
      {cut}
      <TransitionSeries.Sequence durationInFrames={304} name="Taps">
        <FeatureTaps />
      </TransitionSeries.Sequence>
      {cut}
      <TransitionSeries.Sequence durationInFrames={284} name="Formats">
        <Formats />
      </TransitionSeries.Sequence>
      {cut}
      <TransitionSeries.Sequence durationInFrames={382} name="Closing">
        <Closing />
      </TransitionSeries.Sequence>
    </TransitionSeries>
    <Finish />
  </>
);
