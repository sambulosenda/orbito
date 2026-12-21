import { canAutoplay, frugal, hasIO, loadVideo, reducedMotion, rove } from './common';

// ── Scroll camera: scroll position drives the 82-frame playhead. ──
const cam = document.getElementById('camera');
const track = document.getElementById('camTrack');
const canvas = document.getElementById('camCanvas') as HTMLCanvasElement | null;

if (cam && track && canvas && canvas.getContext && !reducedMotion.matches) {
  const FRAMES = 82; // every third frame of an 8.17 s, 30 fps render
  const SECONDS = 8.1; // time of the last frame
  const panel = document.getElementById('camPanel')!;
  const fill = document.getElementById('camFill')!;
  const beats = [...document.querySelectorAll<HTMLElement>('#camBeats .beat')];
  const ctx = canvas.getContext('2d')!;
  const frames: (HTMLImageElement | undefined)[] = new Array(FRAMES);
  let size = '1600';
  let target = 0;
  let shown = 0;
  let drawn = -1;
  let running = false;
  let inView = false;
  let started = false;
  let idleTimer = 0;

  const nearestLoaded = (i: number) => {
    for (let d = 0; d < FRAMES; d += 1) {
      if (frames[i - d]) return i - d;
      if (frames[i + d]) return i + d;
    }
    return -1;
  };

  const smoothstep = (a: number, b: number, x: number) => {
    const u = Math.min(1, Math.max(0, (x - a) / (b - a)));
    return u * u * (3 - 2 * u);
  };

  const focusFor = (i: number, base: number) => {
    if (base <= 0.55) return base;
    const t = (i / (FRAMES - 1)) * SECONDS;
    // During close-up beats (t ≈ 2.4–5.0 s) the phone moves toward frame centre.
    const zoom = smoothstep(1.8, 2.8, t) * (1 - smoothstep(4.8, 5.8, t));
    return base + (0.5 - base) * zoom;
  };

  const draw = (force: boolean) => {
    const i = nearestLoaded(Math.round(shown));
    if (i < 0 || (i === drawn && !force)) return;
    drawn = i;
    const img = frames[i]!;
    const cw = canvas.width;
    const ch = canvas.height;
    const scale = Math.max(cw / img.naturalWidth, ch / img.naturalHeight);
    const w = img.naturalWidth * scale;
    const h = img.naturalHeight * scale;
    const baseFocus = parseFloat(getComputedStyle(panel).getPropertyValue('--focus-x')) || 0.5;
    const focus = focusFor(i, baseFocus);
    ctx.drawImage(img, (cw - w) * focus, (ch - h) / 2, w, h);
    if (!cam.classList.contains('has-frame')) cam.classList.add('has-frame');
  };

  const navH = () => parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--nav-h')) || 0;
  let pinTop = 0;

  const fit = () => {
    const sticky = track.firstElementChild as HTMLElement;
    pinTop = navH() + Math.max(0, (innerHeight - navH() - sticky.offsetHeight) / 2);
    cam.style.setProperty('--cam-top', `${pinTop}px`);
    const dpr = Math.min(devicePixelRatio || 1, 2);
    const box = canvas.getBoundingClientRect();
    canvas.width = Math.round(box.width * dpr);
    canvas.height = Math.round(box.height * dpr);
    // Match the HTML preload: phones (<= 720 px) and slow connections use the 960 set.
    const isPhone = matchMedia('(max-width: 720px)').matches;
    const drawnWidth = Math.max(canvas.width, canvas.height * (16 / 9));
    size = !frugal && !isPhone && drawnWidth > 1100 ? '1600' : '960';
    draw(true);
  };

  const progress = () => {
    const r = track.getBoundingClientRect();
    const total = r.height - (track.firstElementChild as HTMLElement).offsetHeight;
    return total > 0 ? Math.min(1, Math.max(0, (pinTop - r.top) / total)) : 0;
  };

  const syncStory = (p: number) => {
    const t = (shown / (FRAMES - 1)) * SECONDS;
    const on = beats.findIndex((b) => t < Number(b.dataset.to));
    beats.forEach((b, k) => b.classList.toggle('is-on', k === on));
    fill.style.width = `${(p * 100).toFixed(2)}%`;
  };

  const tick = () => {
    const p = progress();
    target = p * (FRAMES - 1);
    shown += (target - shown) * 0.22;
    if (Math.abs(target - shown) < 0.05) shown = target;
    draw(false);
    syncStory(p);
    if (inView && (shown !== target || running)) {
      requestAnimationFrame(tick);
    } else {
      running = false;
    }
  };

  const kick = () => {
    if (running) return;
    running = true;
    requestAnimationFrame(tick);
    window.clearTimeout(idleTimer);
    idleTimer = window.setTimeout(() => {
      running = false;
    }, 600);
  };

  const load = (i: number) =>
    new Promise<void>((resolve) => {
      const img = new Image();
      img.decoding = 'async';
      img.src = `/media/v3/scrub/${size}/${String(i + 1).padStart(3, '0')}.webp`;
      img.decode().then(
        () => {
          frames[i] = img;
          if (Math.abs(Math.round(shown) - i) < Math.abs(Math.round(shown) - drawn)) draw(false);
        },
        () => {},
      ).finally(resolve);
    });

  const loadAll = async () => {
    if (started) return;
    started = true;
    const order: number[] = [];
    for (const step of [8, 4, 2, 1]) {
      for (let i = 0; i < FRAMES; i += step) if (!order.includes(i)) order.push(i);
    }
    const queue = order.slice();
    const worker = async () => {
      while (queue.length) await load(queue.shift()!);
    };
    await Promise.all([worker(), worker(), worker(), worker()]);
  };

  document.documentElement.classList.add('cam-live');
  fit();
  load(0).then(() => draw(true));
  addEventListener('resize', () => { fit(); kick(); }, { passive: true });
  addEventListener('scroll', () => { if (inView) loadAll(); kick(); }, { passive: true });

  if (hasIO) {
    new IntersectionObserver(
      (entries) => {
        inView = entries[0].isIntersecting;
        if (inView) {
          if (scrollY > 0) loadAll(); // the frames wait for the first scroll, so the hero loads first
          kick();
        }
      },
      { rootMargin: '300px 0px' },
    ).observe(track);
  } else {
    inView = true;
  }
  kick();
} else if (cam) {
  // Reduced-motion fallback: clickable step tabs swap the still frame and beat text with no animation.
  const stepTabs = [...document.querySelectorAll<HTMLButtonElement>('#camSteps [role="tab"]')];
  const beats = [...document.querySelectorAll<HTMLElement>('#camBeats .beat')];
  const poster = document.getElementById('camPoster') as HTMLImageElement | null;
  const fill = document.getElementById('camFill');
  if (stepTabs.length && beats.length && poster) {
    const pickStep = (index: number) => {
      const tab = stepTabs[index];
      stepTabs.forEach((t, i) => {
        t.setAttribute('aria-selected', String(i === index));
        t.tabIndex = i === index ? 0 : -1;
      });
      beats.forEach((b, i) => b.classList.toggle('is-on', i === index));
      const frame = tab.dataset.frame || '001';
      poster.src = `/media/v3/scrub/1600/${frame}.webp`;
      poster.srcset = `/media/v3/scrub/960/${frame}.webp 960w, /media/v3/scrub/1600/${frame}.webp 1600w`;
      poster.style.objectPosition = frame === '031' || frame === '046' ? '50% 50%' : '';
      if (fill) fill.style.width = `${tab.dataset.pct || 0}%`;
    };
    stepTabs.forEach((t, i) => t.addEventListener('click', () => pickStep(i)));
    rove(stepTabs, pickStep);
  }
}

