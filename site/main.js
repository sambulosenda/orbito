// Bezelcut landing page interactions: the shape
// frame and template stage, lazy viewport video playback, step switcher, sticky nav + accessible
// mobile drawer, MCP command copy, and mobile Mac link sharing.
(() => {
  const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
  const net = navigator.connection;
  const frugal = !!net && (net.saveData || /(^|-)2g$|^3g$/.test(net.effectiveType || ''));
  const canAutoplay = () => !reducedMotion.matches && !frugal;

  const loadVideo = (v) => {
    if (v.dataset.src && !v.getAttribute('src')) {
      v.src = v.dataset.src;
    }
  };

  // Lazy-load and play looping preview videos only while visible on screen.
  const videos = [...document.querySelectorAll('video[data-auto]')];
  if ('IntersectionObserver' in window) {
    const preloadObserver = new IntersectionObserver((entries) => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        loadVideo(entry.target);
        preloadObserver.unobserve(entry.target);
      }
    }, { rootMargin: '600px 0px' });

    const playObserver = new IntersectionObserver((entries) => {
      for (const entry of entries) {
        const v = entry.target;
        if (entry.isIntersecting && canAutoplay()) {
          loadVideo(v);
          v.play().catch(() => {});
        } else {
          v.pause();
        }
      }
    }, { threshold: 0.25 });

    videos.forEach((v) => {
      preloadObserver.observe(v);
      playObserver.observe(v);
    });
  } else {
    videos.forEach((v) => {
      loadVideo(v);
      if (canAutoplay()) v.play().catch(() => {});
    });
  }

  // The agent session plays through once when it scrolls into view.
  const session = document.getElementById('session');
  if (session && 'IntersectionObserver' in window && !reducedMotion.matches) {
    session.classList.add('is-armed');
    const sessionObserver = new IntersectionObserver((entries) => {
      if (!entries.some((e) => e.isIntersecting)) return;
      session.classList.add('is-run');
      sessionObserver.disconnect();
    }, { threshold: 0.4 });
    sessionObserver.observe(session);
  }

  // Shapes: one frame that springs between the four export shapes.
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
        if (i === index && inView && canAutoplay()) {
          loadVideo(v);
          v.play().catch(() => {});
        } else {
          v.pause();
        }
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

    radios.forEach((b, i) => {
      b.addEventListener('click', () => { stopTour(); select(i); });
      b.addEventListener('keydown', (e) => {
        const delta = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
        if (!delta) return;
        e.preventDefault();
        stopTour();
        const next = (i + delta + radios.length) % radios.length;
        select(next);
        radios[next].focus();
      });
    });

    morph.classList.add('is-live');
    fit();
    addEventListener('resize', fit, { passive: true });
    if ('IntersectionObserver' in window) {
      new IntersectionObserver((entries) => {
        inView = entries[0].isIntersecting;
        playCurrent();
        // Until someone picks a shape, walk through the four once they are on screen.
        if (inView && timer === 0 && canAutoplay()) {
          timer = setInterval(() => select((index + 1) % radios.length), 3600);
        } else if (!inView && timer > 0) {
          clearInterval(timer);
          timer = 0;
        }
      }, { threshold: 0.4 }).observe(box);
    }
  }

  // Templates: twelve names, one stage.
  const reelStage = document.getElementById('reelStage');
  const reelTabs = [...document.querySelectorAll('#reelList [role="tab"]')];
  if (reelStage && reelTabs.length) {
    const poster = document.getElementById('reelPoster');
    const video = document.getElementById('reelVideo');
    const desc = document.getElementById('reelDesc');
    let index = 0;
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
      desc.textContent = tab.dataset.desc;
      play(byUser);
    };

    const hover = matchMedia('(hover: hover)');
    reelTabs.forEach((tab, i) => {
      tab.addEventListener('click', () => select(i, true));
      tab.addEventListener('pointerenter', (e) => {
        if (hover.matches && e.pointerType === 'mouse' && i !== index) select(i, false);
      });
      tab.addEventListener('keydown', (e) => {
        const delta = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 }[e.key];
        if (!delta) return;
        e.preventDefault();
        const next = (i + delta + reelTabs.length) % reelTabs.length;
        select(next, true);
        reelTabs[next].focus();
      });
    });

    if ('IntersectionObserver' in window) {
      new IntersectionObserver((entries) => {
        inView = entries[0].isIntersecting;
        if (inView) play(false);
        else video.pause();
      }, { threshold: 0.3 }).observe(reelStage);
    } else {
      inView = true;
    }
  }

  // Sticky scrolled nav + accessible mobile drawer menu with focus trap.
  const stickyNav = document.getElementById('stickyNav');
  const heroBand = document.getElementById('top');
  if (stickyNav && heroBand) {
    const focusables = [...stickyNav.querySelectorAll('a, button')];
    const syncSticky = (show) => {
      stickyNav.classList.toggle('is-visible', show);
      stickyNav.setAttribute('aria-hidden', String(!show));
      focusables.forEach((el) => { el.tabIndex = show ? 0 : -1; });
    };
    if ('IntersectionObserver' in window) {
      new IntersectionObserver((entries) => {
        syncSticky(!entries[0].isIntersecting);
      }, { threshold: 0, rootMargin: '-80px 0px 0px 0px' }).observe(heroBand);
    } else {
      addEventListener('scroll', () => syncSticky(scrollY > 560), { passive: true });
    }
  }

  const mobileMenu = document.getElementById('mobileMenu');
  const menuToggles = [...document.querySelectorAll('[data-menu-toggle]')];
  if (mobileMenu && menuToggles.length) {
    let lastToggle = null;
    let closeTimer = 0;
    const getDrawerFocusables = () => [...mobileMenu.querySelectorAll('a[href], button:not([disabled])')];

    const setMenu = (open, trigger) => {
      clearTimeout(closeTimer);
      if (open) {
        lastToggle = trigger || document.activeElement;
        mobileMenu.hidden = false;
        void mobileMenu.offsetWidth;
        mobileMenu.classList.add('is-open');
        document.body.style.overflow = 'hidden';
        menuToggles.forEach((btn) => btn.setAttribute('aria-expanded', 'true'));
        const closeControl = mobileMenu.querySelector('.menu-close') || getDrawerFocusables()[0];
        if (closeControl) closeControl.focus();
      } else {
        mobileMenu.classList.remove('is-open');
        document.body.style.overflow = '';
        menuToggles.forEach((btn) => btn.setAttribute('aria-expanded', 'false'));
        const delay = reducedMotion.matches ? 0 : 320;
        closeTimer = setTimeout(() => { mobileMenu.hidden = true; }, delay);
        if (lastToggle && typeof lastToggle.focus === 'function') {
          lastToggle.focus();
          lastToggle = null;
        }
      }
    };

    menuToggles.forEach((btn) => btn.addEventListener('click', () => setMenu(mobileMenu.hidden, btn)));
    mobileMenu.querySelectorAll('[data-menu-close]').forEach((el) => {
      el.addEventListener('click', () => setMenu(false));
    });
    mobileMenu.addEventListener('click', (e) => {
      if (e.target === mobileMenu) setMenu(false);
    });
    addEventListener('keydown', (e) => {
      if (mobileMenu.hidden) return;
      if (e.key === 'Escape') {
        setMenu(false);
        return;
      }
      if (e.key === 'Tab') {
        const items = getDrawerFocusables();
        if (!items.length) return;
        const first = items[0];
        const last = items[items.length - 1];
        if (e.shiftKey && document.activeElement === first) {
          e.preventDefault();
          last.focus();
        } else if (!e.shiftKey && document.activeElement === last) {
          e.preventDefault();
          first.focus();
        }
      }
    });
  }

  // Section 2: Interactive 3-step switcher.
  const stepTabs = [...document.querySelectorAll('.step-item[role="tab"]')];
  const howShot = document.getElementById('howShot');
  const howPanel = document.getElementById('howPanel');

  if (stepTabs.length && howShot) {
    const selectStep = (index) => {
      const target = stepTabs[index];
      stepTabs.forEach((tab, i) => {
        const selected = i === index;
        tab.setAttribute('aria-selected', String(selected));
        tab.tabIndex = selected ? 0 : -1;
      });
      if (howPanel && target.id) {
        howPanel.setAttribute('aria-labelledby', target.id);
      }

      const nextSrc = target.dataset.img;
      const nextAlt = target.dataset.alt || '';
      if (!nextSrc || howShot.getAttribute('src') === nextSrc) return;

      const preloader = new Image();
      preloader.src = nextSrc;
      howShot.classList.add('is-swapping');

      const swap = () => {
        howShot.src = nextSrc;
        howShot.alt = nextAlt;
        howShot.classList.remove('is-swapping');
      };

      const delay = reducedMotion.matches ? Promise.resolve() : new Promise((r) => setTimeout(r, 140));
      delay.then(() => preloader.decode().catch(() => {})).then(swap);
    };

    stepTabs.forEach((tab, i) => {
      tab.tabIndex = tab.getAttribute('aria-selected') === 'true' ? 0 : -1;
      tab.addEventListener('click', () => selectStep(i));
      tab.addEventListener('keydown', (e) => {
        const delta = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 }[e.key];
        if (!delta) return;
        e.preventDefault();
        const next = (i + delta + stepTabs.length) % stepTabs.length;
        selectStep(next);
        stepTabs[next].focus();
      });
    });
  }

  // Section 5: Copy MCP command.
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

  // Handheld devices cannot install the Mac DMG: turn download links into "Send to my Mac".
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
        try { await navigator.share(shareData); return; }
        catch (err) { if (err.name === 'AbortError') return; }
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
      a.addEventListener('click', (e) => {
        e.preventDefault();
        sendToMac(a);
      });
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

