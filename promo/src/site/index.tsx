import React from "react";
import { Composition, registerRoot } from "remotion";
import { SITE_FILM_FRAMES, SiteFilm } from "./SiteFilm";

registerRoot(() => (
  <Composition id="SiteFilm" component={SiteFilm} durationInFrames={SITE_FILM_FRAMES} fps={60} width={1920} height={1080} />
));