// ── Scroll blur-rise reveals (once, non-blocking, respects reduced motion). ──
const reveals = [...document.querySelectorAll('.reveal')];
if (reveals.length && hasIO && !reducedMotion.matches) {
  document.documentElement.classList.add('has-reveal');
  const revIO = new IntersectionObserver(
    (entries) => {
      for (const e of entries) {
        if (!e.isIntersecting) continue;
        e.target.classList.add('is-in');
        revIO.unobserve(e.target);
      }
    },
    { rootMargin: '0px 0px -60px 0px', threshold: 0.08 },
  );
  reveals.forEach((el) => revIO.observe(el));
}

// ── Native Mac Studio switcher (Edit / 3D Stage / Style / Export). ──
const studioTabs = [...document.querySelectorAll<HTMLButtonElement>('#studioTabs [role="tab"]')];
const studioShot = document.getElementById('studioShot') as HTMLImageElement | null;
const studioStage = document.getElementById('studioStage');
if (studioTabs.length && studioShot) {
  const preloaded = new Set<string | null>([studioShot.getAttribute('src')]);
  const warm = (src?: string) => {
    if (!src || preloaded.has(src)) return;
    preloaded.add(src);
    const im = new Image();
    im.src = src;
  };
  let swapToken = 0;
  const selectStudio = (index: number) => {
    const tab = studioTabs[index];
    studioTabs.forEach((t, i) => {
      t.setAttribute('aria-selected', String(i === index));
      t.tabIndex = i === index ? 0 : -1;
    });
    if (studioStage && tab.id) studioStage.setAttribute('aria-labelledby', tab.id);
    const src = tab.dataset.img;
    if (!src || studioShot.getAttribute('src') === src) return;
    const mine = ++swapToken;
    const next = new Image();
    next.src = src;
    studioShot.classList.add('is-swapping');
    const wait = reducedMotion.matches ? Promise.resolve() : new Promise((r) => setTimeout(r, 110));
    wait
      .then(() => next.decode().catch(() => {}))
      .then(() => {
        if (mine !== swapToken) return;
        studioShot.src = src;
        studioShot.alt = tab.dataset.alt || '';
        studioShot.classList.remove('is-swapping');
      });
  };
  studioTabs.forEach((t, i) => {
    t.addEventListener('click', () => selectStudio(i));
    t.addEventListener('pointerenter', () => warm(t.dataset.img), { passive: true });
    t.addEventListener('focus', () => warm(t.dataset.img), { passive: true });
  });
  rove(studioTabs, selectStudio);
}