// Show the Product Hunt launch banner only when arriving from Product Hunt (?ref=producthunt / ?ph).
(() => {
  const banner = document.getElementById('phBanner');
  if (!banner) return;
  const params = new URLSearchParams(location.search);
  const fromPH = params.get('ref') === 'producthunt'
    || params.get('utm_source') === 'producthunt'
    || params.has('ph');
  try {
    if (fromPH) sessionStorage.setItem('orbito_ph', '1');
    const dismissed = sessionStorage.getItem('orbito_ph_dismissed') === '1';
    if (!dismissed && (fromPH || sessionStorage.getItem('orbito_ph') === '1')) {
      banner.hidden = false;
    }
  } catch {
    if (fromPH) banner.hidden = false;
  }

  const closeBtn = document.getElementById('phClose');
  if (closeBtn) {
    closeBtn.addEventListener('click', () => {
      banner.hidden = true;
      try { sessionStorage.setItem('orbito_ph_dismissed', '1'); } catch {}
    });
  }

  banner.querySelectorAll('[data-copy-code]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const code = btn.dataset.copyCode;
      try {
        await navigator.clipboard.writeText(code);
        btn.textContent = 'Copied!';
      } catch {
        btn.textContent = code;
      }
      setTimeout(() => { btn.textContent = code; }, 1600);
    });
  });
})();
