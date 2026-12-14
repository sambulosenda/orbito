// Bezelcut, the Matte-inspired page (next.html): the scroll camera, lazy viewport video, the raw/cut
// toggle, shapes, templates, step switcher, nav + accessible drawer, copy buttons, Mac links on
// handhelds, the film and the Product Hunt banner. Everything but the camera mirrors main.js.
(() => {
  const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
  const net = navigator.connection;
  const frugal = !!net && (net.saveData || /(^|-)2g$|^3g$/.test(net.effectiveType || ''));
  const canAutoplay = () => !reducedMotion.matches && !frugal;
  const hasIO = 'IntersectionObserver' in window;

  const loadVideo = (v) => {
    if (v.dataset.src && !v.getAttribute('src')) v.src = v.dataset.src;
  };

  // Roving focus for tablists and radio groups: arrows move, the handler selects.
  const rove = (items, onPick) => {
    items.forEach((el, i) => {
      el.addEventListener('keydown', (e) => {
        const delta = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
        if (!delta) return;
        e.preventDefault();
        const next = (i + delta + items.length) % items.length;
        onPick(next, true);
        items[next].focus();
      });
    });
  };

  // ── The scroll camera: the page's scroll position is the playhead. ──
  const cam = document.getElementById('camera');
  const track = document.getElementById('camTrack');
  const canvas = document.getElementById('camCanvas');
  if (cam && track && canvas && canvas.getContext && !reducedMotion.matches) {
    const FRAMES = 82;            // every third frame of an 8.17 s, 30 fps render
    const SECONDS = 8.1;          // time of the last frame
    const panel = document.getElementById('camPanel');
    const fill = document.getElementById('camFill');
    const beats = [...document.querySelectorAll('#camBeats .beat')];
    const ctx = canvas.getContext('2d');
    const frames = new Array(FRAMES);
    let size = '1600';
    let target = 0;
    let shown = 0;
    let drawn = -1;
    let running = false;
    let inView = false;
    let started = false;

    const nearestLoaded = (i) => {
      for (let d = 0; d < FRAMES; d += 1) {
        if (frames[i - d]) return i - d;
        if (frames[i + d]) return i + d;
      }
      return -1;
    };

    const draw = (force) => {
      const i = nearestLoaded(Math.round(shown));
      if (i < 0 || (i === drawn && !force)) return;
      drawn = i;
      const img = frames[i];
      const cw = canvas.width;
      const ch = canvas.height;
      const scale = Math.max(cw / img.naturalWidth, ch / img.naturalHeight);
      const w = img.naturalWidth * scale;
      const h = img.naturalHeight * scale;
      const focus = parseFloat(getComputedStyle(panel).getPropertyValue('--focus-x')) || 0.5;
      ctx.drawImage(img, (cw - w) * focus, (ch - h) / 2, w, h);
    };

    const navH = () => parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--nav-h')) || 0;
    let pinTop = 0;
    const fit = () => {
      // Pinned, the panel sits centred in the space under the nav.
      const sticky = track.firstElementChild;
      pinTop = navH() + Math.max(0, (innerHeight - navH() - sticky.offsetHeight) / 2);
      cam.style.setProperty('--cam-top', `${pinTop}px`);
      const dpr = Math.min(devicePixelRatio || 1, 2);
      const box = canvas.getBoundingClientRect();
      canvas.width = Math.round(box.width * dpr);
      canvas.height = Math.round(box.height * dpr);
      // The frame size that is drawn: big screens and dense phones get the large set.
      const drawnWidth = Math.max(canvas.width, canvas.height * (16 / 9));
      size = !frugal && drawnWidth > 1100 ? '1600' : '960';
      draw(true);
    };

    const progress = () => {
      const r = track.getBoundingClientRect();
      const total = r.height - track.firstElementChild.offsetHeight;
      return total > 0 ? Math.min(1, Math.max(0, (pinTop - r.top) / total)) : 0;
    };

    const syncStory = (p) => {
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
      // Stop the loop once scrolling settles; a scroll event starts it again.
      clearTimeout(kick.idle);
      kick.idle = setTimeout(() => { running = false; }, 600);
    };

    const load = (i) => new Promise((resolve) => {
      const img = new Image();
      img.decoding = 'async';
      img.src = `/media/v3/scrub/${size}/${String(i + 1).padStart(3, '0')}.webp`;
      img.decode().then(() => {
        frames[i] = img;
        if (Math.abs(Math.round(shown) - i) < Math.abs(Math.round(shown) - drawn)) draw(false);
      }, () => {}).finally(resolve);
    });

    // Coarse first (every eighth frame), then fill in, a few at a time.
    const loadAll = async () => {
      if (started) return;
      started = true;
      const order = [];
      for (const step of [8, 4, 2, 1]) {
        for (let i = 0; i < FRAMES; i += step) if (!order.includes(i)) order.push(i);
      }
      const queue = order.slice();
      const worker = async () => {
        while (queue.length) await load(queue.shift());
      };
      await Promise.all([worker(), worker(), worker(), worker()]);
    };

    cam.classList.add('is-live');
    fit();
    load(0).then(() => draw(true));
    addEventListener('resize', () => { fit(); kick(); }, { passive: true });
    addEventListener('scroll', kick, { passive: true });

    const begin = () => (window.requestIdleCallback || setTimeout)(loadAll);
    if (document.readyState === 'complete') begin();
    else addEventListener('load', begin, { once: true });

    if (hasIO) {
      new IntersectionObserver((entries) => {
        inView = entries[0].isIntersecting;
        if (inView) { loadAll(); kick(); }
      }, { rootMargin: '200px 0px' }).observe(track);
    } else {
      inView = true;
    }
    kick();
  }

  // ── Looping previews play only while on screen. ──
  const videos = [...document.querySelectorAll('video[data-auto]')];
  if (hasIO) {
    const preload = new IntersectionObserver((entries) => {
      for (const e of entries) {
        if (!e.isIntersecting) continue;
        loadVideo(e.target);
        preload.unobserve(e.target);
      }
    }, { rootMargin: '600px 0px' });
    const player = new IntersectionObserver((entries) => {
      for (const e of entries) {
        const v = e.target;
        if (e.isIntersecting && canAutoplay()) { loadVideo(v); v.play().catch(() => {}); }
        else v.pause();
      }
    }, { threshold: 0.25 });
    videos.forEach((v) => { preload.observe(v); player.observe(v); });
  } else {
    videos.forEach((v) => { loadVideo(v); if (canAutoplay()) v.play().catch(() => {}); });
  }

  // ── The agent session plays through once when it scrolls into view. ──
  const session = document.getElementById('session');
  if (session && hasIO && !reducedMotion.matches) {
    session.classList.add('is-armed');
    const seen = new IntersectionObserver((entries) => {
      if (!entries.some((e) => e.isIntersecting)) return;
      session.classList.add('is-run');
      seen.disconnect();
    }, { threshold: 0.4 });
    seen.observe(session);
  }

  // ── Shapes: one frame that springs between the four export shapes. ──
  const morph = document.getElementById('morph');
  if (morph) {
    const box = morph.querySelector('.morph-box');
    const frame = document.getElementById('morphFrame');
    const clips = [...frame.querySelectorAll('video')];
    const radios = [...morph.querySelectorAll('[role="radio"]')];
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
        if (i === index && inView && canAutoplay()) { loadVideo(v); v.play().catch(() => {}); }
        else v.pause();
      });
    };
    const select = (i) => {
      index = i;
      radios.forEach((b, k) => {
        b.setAttribute('aria-checked', String(k === i));
        b.tabIndex = k === i ? 0 : -1;
      });
      clips.forEach((v, k) => v.classList.toggle('is-on', k === i));
      fit();
      playCurrent();
    };
    const stopTour = () => { clearInterval(timer); timer = -1; };

    radios.forEach((b, i) => b.addEventListener('click', () => { stopTour(); select(i); }));
    rove(radios, (i) => { stopTour(); select(i); });

    morph.classList.add('is-live');
    fit();
    addEventListener('resize', fit, { passive: true });
    if (hasIO) {
      new IntersectionObserver((entries) => {
        inView = entries[0].isIntersecting;
        playCurrent();
        // Until someone picks a shape, walk through the four while they are on screen.
        if (inView && timer === 0 && canAutoplay()) {
          timer = setInterval(() => select((index + 1) % radios.length), 3600);
        } else if (!inView && timer > 0) {
          clearInterval(timer);
          timer = 0;
        }
      }, { threshold: 0.4 }).observe(box);
    }
  }

  // ── Templates: twelve names, one stage. ──
  const reelStage = document.getElementById('reelStage');
  const reelTabs = [...document.querySelectorAll('#reelList [role="tab"]')];
  if (reelStage && reelTabs.length) {
    const poster = document.getElementById('reelPoster');
    const video = document.getElementById('reelVideo');
    const desc = document.getElementById('reelDesc');
    const count = document.getElementById('reelCount');
    let index = Math.max(0, reelTabs.findIndex((t) => t.getAttribute('aria-selected') === 'true'));
    let inView = false;
    let token = 0;

    const play = (force) => {
      if (!inView || !(force || canAutoplay())) return;
      const mine = token;
      const src = `/media/tpl-${reelTabs[index].dataset.slug}.mp4`;
      if (video.getAttribute('src') !== src) video.src = src;
      video.play().then(() => {
        if (mine === token) reelStage.classList.add('is-playing');
      }).catch(() => {});
    };
    const select = (i, byUser) => {
      if (i === index && byUser) { play(true); return; }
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
      poster.alt = `${tab.textContent.trim()} template preview: ${tab.dataset.desc}`;
      desc.textContent = tab.dataset.desc;
      if (count) count.textContent = `${i + 1} / ${reelTabs.length}`;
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
      new IntersectionObserver((entries) => {
        inView = entries[0].isIntersecting;
        if (inView) play(false);
        else video.pause();
      }, { threshold: 0.3 }).observe(reelStage);
    } else {
      inView = true;
    }
  }

  // ── Nav: a hairline once the page moves; the drawer traps focus. ──
  const nav = document.getElementById('nav');
  if (nav) {
    const syncNav = () => nav.classList.toggle('is-scrolled', scrollY > 4);
    addEventListener('scroll', syncNav, { passive: true });
    syncNav();
  }

  const mobileMenu = document.getElementById('mobileMenu');
  const menuToggles = [...document.querySelectorAll('[data-menu-toggle]')];
  if (mobileMenu && menuToggles.length) {
    let lastToggle = null;
    const focusables = () => [...mobileMenu.querySelectorAll('a[href], button:not([disabled])')];
    const setMenu = (open, trigger) => {
      if (open) lastToggle = trigger || document.activeElement;
      mobileMenu.hidden = !open;
      document.body.style.overflow = open ? 'hidden' : '';
      menuToggles.forEach((btn) => btn.setAttribute('aria-expanded', String(open)));
      if (open) {
        const close = mobileMenu.querySelector('.menu-close') || focusables()[0];
        if (close) close.focus();
      } else if (lastToggle && typeof lastToggle.focus === 'function') {
        lastToggle.focus();
        lastToggle = null;
      }
    };
    menuToggles.forEach((btn) => btn.addEventListener('click', () => setMenu(mobileMenu.hidden, btn)));
    mobileMenu.querySelectorAll('[data-menu-close]').forEach((el) => el.addEventListener('click', () => setMenu(false)));
    mobileMenu.addEventListener('click', (e) => { if (e.target === mobileMenu) setMenu(false); });
    addEventListener('keydown', (e) => {
      if (mobileMenu.hidden) return;
      if (e.key === 'Escape') { setMenu(false); return; }
      if (e.key !== 'Tab') return;
      const items = focusables();
      if (!items.length) return;
      const first = items[0];
      const last = items[items.length - 1];
      if (e.shiftKey && document.activeElement === first) { e.preventDefault(); last.focus(); }
      else if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first.focus(); }
    });
  }

  // ── How it works: three steps, one window. ──
  const stepTabs = [...document.querySelectorAll('.tabs [role="tab"]')];
  const howShot = document.getElementById('howShot');
  const howPanel = document.getElementById('howPanel');
  if (stepTabs.length && howShot) {
    const selectStep = (index) => {
      const tab = stepTabs[index];
      stepTabs.forEach((t, i) => {
        t.setAttribute('aria-selected', String(i === index));
        t.tabIndex = i === index ? 0 : -1;
      });
      if (howPanel && tab.id) howPanel.setAttribute('aria-labelledby', tab.id);
      const src = tab.dataset.img;
      if (!src || howShot.getAttribute('src') === src) return;
      const next = new Image();
      next.src = src;
      howShot.classList.add('is-swapping');
      const wait = reducedMotion.matches ? Promise.resolve() : new Promise((r) => setTimeout(r, 140));
      wait.then(() => next.decode().catch(() => {})).then(() => {
        howShot.src = src;
        howShot.alt = tab.dataset.alt || '';
        howShot.classList.remove('is-swapping');
      });
    };
    stepTabs.forEach((t, i) => {
      t.tabIndex = t.getAttribute('aria-selected') === 'true' ? 0 : -1;
      t.addEventListener('click', () => selectStep(i));
    });
    rove(stepTabs, selectStep);
  }

  // ── Copy the MCP command. ──
  document.querySelectorAll('[data-copy]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const el = document.getElementById(btn.dataset.copy);
      if (!el) return;
      const original = btn.textContent;
      try {
        await navigator.clipboard.writeText(el.textContent.trim());
        btn.textContent = 'Copied';
      } catch {
        btn.textContent = 'Select text';
      }
      setTimeout(() => { btn.textContent = original; }, 1600);
    });
  });

  // ── Handhelds can't install a Mac app: download links become "Send to my Mac". ──
  const isHandheld = /iPhone|iPad|iPod|Android/i.test(navigator.userAgent)
    || (navigator.maxTouchPoints > 1 && /Macintosh/.test(navigator.userAgent));
  if (isHandheld) {
    const shareData = {
      title: 'Bezelcut',
      text: 'Bezelcut turns screen recordings into launch videos, on a Mac.',
      url: 'https://bezelcut.com/',
    };
    const sendToMac = async (anchor) => {
      if (navigator.share) {
        try { await navigator.share(shareData); return; } catch (err) { if (err.name === 'AbortError') return; }
      }
      try {
        await navigator.clipboard.writeText(shareData.url);
        const label = anchor.querySelector('span') || anchor;
        const prev = label.textContent;
        label.textContent = 'Link copied';
        setTimeout(() => { label.textContent = prev; }, 1800);
      } catch {
        location.href = `mailto:?subject=${encodeURIComponent('Bezelcut, for my Mac')}&body=${encodeURIComponent(shareData.url)}`;
      }
    };
    document.querySelectorAll('[data-get]').forEach((a) => {
      const label = a.querySelector('span') || a;
      label.textContent = a.dataset.away || 'Send to my Mac';
      a.href = '/start';
      a.setAttribute('role', 'button');
      a.addEventListener('click', (e) => { e.preventDefault(); sendToMac(a); });
    });
    document.querySelectorAll('.away-note').forEach((p) => { p.hidden = false; });
  }
})();