// ── Agent session plays through once when it scrolls into view. ──
const session = document.getElementById('session');
if (session && hasIO && !reducedMotion.matches) {
  session.classList.add('is-armed');
  const seen = new IntersectionObserver(
    (entries) => {
      if (!entries.some((e) => e.isIntersecting)) return;
      session.classList.add('is-run');
      seen.disconnect();
    },
    { threshold: 0.4 },
  );
  seen.observe(session);
}

// ── Shapes: one frame that springs between the four export shapes. ──
const morph = document.getElementById('morph');
if (morph) {
  const box = morph.querySelector<HTMLElement>('.morph-box')!;
  const frame = document.getElementById('morphFrame')!;
  const clips = [...frame.querySelectorAll<HTMLVideoElement>('video')];
  const radios = [...morph.querySelectorAll<HTMLButtonElement>('[role="radio"]')];
  let index = 0;
  let inView = false;
  let timer = 0;

  const fit = () => {
    const ar = Number(radios[index].dataset.ar);
    const w = Math.min(box.clientWidth, box.clientHeight * ar);
    frame.style.width = `${w}px`;
    frame.style.height = `${w / ar}px`;
  };
  const playCurrent = () => {
    clips.forEach((v, i) => {
      if (i === index && inView && canAutoplay()) {
        loadVideo(v);
        v.play().catch(() => {});
      } else {
        v.pause();
      }
    });
  };
  const select = (i: number) => {
    index = i;
    radios.forEach((b, k) => {
      b.setAttribute('aria-checked', String(k === i));
      b.tabIndex = k === i ? 0 : -1;
    });
    clips.forEach((v, k) => v.classList.toggle('is-on', k === i));
    fit();
    playCurrent();
  };
  const stopTour = () => {
    window.clearInterval(timer);
    timer = -1;
  };

  radios.forEach((b, i) => b.addEventListener('click', () => { stopTour(); select(i); }));
  rove(radios, (i) => { stopTour(); select(i); });

  morph.classList.add('is-live');
  fit();
  addEventListener('resize', fit, { passive: true });
  if (hasIO) {
    new IntersectionObserver(
      (entries) => {
        inView = entries[0].isIntersecting;
        playCurrent();
        if (inView && timer === 0 && canAutoplay()) {
          timer = window.setInterval(() => select((index + 1) % radios.length), 3600);
        } else if (!inView && timer > 0) {
          window.clearInterval(timer);
          timer = 0;
        }
      },
      { threshold: 0.4 },
    ).observe(box);
  }
}

