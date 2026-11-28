// Orbito landing page: the in and out monitors, the first-pass tour, motions, styles, shapes, the edit
// monitor, the speed replay, the dock, and what phones get instead of a download.
(() => {
  const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
  // On Save-Data or a slow connection nothing plays by itself: each video waits for its play button.
  const net = navigator.connection;
  const frugal = !!net && (net.saveData || /(^|-)2g$|^3g$/.test(net.effectiveType || ''));
  const auto = !calm && !frugal;
  const $ = s => document.querySelector(s);
  const $$ = s => [...document.querySelectorAll(s)];
  // A video someone paused stays paused until they press play again: nothing starts it by itself.
  const play = v => { if (!v || v.dataset.held) return; const p = v.play(); if (p) p.catch(() => {}); };
  const load = v => { if (v.dataset.src && !v.getAttribute('src')) v.src = v.dataset.src; };
  const seen = (el, fn, threshold = .35) => {
    if (!('IntersectionObserver' in window)) { fn(true); return; }
    new IntersectionObserver(es => es.forEach(e => fn(e.isIntersecting)), { threshold }).observe(el);
  };
  // Posters below the hero are fetched as they come within a screen or so, not with the page.
  const later = $$('video[data-poster]');
  if ('IntersectionObserver' in window) {
    const near = new IntersectionObserver(es => es.forEach(e => {
      if (!e.isIntersecting) return;
      if (!e.target.getAttribute('poster')) e.target.poster = e.target.dataset.poster;
      near.unobserve(e.target);
    }), { rootMargin: '800px 0px' });
    later.forEach(v => near.observe(v));
  } else later.forEach(v => { v.poster = v.dataset.poster; });
  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
  const fmt = t => {
    t = Math.max(0, t);
    const m = Math.floor(t / 60), s = Math.floor(t % 60), c = Math.floor((t * 100) % 100);
    return `${m}:${String(s).padStart(2, '0')}.${String(c).padStart(2, '0')}`;
  };

  // Phones and tablets can't run Orbito: the download buttons send the link to a Mac instead.
  const handheld = /iPhone|iPad|iPod|Android/i.test(navigator.userAgent) || (navigator.maxTouchPoints > 1 && /Macintosh/.test(navigator.userAgent));
  if (handheld) {
    const link = { title: 'Orbito', text: 'Orbito turns screen recordings into demo videos, on a Mac.', url: 'https://orbitostudio.app/' };
    const send = async a => {
      if (navigator.share) {
        try { await navigator.share(link); return; } catch (e) { if (e.name === 'AbortError') return; }
      }
      try {
        await navigator.clipboard.writeText(link.url);
        const was = a.textContent; a.textContent = 'Link copied';
        setTimeout(() => { a.textContent = was; }, 1800);
      } catch { location.href = `mailto:?subject=${encodeURIComponent('Orbito, for my Mac')}&body=${encodeURIComponent(link.url)}`; }
    };
    $$('[data-get]').forEach(a => {
      a.textContent = a.dataset.away || 'Send to my Mac';
      a.href = '/start';
      a.setAttribute('role', 'button');
      a.addEventListener('click', e => { e.preventDefault(); send(a); });
    });
    $$('.away').forEach(p => { p.hidden = false; });
  }

  // In and out: one playhead drives both. Each loop of the export starts as the phone comes in,
  // not on the empty frames before it.
  const program = $('#program'), raw = $('#raw'), scrub = $('#scrub'), now = $('#tcNow'), dur = $('#tcDur'), pp = $('#pp');
  // Its poster and file are set beside the element in the page, by width.
  const narrow = matchMedia('(max-width: 640px)').matches;
  const START = .3;
  let dragging = false, resume = false, held = false, first = true;
  const length = () => program.duration || 10;
  const paint = () => {
    const t = program.currentTime;
    if (!dragging) scrub.value = String(Math.round(t / length() * 1000));
    scrub.style.setProperty('--p', scrub.value / 10 + '%');
    now.textContent = fmt(t);
  };
  const loop = () => {
    if (program.duration && program.currentTime >= program.duration - .04 && !dragging) program.currentTime = START;
    paint();
    if (!program.paused) requestAnimationFrame(loop);
  };
  program.addEventListener('loadedmetadata', () => { dur.textContent = fmt(program.duration); paint(); });
  program.addEventListener('play', () => {
    if (first) { first = false; if (program.currentTime < START) program.currentTime = START; }
    pp.classList.remove('paused'); pp.setAttribute('aria-label', 'Pause both videos'); play(raw); requestAnimationFrame(loop);
  });
  program.addEventListener('pause', () => { pp.classList.add('paused'); pp.setAttribute('aria-label', 'Play both videos'); raw.pause(); paint(); });
  program.addEventListener('timeupdate', () => {
    if (raw.readyState > 1 && Math.abs(raw.currentTime - program.currentTime) > .2) raw.currentTime = program.currentTime;
  });
  pp.addEventListener('click', () => { if (program.paused) { held = false; play(program); } else { held = true; program.pause(); } });
  scrub.addEventListener('pointerdown', () => { dragging = true; first = false; resume = !program.paused; program.pause(); });
  scrub.addEventListener('input', () => {
    const t = scrub.value / 1000 * length();
    first = false;
    program.currentTime = t;
    if (raw.readyState > 0) raw.currentTime = Math.min(t, raw.duration || t);
    scrub.style.setProperty('--p', scrub.value / 10 + '%');
    now.textContent = fmt(t);
  });
  const release = () => { if (!dragging) return; dragging = false; if (resume) play(program); };
  ['pointerup', 'pointercancel', 'change'].forEach(e => scrub.addEventListener(e, release));
  // On a phone the monitors start low on the first screen; they play once half is in view, so a
  // visitor who never scrolls there doesn't download the video.
  seen($('#stage'), on => { if (!on) program.pause(); else if (auto && !held) play(program); }, narrow ? .5 : .25);

  // Pause buttons: one per monitor, one for all four shapes.
  $$('.vpp').forEach(b => {
    if (calm) { b.hidden = true; return; }
    const host = document.getElementById(b.dataset.for);
    const vids = host.tagName === 'VIDEO' ? [host] : [...host.querySelectorAll('video')];
    const sync = () => {
      const off = vids[0].paused;
      b.classList.toggle('paused', off);
      b.setAttribute('aria-label', `${off ? 'Play' : 'Pause'} ${b.dataset.label}`);
      const word = b.querySelector('.vpp-t');
      if (word) word.textContent = off ? 'Play' : 'Pause';
    };
    vids.forEach(v => { v.addEventListener('play', sync); v.addEventListener('pause', sync); });
    b.addEventListener('click', () => {
      if (vids[0].paused) vids.forEach(v => { delete v.dataset.held; load(v); play(v); });
      else vids.forEach(v => { v.dataset.held = '1'; v.pause(); });
    });
    sync();
  });

  // A list that plays in turn shows a filling line under the item playing. Picking an item stops the
  // turns and offers them back.
  const turns = (list, onResume) => {
    const btn = document.querySelector(`[data-resume="${list.id}"]`);
    return {
      stop() { list.classList.remove('auto'); btn.hidden = false; },
      start() { list.classList.add('auto'); btn.hidden = true; },
      bind() { btn.addEventListener('click', () => { this.start(); onResume(); }); },
    };
  };
  const follow = (v, list) => {
    let raf = 0;
    const tick = () => {
      const b = list.querySelector('[aria-pressed="true"]');
      if (b && v.duration) b.style.setProperty('--t', (v.currentTime / v.duration).toFixed(4));
      if (!v.paused) raf = requestAnimationFrame(tick);
    };
    v.addEventListener('play', () => { cancelAnimationFrame(raf); raf = requestAnimationFrame(tick); });
  };

  // First pass: the camera moves to each part of the window in turn, as Orbito moves to a tap.
  const ui = $('#ui'), cam = $('#uiCam'), stepList = $('#steps'), stepBtns = $$('#steps button'), hots = $$('#uiCam .hot');
  const boxes = hots.map(h => ['x', 'y', 'w', 'h'].map(k => parseFloat(h.style.getPropertyValue('--' + k))));
  let at = -1;
  const focusStep = i => {
    at = i;
    stepBtns.forEach((b, j) => b.setAttribute('aria-pressed', String(j === i)));
    hots.forEach((h, j) => h.classList.toggle('on', j === i));
    ui.classList.toggle('zoomed', i >= 0);
    if (i < 0) { cam.style.setProperty('--s', 1); cam.style.setProperty('--tx', 0); cam.style.setProperty('--ty', 0); return; }
    const [x, y, w, h] = boxes[i];
    // No closer than 2.4×: the screenshot goes soft beyond it.
    const s = Math.min(2.4, .9 / w, .9 / h);
    cam.style.setProperty('--s', s.toFixed(3));
    cam.style.setProperty('--tx', clamp(.5 - (x + w / 2) * s, 1 - s, 0).toFixed(4));
    cam.style.setProperty('--ty', clamp(.5 - (y + h / 2) * s, 1 - s, 0).toFixed(4));
  };
  // Each step stays as long as its filling line takes (5 s, about the time its words take to read);
  // the whole window shows for 3.5 s between rounds. A pointer resting on the list holds the line.
  // A click picks a step and stops the turns.
  let tour = false, chosen = false, wait = 0;
  const next = () => {
    clearTimeout(wait);
    if (!tour) return;
    if (at >= 3) { focusStep(-1); wait = setTimeout(next, 3500); } else focusStep(at + 1);
  };
  stepList.addEventListener('animationend', () => { if (tour) next(); });
  const startTour = () => {
    if (calm || chosen || tour) return;
    tour = true;
    stepList.classList.add('auto');
    if (at < 0) wait = setTimeout(next, 3500);
  };
  const stopTour = () => { tour = false; clearTimeout(wait); stepList.classList.remove('auto'); };
  const resumeTour = $('[data-resume="steps"]');
  seen(ui, on => on ? startTour() : stopTour(), .5);
  stepBtns.forEach((b, i) => b.addEventListener('click', () => { chosen = true; stopTour(); resumeTour.hidden = calm; focusStep(i); }));
  resumeTour.addEventListener('click', () => { chosen = false; resumeTour.hidden = true; focusStep(-1); startTour(); });

  // Motions: the eight play in turn until one is picked, as Templates and Edit do.
  const mv = $('#motionVideo'), mcap = $('#motionCap'), wall = $('#wall'), mbtns = $$('#wall button');
  let mPicked = false, mStarted = false;
  const showMotion = (b, go) => {
    mbtns.forEach(x => x.setAttribute('aria-pressed', String(x === b)));
    b.style.setProperty('--t', 0);
    mv.poster = `media/motion-${b.dataset.m}.jpg`;
    mv.src = `media/motion-${b.dataset.m}.mp4`;
    mcap.querySelector('b').textContent = b.textContent;
    mcap.querySelector('span').textContent = b.dataset.s;
    if (go) play(mv);
  };
  const mTurns = turns(wall, () => { mPicked = false; delete mv.dataset.held; play(mv); });
  mTurns.bind();
  follow(mv, wall);
  mbtns.forEach(b => b.addEventListener('click', () => { mPicked = true; mTurns.stop(); delete mv.dataset.held; showMotion(b, true); }));
  mv.addEventListener('ended', () => {
    if (mPicked || calm) { mv.currentTime = 0; play(mv); return; }
    const i = mbtns.findIndex(b => b.getAttribute('aria-pressed') === 'true');
    showMotion(mbtns[(i + 1) % mbtns.length], true);
  });
  seen(mv, on => {
    if (!on) return mv.pause();
    if (!mStarted) { mStarted = true; showMotion(mbtns.find(b => b.getAttribute('aria-pressed') === 'true') || mbtns[0], auto); }
    else if (auto) play(mv);
  });
  if (calm) { mv.controls = true; mv.loop = true; wall.classList.remove('auto'); }

  // Styles: looks or templates.
  const stabs = $$('.seg [role=tab]');
  const showStyles = (i, focus) => {
    stabs.forEach((t, j) => {
      const on = j === i;
      t.setAttribute('aria-selected', String(on));
      t.tabIndex = on ? 0 : -1;
      document.getElementById(t.getAttribute('aria-controls')).hidden = !on;
    });
    if (focus) stabs[i].focus();
  };
  stabs.forEach((t, i) => {
    t.addEventListener('click', () => showStyles(i));
    t.addEventListener('keydown', e => {
      const d = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
      if (d) { e.preventDefault(); showStyles((i + d + stabs.length) % stabs.length, true); }
    });
  });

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

  // Templates: one recording through each, in turn until one is picked.
  const tv = $('#tplVideo'), tcap = $('#tplCap'), tlist = $('#tplList'), tbtns = $$('#tplList button');
  let tPicked = false, tStarted = false;
  const showTpl = (b, go) => {
    tbtns.forEach(x => x.setAttribute('aria-pressed', String(x === b)));
    b.style.setProperty('--t', 0);
    const name = b.querySelector('.t').textContent;
    tv.poster = `media/tpl-${b.dataset.t}.jpg`;
    tv.src = `media/tpl-${b.dataset.t}.mp4`;
    tv.setAttribute('aria-label', `Runnel with the ${name} template`);
    tcap.textContent = `Runnel with the ${name} template. Exported from the free version, so the mark is in the corner.`;
    if (go) play(tv);
  };
  const tTurns = turns(tlist, () => { tPicked = false; delete tv.dataset.held; play(tv); });
  tTurns.bind();
  follow(tv, tlist);
  tbtns.forEach(b => b.addEventListener('click', () => { tPicked = true; tTurns.stop(); delete tv.dataset.held; showTpl(b, true); }));
  tv.addEventListener('ended', () => {
    if (tPicked || calm) { tv.currentTime = 0; play(tv); return; }
    const i = tbtns.findIndex(b => b.getAttribute('aria-pressed') === 'true');
    showTpl(tbtns[(i + 1) % tbtns.length], true);
  });
  seen(tv, on => {
    if (!on) return tv.pause();
    if (!tStarted) { tStarted = true; showTpl(tbtns.find(b => b.getAttribute('aria-pressed') === 'true') || tbtns[0], auto); }
    else if (auto) play(tv);
  });
  if (calm) { tv.controls = true; tv.loop = true; tlist.classList.remove('auto'); }

  // Shapes: four cuts of one recording, started together.
  const shapes = $$('#shapesRow video');
  const lead = shapes[0];
  seen($('#shapesRow'), on => shapes.forEach(v => {
    if (!on) return v.pause();
    if (calm) { load(v); v.controls = true; return; }
    if (!auto) return;
    load(v);
    if (v !== lead && lead.readyState > 0) v.currentTime = lead.currentTime;
    play(v);
  }), .2);

  // Edit: one monitor; it plays the features in turn until you pick one.
  const ev = $('#editVideo'), ecap = $('#editCap'), elist = $('#tracks'), ebtns = $$('#tracks button');
  let picked = false;
  const showEdit = (b, go) => {
    ebtns.forEach(x => x.setAttribute('aria-pressed', String(x === b)));
    b.style.setProperty('--t', 0);
    ev.poster = `media/feat-${b.dataset.v}.jpg`;
    ev.src = `media/feat-${b.dataset.v}.mp4`;
    ev.setAttribute('aria-label', b.dataset.a);
    ecap.textContent = b.dataset.a;
    if (go) play(ev);
  };
  const eTurns = turns(elist, () => { picked = false; delete ev.dataset.held; play(ev); });
  eTurns.bind();
  follow(ev, elist);
  ebtns.forEach(b => b.addEventListener('click', () => { picked = true; eTurns.stop(); delete ev.dataset.held; showEdit(b, true); }));
  ev.addEventListener('ended', () => {
    if (picked || calm) { ev.currentTime = 0; play(ev); return; }
    const i = ebtns.findIndex(b => b.getAttribute('aria-pressed') === 'true');
    showEdit(ebtns[(i + 1) % ebtns.length], true);
  });
  let eStarted = false;
  seen(ev, on => {
    if (!on) return ev.pause();
    if (!eStarted) { eStarted = true; showEdit(ebtns[0], auto); }
    else if (auto) play(ev);
  });
  if (calm) { ev.controls = true; ev.loop = true; elist.classList.remove('auto'); }

  // Speed: replay the exports against the clock, or skip to the result.
  const rb = $('#raceBtn'), clock = $('#raceClock'), fills = $$('#race .bar i'), vals = $$('#race .val');
  const END = 15.5;
  let raf = 0, racing = false;
  const finish = () => {
    cancelAnimationFrame(raf);
    racing = false;
    fills.forEach(f => { f.style.transition = 'none'; f.style.width = (+f.dataset.v / 16 * 100) + '%'; });
    vals.forEach(el => { el.textContent = (+el.dataset.v).toFixed(1) + ' s'; });
    clock.textContent = fmt(END);
    rb.textContent = 'Run again';
  };
  rb.addEventListener('click', () => {
    if (racing) { finish(); return; }
    cancelAnimationFrame(raf);
    fills.forEach(f => { f.style.transition = 'none'; f.style.width = '0%'; });
    void rb.offsetWidth;
    fills.forEach(f => { const v = +f.dataset.v; f.style.transition = `width ${v}s linear`; f.style.width = (v / 16 * 100) + '%'; });
    racing = true; rb.textContent = 'Skip to the end';
    const t0 = performance.now();
    const step = n => {
      const t = Math.min((n - t0) / 1000, END);
      clock.textContent = fmt(t);
      vals.forEach(el => { el.textContent = Math.min(t, +el.dataset.v).toFixed(1) + ' s'; });
      if (t < END) raf = requestAnimationFrame(step); else finish();
    };
    raf = requestAnimationFrame(step);
  });

  // Closer orbit holds still for reduced motion.
  if (calm) { const o = $('#orbit'); if (o.pauseAnimations) o.pauseAnimations(); }

  // The film plays while it is on screen.
  const film = $('#filmVideo');
  if (calm) { load(film); film.controls = true; }
  else seen(film, on => { if (!on) film.pause(); else if (auto) { load(film); play(film); } }, .3);

  // Copy buttons: the command beside them. Where the clipboard is refused, the text is selected instead.
  $$('.copy').forEach(b => b.addEventListener('click', async () => {
    const source = document.getElementById(b.dataset.copy);
    try { await navigator.clipboard.writeText(source.textContent); b.textContent = 'Copied'; }
    catch { const r = document.createRange(); r.selectNodeContents(source); const s = getSelection(); s.removeAllRanges(); s.addRange(r); b.textContent = 'Selected'; }
    setTimeout(() => { b.textContent = 'Copy'; }, 1600);
  }));

  // Dock: one equal clip per section, a playhead that crosses each clip as you read its section, and
  // the download in reach. It arrives once the hero's monitors have been seen.
  const dock = $('.dock'), track = $('#track'), links = $$('#track a'), head = $('#head'), dockNow = $('#dockNow'), stage = $('#stage');
  const secs = links.map(a => document.querySelector(a.getAttribute('href')));
  let starts = [], ends = [], total = 1, reveal = 0, queued = false;
  const measure = () => {
    total = document.documentElement.scrollHeight;
    starts = secs.map((s, i) => i === 0 ? 0 : s.getBoundingClientRect().top + scrollY);
    ends = starts.map((s, i) => i < starts.length - 1 ? starts[i + 1] : total);
    reveal = stage.getBoundingClientRect().bottom + scrollY;
  };
  const update = () => {
    queued = false;
    const max = total - innerHeight;
    const p = max > 0 ? clamp(scrollY / max, 0, 1) : 0;
    const y = p * total;
    let i = starts.findIndex((s, k) => y >= s && y < ends[k]);
    if (i < 0) i = links.length - 1;
    const frac = clamp((y - starts[i]) / Math.max(1, ends[i] - starts[i]), 0, 1);
    head.style.left = ((i + frac) / links.length * 100) + '%';
    track.style.setProperty('--p', p.toFixed(4));
    links.forEach((a, k) => {
      a.classList.toggle('on', k === i);
      if (k === i) a.setAttribute('aria-current', 'location'); else a.removeAttribute('aria-current');
    });
    dockNow.textContent = links[i].textContent;
    dock.classList.toggle('on', scrollY > 120 && scrollY + innerHeight - 90 > reveal);
  };
  // The top bar tucks away while scrolling down and returns on any scroll up.
  const bar = $('.top');
  let lastY = scrollY;
  addEventListener('scroll', () => {
    const y = scrollY, d = y - lastY;
    if (Math.abs(d) < 6) return;
    bar.classList.toggle('tuck', d > 0 && y > 160);
    lastY = y;
  }, { passive: true });
  const queue = () => { if (!queued) { queued = true; requestAnimationFrame(update); } };
  addEventListener('scroll', queue, { passive: true });
  addEventListener('resize', () => { measure(); queue(); });
  if ('ResizeObserver' in window) new ResizeObserver(() => { measure(); queue(); }).observe(document.body);
  measure(); update();
})();
