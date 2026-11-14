// Orbito landing page: hero playback, the motion and look pickers, and clips that play while on screen.
(() => {
  const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const play = v => v.play().catch(() => {});
  const load = v => { if (!v.src && v.dataset.src) v.src = v.dataset.src; };
  const watch = (el, fn, threshold = .35) => {
    if (!('IntersectionObserver' in window)) return fn(true);
    new IntersectionObserver(([e]) => fn(e.isIntersecting), { threshold }).observe(el);
  };

  // Hero: a 4:5 cut on narrow screens, 16:9 otherwise. The plain recording beside it keeps the same time.
  const hero = document.getElementById('heroVideo');
  const raw = document.getElementById('rawVideo');
  const toggle = document.getElementById('heroToggle');
  const dot = document.getElementById('heroDot');
  const tall = matchMedia('(max-width: 600px)').matches;
  hero.poster = tall ? 'media/hero-tall-poster.jpg' : 'media/hero-poster.jpg';
  hero.src = tall ? 'media/hero-tall.mp4' : 'media/hero.mp4';

  const showState = () => {
    toggle.classList.toggle('paused', hero.paused);
    toggle.setAttribute('aria-label', hero.paused ? 'Play video' : 'Pause video');
    hero.paused ? raw.pause() : play(raw);
  };
  toggle.addEventListener('click', () => { hero.paused ? play(hero) : hero.pause(); });
  hero.addEventListener('play', showState);
  hero.addEventListener('pause', showState);
  if (!calm) play(hero);
  showState();

  const tick = () => {
    if (hero.duration) {
      dot.style.left = (100 * hero.currentTime / hero.duration) + '%';
      if (raw.readyState > 1 && Math.abs(raw.currentTime - hero.currentTime) > .25) raw.currentTime = hero.currentTime;
    }
    requestAnimationFrame(tick);
  };
  requestAnimationFrame(tick);

  // Motion picker: each button swaps in that motion's render.
  const motion = document.getElementById('motionVideo');
  const motionButtons = [...document.querySelectorAll('.picker button')];
  const showMotion = (name, go) => {
    motionButtons.forEach(b => b.setAttribute('aria-pressed', String(b.dataset.m === name)));
    motion.poster = `media/motion-${name}.jpg`;
    motion.src = `media/motion-${name}.mp4`;
    if (go) play(motion);
  };
  motionButtons.forEach(b => b.addEventListener('click', () => showMotion(b.dataset.m, true)));
  let motionStarted = false;
  watch(motion, on => {
    if (!on) return motion.pause();
    if (!motionStarted) { motionStarted = true; showMotion('float', !calm); }
    else if (!calm) play(motion);
  });
  if (calm) motion.controls = true;

  // Looks: rest the pointer on a look to preview it, as in the app. Click or focus keeps it.
  const lookButtons = [...document.querySelectorAll('.look-list button')];
  const lookImages = [...document.querySelectorAll('.look-stage img')];
  let chosen = 'studio';
  // A hover only swaps the picture; the list stays put so nothing moves under the pointer.
  const showLook = (name, keep) => {
    lookImages.forEach(i => i.classList.toggle('on', i.dataset.look === name));
    if (keep) lookButtons.forEach(b => b.setAttribute('aria-pressed', String(b.dataset.look === name)));
  };
  lookButtons.forEach(b => {
    const name = b.dataset.look;
    b.addEventListener('click', () => { chosen = name; showLook(name, true); });
    b.addEventListener('focus', () => { chosen = name; showLook(name, true); });
    b.addEventListener('pointerenter', e => { if (e.pointerType === 'mouse') showLook(name); });
    b.addEventListener('pointerleave', e => { if (e.pointerType === 'mouse') showLook(chosen); });
  });

  // Formats: four cuts of one recording, started together so they stay in step.
  const shapes = [...document.querySelectorAll('#shapes video')];
  if (shapes.length) {
    const lead = shapes[0];
    watch(document.getElementById('shapes'), on => {
      shapes.forEach(v => {
        if (!on) return v.pause();
        load(v);
        if (calm) { v.controls = true; return; }
        if (v !== lead) v.currentTime = lead.currentTime;
        play(v);
      });
    }, .2);
    lead.addEventListener('seeked', () => shapes.forEach(v => { if (v !== lead && Math.abs(v.currentTime - lead.currentTime) > .3) v.currentTime = lead.currentTime; }));
  }

  // Feature clips play only while they are on screen.
  document.querySelectorAll('video[data-auto]').forEach(v => {
    if (calm) { load(v); v.controls = true; return; }
    watch(v, on => { if (on) { load(v); play(v); } else v.pause(); }, .5);
  });
})();