// The full film plays with sound only when asked, then shows the browser's own controls.
(() => {
  const video = document.getElementById('filmVideo');
  const play = document.getElementById('filmPlay');
  if (!video || !play) return;
  play.addEventListener('click', () => {
    if (!video.getAttribute('src')) video.src = video.dataset.src;
    video.muted = false;
    video.controls = true;
    video.closest('.film-frame').classList.add('is-playing');
    video.play().catch(() => {});
    video.focus();
  });
})();

// ── The page timeline: one tick per section, a playhead that follows the scroll. ──
(() => {
  const bar = document.getElementById('tl');
  const cam = document.getElementById('camera');
  const foot = document.querySelector('footer');
  if (!bar || !cam) return;
  const fill = document.getElementById('tlFill');
  const now = document.getElementById('tlNow');
  const ticks = [...bar.querySelectorAll('.tl-track a')]
    .map((a) => ({ a, el: document.querySelector(a.getAttribute('href')), name: a.textContent.trim() }))
    .filter((t) => t.el);
  let queued = false;
  const draw = () => {
    queued = false;
    const y = window.scrollY;
    const vh = window.innerHeight;
    const max = Math.max(1, document.documentElement.scrollHeight - vh);
    const start = cam.offsetTop + cam.offsetHeight - vh * 0.6;   // the bar picks up where the camera's scrubber ends
    const span = Math.max(1, max - start);
    const at = (px) => Math.min(1, Math.max(0, (px - start) / span));
    const p = at(y);
    fill.style.width = (p * 100).toFixed(2) + '%';
    let current = ticks[0];
    for (const t of ticks) {
      const tp = at(t.el.getBoundingClientRect().top + y - vh * 0.35);
      t.a.style.left = (tp * 100).toFixed(2) + '%';
      const past = p >= tp - 0.0005;
      t.a.classList.toggle('is-past', past);
      if (past) current = t;
    }
    for (const t of ticks) t.a.classList.toggle('is-now', t === current);
    if (now && current) now.textContent = current.name;
    const footIn = foot ? foot.getBoundingClientRect().top < vh - 20 : false;
    bar.classList.toggle('is-on', y > start && !footIn);
  };
  const ask = () => { if (!queued) { queued = true; requestAnimationFrame(draw); } };
  window.addEventListener('scroll', ask, { passive: true });
  window.addEventListener('resize', ask);
  window.addEventListener('load', ask);
  draw();
})();

// The Product Hunt banner shows only for visitors from Product Hunt (?ref=producthunt / ?ph).
(() => {
  const banner = document.getElementById('phBanner');
  if (!banner) return;
  const params = new URLSearchParams(location.search);
  const fromPH = params.get('ref') === 'producthunt' || params.get('utm_source') === 'producthunt' || params.has('ph');
  try {
    if (fromPH) sessionStorage.setItem('orbito_ph', '1');
    const dismissed = sessionStorage.getItem('orbito_ph_dismissed') === '1';
    if (!dismissed && (fromPH || sessionStorage.getItem('orbito_ph') === '1')) banner.hidden = false;
  } catch {
    if (fromPH) banner.hidden = false;
  }
  const close = document.getElementById('phClose');
  if (close) {
    close.addEventListener('click', () => {
      banner.hidden = true;
      try { sessionStorage.setItem('orbito_ph_dismissed', '1'); } catch {}
    });
  }
  banner.querySelectorAll('[data-copy-code]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const code = btn.dataset.copyCode;
      try { await navigator.clipboard.writeText(code); btn.textContent = 'Copied!'; } catch { btn.textContent = code; }
      setTimeout(() => { btn.textContent = code; }, 1600);
    });
  });
})();
