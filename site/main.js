// Orbito landing page interactions: live hero loop + full-film modal, template hover/tap previews,
// lazy viewport video playback, step switcher, template carousel, sticky nav + mobile menu,
// MCP command copy, and mobile Mac link sharing.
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

  // Hero launch film: keeps crisp poster until seeked past the intro card, then loops the
  // active 3D phone + tap-zoom portion smoothly; clicking opens the full 12-second film modal.
  const heroFilmFrame = document.getElementById('heroFilmFrame');
  const heroFilm = document.getElementById('heroFilm');
  const watchBtn = document.getElementById('watchFilmBtn');
  const modal = document.getElementById('filmModal');
  const closeBtn = document.getElementById('closeModal');
  const modalVideo = document.getElementById('modalVideo');

  if (heroFilmFrame && heroFilm) {
    const startAt = Number(heroFilm.dataset.start || 2.2);
    const endAt = Number(heroFilm.dataset.end || 10.6);
    let heroReady = false;
    let heroInView = true;

    const startHeroLoop = () => {
      if (!canAutoplay() || (modal && modal.open)) return;
      loadVideo(heroFilm);
      if (heroReady) {
        heroFilm.play().catch(() => {});
        return;
      }
      const begin = () => {
        const reveal = () => {
          heroReady = true;
          if (!heroInView || (modal && modal.open)) return;
          heroFilm.play().then(() => {
            heroFilmFrame.classList.add('is-playing');
          }).catch(() => {});
        };
        if (Math.abs(heroFilm.currentTime - startAt) < 0.15) reveal();
        else {
          heroFilm.addEventListener('seeked', reveal, { once: true });
          heroFilm.currentTime = startAt;
        }
      };
      if (heroFilm.readyState >= 1) begin();
      else heroFilm.addEventListener('loadedmetadata', begin, { once: true });
    };

    heroFilm.addEventListener('timeupdate', () => {
      if (heroFilm.currentTime >= endAt) {
        heroFilm.currentTime = startAt;
      }
    });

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
    const openModal = () => {
      if (!modalVideo.getAttribute('src')) modalVideo.src = 'media/film.mp4';
      modalVideo.currentTime = 0;
      if (heroFilm) heroFilm.pause();
      modal.showModal();
      modalVideo.play().catch(() => {});
    };

    const closeModal = () => {
      modalVideo.pause();
      if (modal.open) modal.close();
      if (heroFilm && canAutoplay()) heroFilm.play().catch(() => {});
    };

    if (watchBtn) watchBtn.addEventListener('click', (e) => { e.stopPropagation(); openModal(); });
    if (heroFilmFrame) heroFilmFrame.addEventListener('click', openModal);
    if (closeBtn) closeBtn.addEventListener('click', closeModal);
    modal.addEventListener('click', (e) => {
      if (e.target === modal) closeModal();
    });
    modal.addEventListener('close', () => {
      modalVideo.pause();
      if (heroFilm && canAutoplay()) heroFilm.play().catch(() => {});
    });
  }

  // Template cards: crisp poster + play badge at rest, live video starting past intro frames on hover/tap.
  document.querySelectorAll('[data-hover-video]').forEach((card) => {
    const v = card.querySelector('video');
    if (!v) return;
    const startAt = Number(v.dataset.start || 0.5);
    let seeking = false;
    let active = false;

    const playCard = () => {
      if (reducedMotion.matches) return;
      active = true;
      loadVideo(v);
      const go = () => {
        if (!active) return;
        const launch = () => {
          if (!active) return;
          v.play().then(() => {
            if (active) card.classList.add('is-playing');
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
      v.pause();
      card.classList.remove('is-playing');
    };

    card.addEventListener('mouseenter', playCard);
    card.addEventListener('mouseleave', stopCard);
    card.addEventListener('click', () => {
      if (card.classList.contains('is-playing')) stopCard();
      else playCard();
    });
  });

  // Sticky scrolled nav + mobile drawer menu.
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
    const setMenu = (open) => {
      mobileMenu.hidden = !open;
      document.body.style.overflow = open ? 'hidden' : '';
      menuToggles.forEach((btn) => btn.setAttribute('aria-expanded', String(open)));
    };
    menuToggles.forEach((btn) => btn.addEventListener('click', () => setMenu(mobileMenu.hidden)));
    mobileMenu.querySelectorAll('[data-menu-close]').forEach((el) => {
      el.addEventListener('click', () => setMenu(false));
    });
    mobileMenu.addEventListener('click', (e) => {
      if (e.target === mobileMenu) setMenu(false);
    });
    addEventListener('keydown', (e) => {
      if (e.key === 'Escape' && !mobileMenu.hidden) setMenu(false);
    });
  }

  // Section 2: Interactive 3-step switcher.
  const stepTabs = [...document.querySelectorAll('.step-item[role="tab"]')];
  const howShot = document.getElementById('howShot');

  if (stepTabs.length && howShot) {
    const selectStep = (index) => {
      const target = stepTabs[index];
      stepTabs.forEach((tab, i) => {
        const selected = i === index;
        tab.setAttribute('aria-selected', String(selected));
        tab.tabIndex = selected ? 0 : -1;
      });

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
