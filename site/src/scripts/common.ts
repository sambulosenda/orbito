export const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
const navConn = (navigator as Navigator & { connection?: { saveData?: boolean; effectiveType?: string } }).connection;
export const frugal = !!navConn && (!!navConn.saveData || /(^|-)2g$|^3g$/.test(navConn.effectiveType || ''));
export const canAutoplay = () => !reducedMotion.matches && !frugal;
export const hasIO = 'IntersectionObserver' in window;

export const loadVideo = (v: HTMLVideoElement) => {
  if (v.dataset.src && !v.getAttribute('src')) {
    v.src = v.dataset.src;
  }
};

/** Roving focus for tablists and radio groups: arrow keys move and select. */
export const rove = (items: HTMLElement[], onPick: (index: number, byUser: boolean) => void) => {
  items.forEach((el, i) => {
    el.addEventListener('keydown', (e) => {
      const delta = ({ ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 } as Record<string, number>)[e.key];
      if (!delta) return;
      e.preventDefault();
      const next = (i + delta + items.length) % items.length;
      onPick(next, true);
      items[next].focus();
    });
  });
};

// Looping previews play only while on screen.
const videos = [...document.querySelectorAll<HTMLVideoElement>('video[data-auto]')];
if (videos.length) {
  if (hasIO) {
    const preload = new IntersectionObserver(
      (entries) => {
        for (const e of entries) {
          if (!e.isIntersecting) continue;
          loadVideo(e.target as HTMLVideoElement);
          preload.unobserve(e.target);
        }
      },
      { rootMargin: '600px 0px' },
    );
    const player = new IntersectionObserver(
      (entries) => {
        for (const e of entries) {
          const v = e.target as HTMLVideoElement;
          if (e.isIntersecting && canAutoplay()) {
            loadVideo(v);
            v.play().catch(() => {});
          } else {
            v.pause();
          }
        }
      },
      { threshold: 0.25 },
    );
    videos.forEach((v) => {
      preload.observe(v);
      player.observe(v);
    });
  } else {
    videos.forEach((v) => {
      loadVideo(v);
      if (canAutoplay()) v.play().catch(() => {});
    });
  }
}

// Accessible mobile drawer menu with focus trap.
const mobileMenu = document.getElementById('mobileMenu');
const menuToggles = [...document.querySelectorAll<HTMLButtonElement>('[data-menu-toggle]')];
if (mobileMenu && menuToggles.length) {
  let lastToggle: HTMLElement | null = null;
  let closeTimer = 0;
  const focusables = () =>
    [...mobileMenu.querySelectorAll<HTMLElement>('a[href], button:not([disabled])')];

  const setMenu = (open: boolean, trigger?: HTMLElement | null) => {
    window.clearTimeout(closeTimer);
    if (open) {
      lastToggle = trigger || (document.activeElement as HTMLElement | null);
      mobileMenu.hidden = false;
      void mobileMenu.offsetWidth;
      mobileMenu.classList.add('is-open');
      document.body.style.overflow = 'hidden';
      menuToggles.forEach((btn) => btn.setAttribute('aria-expanded', 'true'));
      const close = mobileMenu.querySelector<HTMLElement>('.menu-close') || focusables()[0];
      if (close) close.focus();
    } else {
      mobileMenu.classList.remove('is-open');
      document.body.style.overflow = '';
      menuToggles.forEach((btn) => btn.setAttribute('aria-expanded', 'false'));
      const delay = reducedMotion.matches ? 0 : 320;
      closeTimer = window.setTimeout(() => {
        mobileMenu.hidden = true;
      }, delay);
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
    if (e.key !== 'Tab') return;
    const items = focusables();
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
  });
}

// Copy buttons (e.g. MCP install command).
document.querySelectorAll<HTMLButtonElement>('[data-copy]').forEach((btn) => {
  btn.addEventListener('click', async () => {
    const id = btn.dataset.copy;
    const el = id ? document.getElementById(id) : null;
    if (!el) return;
    const original = btn.textContent;
    try {
      await navigator.clipboard.writeText((el.textContent || '').trim());
      btn.textContent = 'Copied';
    } catch {
      btn.textContent = 'Select text';
    }
    window.setTimeout(() => {
      btn.textContent = original;
    }, 1600);
  });
});

// Handhelds can't install a Mac DMG: download links become "Send to my Mac".
const isHandheld =
  /iPhone|iPad|iPod|Android/i.test(navigator.userAgent) ||
  (navigator.maxTouchPoints > 1 && /Macintosh/.test(navigator.userAgent));

if (isHandheld) {
  const shareData = {
    title: 'Bezelcut',
    text: 'Bezelcut turns screen recordings into launch videos, on a Mac.',
    url: 'https://bezelcut.com/',
  };

  const sendToMac = async (anchor: HTMLAnchorElement) => {
    if (navigator.share) {
      try {
        await navigator.share(shareData);
        return;
      } catch (err) {
        if ((err as Error).name === 'AbortError') return;
      }
    }
    try {
      await navigator.clipboard.writeText(shareData.url);
      const label = anchor.querySelector('span') || anchor;
      const prev = label.textContent;
      label.textContent = 'Link copied';
      window.setTimeout(() => {
        label.textContent = prev;
      }, 1800);
    } catch {
      location.href = `mailto:?subject=${encodeURIComponent('Bezelcut, for my Mac')}&body=${encodeURIComponent(shareData.url)}`;
    }
  };

  document.querySelectorAll<HTMLAnchorElement>('[data-get]').forEach((a) => {
    const label = a.querySelector('span') || a;
    label.textContent = a.dataset.away || 'Send to my Mac';
    a.href = '/start';
    a.setAttribute('role', 'button');
    a.addEventListener('click', (e) => {
      e.preventDefault();
      sendToMac(a);
    });
  });

  document.querySelectorAll<HTMLElement>('.away-note').forEach((p) => {
    p.hidden = false;
  });
}