// ── Templates: twelve names, one stage. ──
const reelStage = document.getElementById('reelStage');
const reelTabs = [...document.querySelectorAll<HTMLButtonElement>('#reelList [role="tab"]')];
if (reelStage && reelTabs.length) {
  const poster = document.getElementById('reelPoster') as HTMLImageElement;
  const video = document.getElementById('reelVideo') as HTMLVideoElement;
  const desc = document.getElementById('reelDesc')!;
  let index = Math.max(0, reelTabs.findIndex((t) => t.getAttribute('aria-selected') === 'true'));
  let inView = false;
  let token = 0;

  const play = (force: boolean) => {
    if (!inView || !(force || canAutoplay())) return;
    const mine = token;
    const src = `/media/tpl-${reelTabs[index].dataset.slug}.mp4`;
    if (video.getAttribute('src') !== src) video.src = src;
    video
      .play()
      .then(() => {
        if (mine === token) reelStage.classList.add('is-playing');
      })
      .catch(() => {});
  };
  const select = (i: number, byUser: boolean) => {
    if (i === index && byUser) {
      play(true);
      return;
    }
    index = i;
    token += 1;
    const tab = reelTabs[i];
    reelTabs.forEach((t, k) => {
      t.setAttribute('aria-selected', String(k === i));
      t.tabIndex = k === i ? 0 : -1;
    });
    reelStage.setAttribute('aria-labelledby', tab.id);
    reelStage.classList.remove('is-playing');
    reelStage.classList.toggle('is-contain', tab.hasAttribute('data-contain'));
    video.pause();
    poster.src = `/media/tpl-${tab.dataset.slug}.webp`;
    poster.alt = `${(tab.textContent || '').trim()} template preview: ${tab.dataset.desc || ''}`;
    desc.textContent = tab.dataset.desc || '';
    play(byUser);
  };

  const hover = matchMedia('(hover: hover)');
  reelTabs.forEach((tab, i) => {
    tab.addEventListener('click', () => select(i, true));
    tab.addEventListener('pointerenter', (e) => {
      if (hover.matches && e.pointerType === 'mouse' && i !== index) select(i, false);
    });
  });
  rove(reelTabs, (i) => select(i, true));

  if (hasIO) {
    new IntersectionObserver(
      (entries) => {
        inView = entries[0].isIntersecting;
        if (inView) play(false);
        else video.pause();
      },
      { threshold: 0.3 },
    ).observe(reelStage);
  } else {
    inView = true;
  }
}

// ── Devices: one stage that tours the clips; a chip picks one and stops the tour. ──
const devStage = document.getElementById('devStage');
const devTabs = [...document.querySelectorAll<HTMLButtonElement>('#devTabs [role="tab"]')];
if (devStage && devTabs.length) {
  const clips = [...devStage.querySelectorAll<HTMLElement>('.dev-clip')];
  const vids = clips.map((c) => c.querySelector('video')!);
  let index = 0;
  let inView = false;
  let touring = true;

  const play = (force: boolean) => {
    vids.forEach((v, k) => { if (k !== index) v.pause(); });
    if (!inView || !(force || canAutoplay())) return;
    const v = vids[index];
    loadVideo(v);
    v.loop = !touring;
    v.play().catch(() => {});
    // Warm the next clip so the crossfade lands on a moving picture.
    if (touring) {
      const next = vids[(index + 1) % vids.length];
      next.preload = 'auto';
      loadVideo(next);
    }
  };
  const select = (i: number, byUser: boolean) => {
    if (byUser) touring = false;
    if (i !== index) vids[i].currentTime = 0;
    index = i;
    devTabs.forEach((t, k) => {
      t.setAttribute('aria-selected', String(k === i));
      t.tabIndex = k === i ? 0 : -1;
    });
    clips.forEach((c, k) => c.classList.toggle('is-on', k === i));
    devStage.setAttribute('aria-labelledby', devTabs[i].id);
    play(byUser);
  };

  vids.forEach((v, k) => v.addEventListener('ended', () => {
    if (touring && k === index) select((index + 1) % vids.length, false);
  }));
  devTabs.forEach((t, i) => t.addEventListener('click', () => select(i, true)));
  rove(devTabs, (i) => select(i, true));

  if (hasIO) {
    new IntersectionObserver(
      (entries) => {
        inView = entries[0].isIntersecting;
        if (inView) play(false);
        else vids[index].pause();
      },
      { threshold: 0.3 },
    ).observe(devStage);
  } else {
    inView = true;
  }
}

// ── Nav: hairline once the page scrolls. ──
const nav = document.getElementById('nav');
if (nav) {
  const syncNav = () => nav.classList.toggle('is-scrolled', scrollY > 4);
  addEventListener('scroll', syncNav, { passive: true });
  syncNav();
}

