import React from "react";
import { Composition, Still } from "remotion";
import { Promo, PROMO_FRAMES } from "./Promo";
import { Feature, FEATURE_FRAMES } from "./feature/Feature";
import { AppRecording, REC_FPS, REC_FRAMES } from "./recording/AppRecording";
import { SampleApp, SAMPLE_FPS, SAMPLE_FRAMES } from "./recording/SampleApp";
import {
  PH_SLIDE_H,
  PH_SLIDE_W,
  PHSlide1Hero,
  PHSlide2Desks,
  PHSlide3Formats,
  PHSlide4MCP,
  PHSlide5Pricing,
  PHThumbnail,
} from "./producthunt/PHSlides";
import { PH_LAUNCH_FRAMES, PHLaunchVideo } from "./producthunt/PHLaunchVideo";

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
  <Still id="PHSlide1Hero" component={PHSlide1Hero} width={PH_SLIDE_W} height={PH_SLIDE_H} />
  <Still id="PHSlide2Desks" component={PHSlide2Desks} width={PH_SLIDE_W} height={PH_SLIDE_H} />
  <Still id="PHSlide3Formats" component={PHSlide3Formats} width={PH_SLIDE_W} height={PH_SLIDE_H} />
  <Still id="PHSlide4MCP" component={PHSlide4MCP} width={PH_SLIDE_W} height={PH_SLIDE_H} />
  <Still id="PHSlide5Pricing" component={PHSlide5Pricing} width={PH_SLIDE_W} height={PH_SLIDE_H} />
  <Composition
    id="PHThumbnail"
    component={PHThumbnail}
    durationInFrames={40}
    fps={20}
    width={240}
    height={240}
  />
  <Composition
    id="PHLaunchVideo"
    component={PHLaunchVideo}
    durationInFrames={PH_LAUNCH_FRAMES}
    fps={60}
    width={1920}
    height={1080}
  />
  </>
);
