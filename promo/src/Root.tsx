import React from "react";
import { Composition } from "remotion";
import { Promo, PROMO_FRAMES } from "./Promo";
import { Feature, FEATURE_FRAMES } from "./feature/Feature";
import { AppRecording, REC_FPS, REC_FRAMES } from "./recording/AppRecording";
import { SampleApp, SAMPLE_FPS, SAMPLE_FRAMES } from "./recording/SampleApp";

export const RemotionRoot: React.FC = () => (
  <>
  <Composition
    id="AppRecording"
    component={AppRecording}
    durationInFrames={REC_FRAMES}
    fps={REC_FPS}
    width={1206}
    height={2622}
  />
  <Composition
    id="SampleApp"
    component={SampleApp}
    durationInFrames={SAMPLE_FRAMES}
    fps={SAMPLE_FPS}
    width={1206}
    height={2622}
  />
  <Composition
    id="Promo"
    component={Promo}
    durationInFrames={PROMO_FRAMES}
    fps={60}
    width={1920}
    height={1080}
  />
  <Composition
    id="Feature"
    component={Feature}
    durationInFrames={FEATURE_FRAMES}
    fps={60}
    width={1920}
    height={1080}
  />
  </>
);
