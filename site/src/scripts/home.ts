import { canAutoplay, hasIO, loadVideo, reducedMotion } from './common';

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

// ── Loops: the app and the device cards play only while they are on screen. ──
if (hasIO) {
  const loopIO = new IntersectionObserver(
    (entries) => entries.forEach((entry) => {
      const video = entry.target as HTMLVideoElement;
      if (!entry.isIntersecting) { video.pause(); return; }
      if (!canAutoplay()) return;
      loadVideo(video);
      video.play().catch(() => {});
    }),
    { threshold: 0.25 },
  );
  document.querySelectorAll('video[data-loop]').forEach((v) => loopIO.observe(v));
}

// ── Nav: hairline once the page scrolls. ──
const nav = document.getElementById('nav');
if (nav) {
  const syncNav = () => nav.classList.toggle('is-scrolled', scrollY > 4);
  addEventListener('scroll', syncNav, { passive: true });
  syncNav();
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
