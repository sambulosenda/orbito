// Orbito landing page interactions: live hero loop + full-film modal, template hover/tap/keyboard
// previews, lazy viewport video playback, step switcher, template carousel, sticky nav + accessible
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

  // Hero launch loop: defers loading hero-loop.mp4 until after page load so LCP film-poster.webp
  // renders with full bandwidth, then loops natively; clicking opens the full 12-second film modal.
  const heroFilmFrame = document.getElementById('heroFilmFrame');
  const heroFilm = document.getElementById('heroFilm');
  const heroRaw = document.getElementById('heroRaw');
  const watchBtn = document.getElementById('watchFilmBtn');
  const modal = document.getElementById('filmModal');
  const closeBtn = document.getElementById('closeModal');
  const modalVideo = document.getElementById('modalVideo');

  if (heroFilmFrame && heroFilm) {
    let heroInView = true;
    let pageLoaded = document.readyState === 'complete';

    const startHeroLoop = () => {
      if (!pageLoaded || !heroInView || !canAutoplay() || (modal && modal.open)) return;
      loadVideo(heroFilm);
      heroFilm.play().then(() => {
        heroFilmFrame.classList.add('is-playing');
      }).catch(() => {});
    };

    if (!pageLoaded) {
      addEventListener('load', () => {
        pageLoaded = true;
        startHeroLoop();
      }, { once: true });
    }

    if ('IntersectionObserver' in window) {
      new IntersectionObserver((entries) => {
        heroInView = entries[0].isIntersecting;
        if (heroInView) startHeroLoop();
        else heroFilm.pause();
      }, { threshold: 0.2 }).observe(heroFilmFrame);
    } else {
      startHeroLoop();
    }
  }

  if (modal && modalVideo) {
    let opener = null;

    const openModal = (trigger) => {
      opener = trigger || document.activeElement;
      if (!modalVideo.getAttribute('src')) modalVideo.src = '/media/film.mp4';
      modalVideo.currentTime = 0;
      if (heroFilm) heroFilm.pause();
      if (heroRaw) heroRaw.pause();
      modal.showModal();
      modalVideo.play().catch(() => {});
    };

    const resumeHero = () => {
      modalVideo.pause();
      if (heroFilm && canAutoplay()) heroFilm.play().catch(() => {});
      if (heroRaw && canAutoplay()) heroRaw.play().catch(() => {});
      if (opener && typeof opener.focus === 'function') opener.focus();
      opener = null;
    };

    const closeModal = () => {
      if (modal.open) modal.close();
      else resumeHero();
    };

    if (watchBtn) watchBtn.addEventListener('click', (e) => { e.stopPropagation(); openModal(watchBtn); });
    if (heroFilmFrame) heroFilmFrame.addEventListener('click', () => openModal(watchBtn));
    if (closeBtn) closeBtn.addEventListener('click', closeModal);
    modal.addEventListener('click', (e) => {
      if (e.target === modal) closeModal();
    });
    modal.addEventListener('close', resumeHero);
  }

  // Template cards: crisp poster + play badge at rest, live video on hover, tap, or keyboard press.
  document.querySelectorAll('[data-hover-video]').forEach((card) => {
    const v = card.querySelector('video');
    const trigger = card.querySelector('.tpl-media');
    if (!v || !trigger) return;
    const startAt = Number(v.dataset.start || 0.5);
    let seeking = false;
    let active = false;
    let pinned = false;

    const syncPressed = (playing) => {
      trigger.setAttribute('aria-pressed', String(playing));
    };

    const playCard = ({ allowReducedMotion = false } = {}) => {
      if (reducedMotion.matches && !allowReducedMotion) return;
      active = true;
      loadVideo(v);
      const go = () => {
        if (!active) return;
        const launch = () => {
          if (!active) return;
          v.play().then(() => {
            if (active) {
              card.classList.add('is-playing');
              syncPressed(true);
            }
          }).catch(() => {});
        };
        if (v.currentTime < startAt && !seeking) {
          seeking = true;
          v.addEventListener('seeked', () => { seeking = false; launch(); }, { once: true });
          v.currentTime = startAt;
        } else {
          launch();
        }
      };
      if (v.readyState >= 1) go();
      else v.addEventListener('loadedmetadata', go, { once: true });
    };

    const stopCard = () => {
      active = false;
      pinned = false;
      v.pause();
      card.classList.remove('is-playing');
      syncPressed(false);
    };

    card.addEventListener('mouseenter', () => playCard());
    card.addEventListener('mouseleave', () => {
      if (!pinned) stopCard();
    });
    trigger.addEventListener('click', () => {
      if (card.classList.contains('is-playing')) {
        stopCard();
      } else {
        pinned = true;
        playCard({ allowReducedMotion: true });
      }
    });
  });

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
    const getDrawerFocusables = () => [...mobileMenu.querySelectorAll('a[href], button:not([disabled])')];

    const setMenu = (open, trigger) => {
      if (open) lastToggle = trigger || document.activeElement;
      mobileMenu.hidden = !open;
      document.body.style.overflow = open ? 'hidden' : '';
      menuToggles.forEach((btn) => btn.setAttribute('aria-expanded', String(open)));
      if (open) {
        const closeControl = mobileMenu.querySelector('.menu-close') || getDrawerFocusables()[0];
        if (closeControl) closeControl.focus();
      } else if (lastToggle && typeof lastToggle.focus === 'function') {
        lastToggle.focus();
        lastToggle = null;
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

  // Section 4: Templates horizontal carousel controls.
  const track = document.getElementById('tplTrack');
  const prevBtn = document.getElementById('tplPrev');
  const nextBtn = document.getElementById('tplNext');

  if (track && prevBtn && nextBtn) {
    const stepDistance = () => {
      const firstCard = track.querySelector('.tpl-card');
      return firstCard ? firstCard.getBoundingClientRect().width + 20 : 480;
    };

    const syncArrows = () => {
      const maxScroll = track.scrollWidth - track.clientWidth;
      const canPrev = track.scrollLeft > 4;
      const canNext = track.scrollLeft < maxScroll - 4;
      prevBtn.disabled = !canPrev;
      nextBtn.disabled = !canNext;
      prevBtn.classList.toggle('active', canPrev);
      nextBtn.classList.toggle('active', canNext);
    };

    prevBtn.addEventListener('click', () => {
      track.scrollBy({ left: -stepDistance(), behavior: reducedMotion.matches ? 'auto' : 'smooth' });
    });

    nextBtn.addEventListener('click', () => {
      track.scrollBy({ left: stepDistance(), behavior: reducedMotion.matches ? 'auto' : 'smooth' });
    });

    track.addEventListener('scroll', syncArrows, { passive: true });
    addEventListener('resize', syncArrows, { passive: true });
    syncArrows();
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
      title: 'Orbito',
      text: 'Orbito turns screen recordings into launch videos, on a Mac.',
      url: 'https://orbitostudio.app/',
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
        location.href = `mailto:?subject=${encodeURIComponent('Orbito, for my Mac')}&body=${encodeURIComponent(shareData.url)}`;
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