// ── Hero: a silent colour loop; "Play the film" swaps in the full film with sound. ──
const heroStage = document.getElementById('heroStage');
const heroLoop = document.getElementById('heroLoop') as HTMLVideoElement | null;
const heroPause = document.getElementById('heroPause') as HTMLButtonElement | null;
const filmVideo = document.getElementById('filmVideo') as HTMLVideoElement | null;
const filmPlay = document.getElementById('filmPlay');
if (heroStage && heroLoop && heroPause && filmVideo && filmPlay) {
  let inView = false;
  let stopped = false; // paused by the visitor
  let filming = false;

  const syncPause = () => {
    heroPause.classList.toggle('is-stopped', stopped);
    heroPause.setAttribute('aria-label', stopped ? 'Play the video' : 'Pause the video');
  };
  const syncLoop = () => {
    if (!inView || stopped || filming || !canAutoplay()) {
      heroLoop.pause();
      return;
    }
    if (!heroLoop.getAttribute('src')) {
      const phone = matchMedia('(max-width: 720px)').matches;
      heroLoop.src = (phone ? heroLoop.dataset.phone : heroLoop.dataset.wide) || '';
    }
    heroLoop.play().catch(() => {});
  };
  heroLoop.addEventListener('playing', () => {
    heroStage.classList.add('is-looping');
    heroPause.hidden = filming;
  });
  heroPause.addEventListener('click', () => {
    stopped = !stopped;
    syncPause();
    syncLoop();
  });

  if (hasIO) {
    new IntersectionObserver(
      (entries) => {
        inView = entries[entries.length - 1].isIntersecting;
        syncLoop();
      },
      { threshold: 0.1 },
    ).observe(heroStage);
  } else {
    inView = true;
    syncLoop();
  }

  const endFilm = () => {
    filming = false;
    filmVideo.pause();
    filmVideo.hidden = true;
    heroStage.classList.remove('is-film');
    heroPause.hidden = !heroLoop.getAttribute('src');
    syncLoop();
  };
  filmVideo.addEventListener('ended', () => {
    if (!document.fullscreenElement) endFilm();
  });
  filmPlay.addEventListener('click', () => {
    loadVideo(filmVideo);
    filming = true;
    syncLoop();
    heroPause.hidden = true;
    filmVideo.hidden = false;
    filmVideo.muted = false;
    filmVideo.controls = true;
    heroStage.classList.add('is-film');
    filmVideo.currentTime = 0;
    filmVideo.play().catch(() => {});
    filmVideo.focus({ preventScroll: true });
    heroStage.scrollIntoView({ block: 'center', behavior: reducedMotion.matches ? 'auto' : 'smooth' });
  });
}

// ── Phones: the feature list opens on request (every item stays in the HTML). ──
const kitCols = document.getElementById('kitCols');
const kitToggle = document.getElementById('kitToggle');
if (kitCols && kitToggle) {
  kitCols.classList.add('is-short');
  kitToggle.hidden = false;
  kitToggle.addEventListener('click', () => {
    const open = kitCols.classList.toggle('is-short') === false;
    kitToggle.setAttribute('aria-expanded', String(open));
    kitToggle.textContent = open ? 'Show fewer' : 'Show every feature';
  });
}

// ── Launch-week Product Hunt banner: dismiss and copy-code handlers. ──
const phBanner = document.getElementById('phBanner');
if (phBanner) {
  const endsAt = phBanner.dataset.endsAt || '2026-12-25T08:00:00Z';
  if (Date.now() >= Date.parse(endsAt)) {
    phBanner.hidden = true;
  } else {
    const close = document.getElementById('phClose');
    if (close) {
      close.addEventListener('click', () => {
        phBanner.hidden = true;
        try {
          sessionStorage.setItem('orbito_ph_dismissed', '1');
        } catch {}
      });
    }
    phBanner.querySelectorAll<HTMLButtonElement>('[data-copy-code]').forEach((btn) => {
      btn.addEventListener('click', async () => {
        const code = btn.dataset.copyCode || '';
        try {
          await navigator.clipboard.writeText(code);
          btn.textContent = 'Copied!';
        } catch {
          btn.textContent = code;
        }
        window.setTimeout(() => {
          btn.textContent = code;
        }, 1600);
      });
    });
  }
}
