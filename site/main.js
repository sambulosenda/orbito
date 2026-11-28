// Orbito landing page: the source and program monitors, the first-pass tour, the motion wall, looks,
// shapes, the edit monitor, the speed replay, and the timeline dock.
(() => {
  const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const $ = s => document.querySelector(s);
  const $$ = s => [...document.querySelectorAll(s)];
  const play = v => { if (!v) return; const p = v.play(); if (p) p.catch(() => {}); };
  const load = v => { if (v.dataset.src && !v.getAttribute('src')) v.src = v.dataset.src; };
  const seen = (el, fn, threshold = .35) => {
    if (!('IntersectionObserver' in window)) { fn(true); return; }
    new IntersectionObserver(es => es.forEach(e => fn(e.isIntersecting)), { threshold }).observe(el);
  };
  const fmt = t => {
    t = Math.max(0, t);
    const m = Math.floor(t / 60), s = Math.floor(t % 60), c = Math.floor((t * 100) % 100);
    return `${m}:${String(s).padStart(2, '0')}.${String(c).padStart(2, '0')}`;
  };

  // Source and program monitors: one playhead drives both.
  const program = $('#program'), raw = $('#raw'), scrub = $('#scrub'), now = $('#tcNow'), dur = $('#tcDur'), pp = $('#pp');
  const narrow = matchMedia('(max-width: 640px)').matches;
  program.poster = narrow ? 'media/hero-runnel-tall.jpg' : 'media/hero-runnel.jpg';
  program.src = narrow ? 'media/hero-runnel-tall.mp4' : 'media/hero-runnel.mp4';
  let dragging = false, resume = false, held = false;
  const length = () => program.duration || 10;
  const paint = () => {
    const t = program.currentTime;
    if (!dragging) scrub.value = String(Math.round(t / length() * 1000));
    scrub.style.setProperty('--p', scrub.value / 10 + '%');
    now.textContent = fmt(t);
  };
  const loop = () => { paint(); if (!program.paused) requestAnimationFrame(loop); };
  program.addEventListener('loadedmetadata', () => { dur.textContent = fmt(program.duration); paint(); });
  program.addEventListener('play', () => { pp.classList.remove('paused'); pp.setAttribute('aria-label', 'Pause both monitors'); play(raw); requestAnimationFrame(loop); });
  program.addEventListener('pause', () => { pp.classList.add('paused'); pp.setAttribute('aria-label', 'Play both monitors'); raw.pause(); paint(); });
  program.addEventListener('timeupdate', () => {
    if (raw.readyState > 1 && Math.abs(raw.currentTime - program.currentTime) > .2) raw.currentTime = program.currentTime;
  });
  pp.addEventListener('click', () => { if (program.paused) { held = false; play(program); } else { held = true; program.pause(); } });
  scrub.addEventListener('pointerdown', () => { dragging = true; resume = !program.paused; program.pause(); });
  scrub.addEventListener('input', () => {
    const t = scrub.value / 1000 * length();
    program.currentTime = t;
    if (raw.readyState > 0) raw.currentTime = Math.min(t, raw.duration || t);
    scrub.style.setProperty('--p', scrub.value / 10 + '%');
    now.textContent = fmt(t);
  });
  const release = () => { if (!dragging) return; dragging = false; if (resume) play(program); };
  ['pointerup', 'pointercancel', 'change'].forEach(e => scrub.addEventListener(e, release));
  seen($('#stage'), on => { if (!on) program.pause(); else if (!calm && !held) play(program); }, .25);

  // First pass: the camera moves to each part of the window in turn, as Orbito moves to a tap.
  const ui = $('#ui'), cam = $('#uiCam'), stepBtns = $$('#steps button'), hots = $$('#uiCam .hot');
  const boxes = hots.map(h => ['x', 'y', 'w', 'h'].map(k => parseFloat(h.style.getPropertyValue('--' + k))));
  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
  let at = -1;
  const focusStep = i => {
    at = i;
    stepBtns.forEach((b, j) => b.setAttribute('aria-pressed', String(j === i)));
    hots.forEach((h, j) => h.classList.toggle('on', j === i));
    ui.classList.toggle('zoomed', i >= 0);
    if (i < 0) { cam.style.setProperty('--s', 1); cam.style.setProperty('--tx', 0); cam.style.setProperty('--ty', 0); return; }
    const [x, y, w, h] = boxes[i];
    const s = Math.min(3.2, .9 / w, .9 / h);
    cam.style.setProperty('--s', s.toFixed(3));
    cam.style.setProperty('--tx', clamp(.5 - (x + w / 2) * s, 1 - s, 0).toFixed(4));
    cam.style.setProperty('--ty', clamp(.5 - (y + h / 2) * s, 1 - s, 0).toFixed(4));
  };
  let tour = null, chosen = false;
  const tick = () => focusStep(at >= 3 ? -1 : at + 1);
  const startTour = () => { if (calm || chosen || tour) return; tour = setInterval(tick, 2700); };
  const stopTour = () => { clearInterval(tour); tour = null; };
  seen(ui, on => on ? startTour() : stopTour(), .5);
  stepBtns.forEach((b, i) => {
    // A mouse rests on a step (which zooms to it) before it clicks, so a first click keeps that
    // zoom; clicking the step that was chosen again goes back to the whole window.
    b.addEventListener('click', () => { const back = chosen && at === i; chosen = true; stopTour(); focusStep(back ? -1 : i); });
    b.addEventListener('mouseenter', () => { if (!chosen) { stopTour(); focusStep(i); } });
  });
  $('#steps').addEventListener('mouseleave', () => { if (!chosen) startTour(); });

  // Motion wall: the eight with a clip swap the monitor.
  const mv = $('#motionVideo'), mcap = $('#motionCap'), mbtns = $$('.wall button');
  const showMotion = (b, go) => {
    mbtns.forEach(x => x.setAttribute('aria-pressed', String(x === b)));
    mv.poster = `media/motion-${b.dataset.m}.jpg`;
    mv.src = `media/motion-${b.dataset.m}.mp4`;
    mcap.querySelector('b').textContent = b.textContent;
    mcap.querySelector('span').textContent = b.dataset.s;
    if (go) play(mv);
  };
  mbtns.forEach(b => b.addEventListener('click', () => showMotion(b, true)));
  let mStarted = false;
  seen(mv, on => {
    if (!on) return mv.pause();
    if (!mStarted) { mStarted = true; showMotion(mbtns.find(b => b.dataset.m === 'float'), !calm); }
    else if (!calm) play(mv);
  });
  if (calm) mv.controls = true;

  // Looks: swap the frame and relight the section.
  const tabs = $$('.look-tabs [role=tab]'), layers = $$('#lookStage img'), lcap = $('#lookCap'), lbox = $('#looksBox'), lstage = $('#lookStage');
  const pick = (i, focus) => {
    tabs.forEach((t, j) => { t.setAttribute('aria-selected', String(j === i)); t.tabIndex = j === i ? 0 : -1; });
    layers.forEach((l, j) => l.classList.toggle('on', j === i));
    lcap.querySelector('b').textContent = tabs[i].dataset.name;
    lcap.querySelector('span').textContent = tabs[i].dataset.d;
    lbox.style.setProperty('--glow', tabs[i].dataset.glow);
    lstage.setAttribute('aria-labelledby', tabs[i].id);
    if (focus) tabs[i].focus();
  };
  tabs.forEach((t, i) => {
    t.addEventListener('click', () => pick(i));
    t.addEventListener('keydown', e => {
      const d = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
      if (d) { e.preventDefault(); pick((i + d + tabs.length) % tabs.length, true); }
    });
  });

  // Shapes: four cuts of one recording, started together.
  const shapes = $$('#shapesRow video');
  const lead = shapes[0];
  seen($('#shapesRow'), on => shapes.forEach(v => {
    if (!on) return v.pause();
    load(v);
    if (calm) { v.controls = true; return; }
    if (v !== lead && lead.readyState > 0) v.currentTime = lead.currentTime;
    play(v);
  }), .2);

  // Edit: one monitor; it plays the features in turn until you pick one.
  const ev = $('#editVideo'), ecap = $('#editCap'), ebtns = $$('.tracks button');
  let picked = false;
  const showEdit = (b, go) => {
    ebtns.forEach(x => x.setAttribute('aria-pressed', String(x === b)));
    ev.poster = `media/feat-${b.dataset.v}.jpg`;
    ev.src = `media/feat-${b.dataset.v}.mp4`;
    ev.setAttribute('aria-label', b.dataset.a);
    ecap.textContent = b.querySelector('.t').textContent;
    if (go) play(ev);
  };
  ebtns.forEach(b => b.addEventListener('click', () => { picked = true; showEdit(b, true); }));
  ev.addEventListener('ended', () => {
    if (picked) { ev.currentTime = 0; play(ev); return; }
    const i = ebtns.findIndex(b => b.getAttribute('aria-pressed') === 'true');
    showEdit(ebtns[(i + 1) % ebtns.length], true);
  });
  let eStarted = false;
  seen(ev, on => {
    if (!on) return ev.pause();
    if (!eStarted) { eStarted = true; showEdit(ebtns[0], !calm); }
    else if (!calm) play(ev);
  });
  if (calm) { ev.controls = true; ev.loop = true; }

  // Speed: replay the exports against the clock.
  const rb = $('#raceBtn'), clock = $('#raceClock'), fills = $$('#race .bar i'), vals = $$('#race .val');
  let raf = 0;
  rb.addEventListener('click', () => {
    cancelAnimationFrame(raf);
    fills.forEach(f => { f.style.transition = 'none'; f.style.width = '0%'; });
    void rb.offsetWidth;
    fills.forEach(f => { const v = +f.dataset.v; f.style.transition = `width ${v}s linear`; f.style.width = (v / 16 * 100) + '%'; });
    rb.disabled = true; rb.textContent = 'Exporting…';
    const t0 = performance.now(), end = 15.5;
    const step = n => {
      const t = Math.min((n - t0) / 1000, end);
      clock.textContent = fmt(t);
      vals.forEach(el => { el.textContent = Math.min(t, +el.dataset.v).toFixed(1) + ' s'; });
      if (t < end) raf = requestAnimationFrame(step);
      else { rb.disabled = false; rb.textContent = 'Run again'; }
    };
    raf = requestAnimationFrame(step);
  });

  // Closer orbit holds still for reduced motion.
  if (calm) { const o = $('#orbit'); if (o.pauseAnimations) o.pauseAnimations(); }

  // The film plays while it is on screen.
  const film = $('#filmVideo');
  if (calm) { load(film); film.controls = true; }
  else seen(film, on => { if (on) { load(film); play(film); } else film.pause(); }, .3);

  // Templates: one recording through each, in turn until one is picked.
  const tv = $('#tplVideo'), tcap = $('#tplCap'), tbtns = $$('.tpl-list button');
  let tPicked = false, tStarted = false;
  const showTpl = (b, go) => {
    tbtns.forEach(x => x.setAttribute('aria-pressed', String(x === b)));
    const name = b.querySelector('.t').textContent;
    tv.poster = `media/tpl-${b.dataset.t}.jpg`;
    tv.src = `media/tpl-${b.dataset.t}.mp4`;
    tv.setAttribute('aria-label', `Runnel with the ${name} template`);
    tcap.textContent = `Runnel with the ${name} template. Exported from the free version, so the mark is in the corner.`;
    if (go) play(tv);
  };
  tbtns.forEach(b => b.addEventListener('click', () => { tPicked = true; showTpl(b, true); }));
  tv.addEventListener('ended', () => {
    if (tPicked) { tv.currentTime = 0; play(tv); return; }
    const i = tbtns.findIndex(b => b.getAttribute('aria-pressed') === 'true');
    showTpl(tbtns[(i + 1) % tbtns.length], true);
  });
  seen(tv, on => {
    if (!on) return tv.pause();
    if (!tStarted) { tStarted = true; showTpl(tbtns.find(b => b.getAttribute('aria-pressed') === 'true') || tbtns[0], !calm); }
    else if (!calm) play(tv);
  });
  if (calm) { tv.controls = true; tv.loop = true; }

  // Copy buttons: the command beside them. Where the clipboard is refused, the text is selected instead.
  $$('.copy').forEach(b => b.addEventListener('click', async () => {
    const source = document.getElementById(b.dataset.copy);
    try { await navigator.clipboard.writeText(source.textContent); b.textContent = 'Copied'; }
    catch { const r = document.createRange(); r.selectNodeContents(source); const s = getSelection(); s.removeAllRanges(); s.addRange(r); b.textContent = 'Selected'; }
    setTimeout(() => { b.textContent = 'Copy'; }, 1600);
  }));

  // Dock: each clip is as long as its section; the playhead and timecode follow the scroll.
  const links = $$('#track a'), head = $('#head'), tc = $('#tc');
  const secs = links.map(a => document.querySelector(a.getAttribute('href')));
  let starts = [], ends = [], total = 1, queued = false;
  const measure = () => {
    total = document.documentElement.scrollHeight;
    starts = secs.map((s, i) => i === 0 ? 0 : s.getBoundingClientRect().top + scrollY);
    ends = starts.map((s, i) => i < starts.length - 1 ? starts[i + 1] : total);
    links.forEach((a, i) => { a.style.flexGrow = String(Math.max(1, ends[i] - starts[i])); });
  };
  const update = () => {
    queued = false;
    const max = total - innerHeight;
    const p = max > 0 ? clamp(scrollY / max, 0, 1) : 0;
    const y = p * total;
    head.style.left = (p * 100) + '%';
    tc.textContent = fmt(p * 60);
    links.forEach((a, i) => {
      const on = (y >= starts[i] && y < ends[i]) || (p >= 1 && i === links.length - 1);
      a.classList.toggle('on', on);
      if (on) a.setAttribute('aria-current', 'location'); else a.removeAttribute('aria-current');
    });
  };
  const queue = () => { if (!queued) { queued = true; requestAnimationFrame(update); } };
  addEventListener('scroll', queue, { passive: true });
  addEventListener('resize', () => { measure(); queue(); });
  if ('ResizeObserver' in window) new ResizeObserver(() => { measure(); queue(); }).observe(document.body);
  measure(); update();
})();
