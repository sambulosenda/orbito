import { TURN } from '../data/turn';
import { frugal, reducedMotion } from './common';

// ── The hero: turntables of Bezelcut renders with an app on their screens. ──
//
// Each frame is a real render with the screen off. WebGL lays the picture over the glass with the
// camera the renderer used, so it lands on the display to the pixel. Files stay in the browser.

type Name = keyof typeof TURN;
type Mat = number[]; // 3 × 3, row by row
type Pic = { src: HTMLCanvasElement | HTMLVideoElement; w: number; h: number; fill: number[] };

const FRAMES = 180;
const STEP = 360 / FRAMES;
const REST = -26; // degrees; the poster is this frame

const mul = (a: Mat, b: Mat): Mat => {
  const o: Mat = [];
  for (let r = 0; r < 3; r += 1) for (let c = 0; c < 3; c += 1) o.push(a[r * 3] * b[c] + a[r * 3 + 1] * b[c + 3] + a[r * 3 + 2] * b[c + 6]);
  return o;
};
const invert = (m: Mat): Mat => {
  const [a, b, c, d, e, f, g, h, i] = m;
  const A = e * i - f * h;
  const B = f * g - d * i;
  const C = d * h - e * g;
  const det = a * A + b * B + c * C;
  return [A, c * h - b * i, b * f - c * e, B, a * i - c * g, c * d - a * f, C, b * g - a * h, a * e - b * d].map((v) => v / det);
};
const rad = (deg: number) => (deg * Math.PI) / 180;

/** Screen (0–1, y down) to cropped frame (0–1, y down) at a turn. */
const screenToFrame = (name: Name, deg: number): Mat => {
  const { lens, slide, w, h, top } = TURN[name];
  const [f, dist, cx, cy, tilt, zo, yo, yawOff, roll, lean, tall] = lens;
  const [a, b, r, l, t] = [deg + yawOff, tilt, roll, lean, deg].map(rad);
  const Rz = [Math.cos(r), -Math.sin(r), 0, Math.sin(r), Math.cos(r), 0, 0, 0, 1];
  const Rx = [1, 0, 0, 0, Math.cos(b), -Math.sin(b), 0, Math.sin(b), Math.cos(b)];
  const Ry = [Math.cos(a), 0, Math.sin(a), 0, 1, 0, -Math.sin(a), 0, Math.cos(a)];
  const plane = [1, 0, -0.5, 0, -tall * Math.cos(l), (tall / 2) * Math.cos(l) + yo, 0, -tall * Math.sin(l), (tall / 2) * Math.sin(l) + zo];
  const p = mul(mul(mul(Rz, Rx), Ry), plane);
  p[6] = -p[6];
  p[7] = -p[7];
  p[8] = dist - p[8];
  const left = Math.round(slide[0] + slide[1] * Math.sin(t) + slide[2] * Math.sin(2 * t) + slide[3] * Math.sin(3 * t) - w / 2);
  return mul([f / w, 0, (cx - left) / w, 0, -f / h, (cy - top) / h, 0, 0, 1], p);
};

const VERT = `#version 300 es
in vec2 a; out vec2 p;
void main(){ p = vec2(a.x, 1.0 - a.y); gl_Position = vec4(a * 2.0 - 1.0, 0.0, 1.0); }`;
const FRAG = `#version 300 es
precision highp float;
in vec2 p; out vec4 o;
uniform sampler2D plate, mask, pic;
uniform mat3 toScreen; uniform float lit; uniform vec4 fit; uniform vec3 fill;
void main(){
  vec4 b = texture(plate, p);
  vec3 h = toScreen * vec3(p, 1.0);
  vec2 s = h.xy / h.z;
  // The mask holds the distance to the glass's edge, so the edge stays smooth at any size or angle.
  float d = texture(mask, clamp(s, 0.0, 1.0)).r - 0.5;
  float m = clamp(d / max(fwidth(d), 1e-4) + 0.5, 0.0, 1.0);
  vec2 e = min(s, 1.0 - s) / max(fwidth(s), vec2(1e-5));
  m *= clamp(min(e.x, e.y) + 0.5, 0.0, 1.0) * lit;
  vec2 q = s * fit.xy + fit.zw;
  vec3 c = texture(pic, q).rgb;
  float inside = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);
  c = mix(fill, c, inside);
  o = vec4(b.rgb * (1.0 - m * c) + c * m, b.a);
}`;

const stage = document.getElementById('hx');
const box = document.getElementById('hxDevice');
const canvas = document.getElementById('hxCanvas') as HTMLCanvasElement | null;
const gl = canvas?.getContext('webgl2', { alpha: true, premultipliedAlpha: true, antialias: false });

if (stage && box && canvas && gl) {
  const compile = (type: number, src: string) => {
    const s = gl.createShader(type)!;
    gl.shaderSource(s, src);
    gl.compileShader(s);
    return s;
  };
  const prog = gl.createProgram()!;
  gl.attachShader(prog, compile(gl.VERTEX_SHADER, VERT));
  gl.attachShader(prog, compile(gl.FRAGMENT_SHADER, FRAG));
  gl.linkProgram(prog);
  gl.useProgram(prog);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([0, 0, 1, 0, 0, 1, 1, 1]), gl.STATIC_DRAW);
  const loc = gl.getAttribLocation(prog, 'a');
  gl.enableVertexAttribArray(loc);
  gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
  const U = (n: string) => gl.getUniformLocation(prog, n);
  const [uTo, uLit, uFit, uFill] = ['toScreen', 'lit', 'fit', 'fill'].map(U);
  ['plate', 'mask', 'pic'].forEach((name, unit) => {
    gl.activeTexture(gl.TEXTURE0 + unit);
    gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
    for (const k of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T]) gl.texParameteri(gl.TEXTURE_2D, k, gl.CLAMP_TO_EDGE);
    gl.uniform1i(U(name), unit);
  });
  const aniso = gl.getExtension('EXT_texture_filter_anisotropic');
  if (aniso) gl.texParameterf(gl.TEXTURE_2D, aniso.TEXTURE_MAX_ANISOTROPY_EXT, 8);
  const upload = (unit: number, src: TexImageSource, mips: boolean) => {
    gl.activeTexture(gl.TEXTURE0 + unit);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, src);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, mips ? gl.LINEAR_MIPMAP_LINEAR : gl.LINEAR);
    if (mips) gl.generateMipmap(gl.TEXTURE_2D);
  };

  // ── Frames: small files kept per device, decoded a few at a time around the one on show. ──
  const wrap = (i: number) => ((i % FRAMES) + FRAMES) % FRAMES;
  const gap = (a: number, b: number) => Math.min(wrap(a - b), wrap(b - a));
  const nearest = (i: number, has: (k: number) => boolean) => {
    for (let d = 0; d <= FRAMES / 2; d += 1) {
      if (has(wrap(i + d))) return wrap(i + d);
      if (has(wrap(i - d))) return wrap(i - d);
    }
    return -1;
  };
  const all = [...Array(FRAMES).keys()];
  const restFrame = wrap(Math.round(REST / STEP));
  // Enough to arrive, sway and leave; the rest load when someone takes hold.
  const some = all.filter((i) => i % 3 === 0 || gap(i, restFrame) <= 8).sort((a, b) => gap(a, restFrame) - gap(b, restFrame));
  const small = matchMedia('(max-width: 720px)').matches || frugal;
  const store: Record<string, { blobs: (Blob | undefined)[]; mask?: HTMLImageElement; some?: Promise<void>; full?: boolean; clip?: Pic }> = {};
  const shelf = (n: Name) => (store[n] ||= { blobs: new Array(FRAMES) });
  const fetchFrames = async (n: Name, list: number[]) => {
    const { blobs } = shelf(n);
    const queue = list.filter((i) => !blobs[i]);
    await Promise.all(
      Array.from({ length: 6 }, async () => {
        while (queue.length) {
          const i = queue.shift()!;
          try {
            const r = await fetch(`/media/v5/turn/${n}/${small ? 's' : 'l'}/${String(i).padStart(3, '0')}.webp`);
            if (r.ok) blobs[i] = await r.blob();
          } catch { /* the nearest frame stands in */ }
        }
      }),
    );
  };
  const getSome = (n: Name) => (shelf(n).some ||= fetchFrames(n, some));
  const getAll = (n: Name) => {
    if (shelf(n).full) return;
    shelf(n).full = true;
    getSome(n).then(() => fetchFrames(n, all));
  };
  const getMask = async (n: Name) => {
    const s = shelf(n);
    if (s.mask) return s.mask;
    const m = new Image();
    m.src = `/media/v5/turn/${n}/mask.png`;
    await m.decode();
    s.mask = m;
    return m;
  };

  let device: Name = 'mac';
  let era = 0; // goes up with each change of device, so late decodes are dropped
  const bitmaps = new Map<number, ImageBitmap>();
  const decoding = new Set<number>();
  const decode = (i: number) => {
    const blob = shelf(device).blobs[i];
    if (bitmaps.has(i) || decoding.has(i) || !blob || decoding.size > 5) return;
    const mine = era;
    decoding.add(i);
    createImageBitmap(blob, { premultiplyAlpha: 'premultiply' })
      .then((b) => {
        if (mine !== era) return b.close();
        decoding.delete(i);
        bitmaps.set(i, b);
        if (bitmaps.size > 24) {
          const here = Math.round(yaw / STEP);
          const far = [...bitmaps.keys()].sort((x, y) => gap(y, here) - gap(x, here))[0];
          bitmaps.get(far)?.close();
          bitmaps.delete(far);
        }
        dirty = true;
        wake();
      })
      .catch(() => { if (mine === era) decoding.delete(i); });
  };

  // ── The picture on the screen. ──
  let pic: Pic | null = null;
  let own: Pic | null = null;
  const shade = (src: CanvasImageSource) => {
    const c = document.createElement('canvas');
    c.width = c.height = 1;
    const x = c.getContext('2d', { willReadFrequently: true })!;
    x.imageSmoothingQuality = 'high';
    x.drawImage(src, 0, 0, 1, 1);
    return [...x.getImageData(0, 0, 1, 1).data].slice(0, 3).map((v) => v * 0.2);
  };
  const fitOf = (p: Pic) => {
    // Pictures close to the screen's shape fill it from the top; others are shown whole.
    const k = p.h / p.w / TURN[device].lens[10];
    if (k > 1) return k < 1.2 || (device === 'phone' && k < 1.6) ? [1, 1 / k, 0, 0] : [k, 1, (1 - k) / 2, 0];
    return k > 0.85 ? [k, 1, (1 - k) / 2, 0] : [1, 1 / k, 0, (1 - 1 / k) / 2];
  };
  const isClip = (p: Pic | null): p is Pic & { src: HTMLVideoElement } => p?.src instanceof HTMLVideoElement;
  const wear = (p: Pic, play = true) => {
    if (isClip(pic) && pic.src !== p.src) pic.src.pause();
    pic = p;
    if (isClip(p) && play && !reducedMotion.matches) {
      p.src.currentTime = 0;
      p.src.play().catch(() => {});
    }
    upload(2, p.src, !isClip(p));
    gl.uniform4fv(uFit, fitOf(p));
    gl.uniform3fv(uFill, p.fill.map((v) => v / 255));
    dirty = true;
    wake();
  };
  const loadImage = async (blob: Blob): Promise<Pic> => {
    const b = await createImageBitmap(blob);
    const k = Math.min(1, 2622 / Math.max(b.width, b.height));
    const c = document.createElement('canvas');
    c.width = Math.max(1, Math.round(b.width * k));
    c.height = Math.max(1, Math.round(b.height * k));
    c.getContext('2d')!.drawImage(b, 0, 0, c.width, c.height);
    b.close();
    return { src: c, w: c.width, h: c.height, fill: shade(c) };
  };
  /** A clip, waiting on its last frame (samples) or near its first (a visitor's own). */
  const loadClip = (url: string, sample: boolean) =>
    new Promise<Pic>((resolve, reject) => {
      const v = document.createElement('video');
      v.muted = true;
      v.playsInline = true;
      v.loop = !sample;
      v.preload = 'auto';
      const late = window.setTimeout(() => reject(new Error('slow')), 12000);
      v.onerror = () => { window.clearTimeout(late); reject(new Error('unreadable')); };
      v.onloadeddata = () => { v.currentTime = sample ? Math.max(0, v.duration - 0.05) : Math.min(0.1, (v.duration || 1) / 2); };
      v.onseeked = () => {
        v.onseeked = null;
        window.clearTimeout(late);
        resolve({ src: v, w: v.videoWidth, h: v.videoHeight, fill: shade(v) });
      };
      v.src = url;
    });
  const getSample = async (n: Name) => (shelf(n).clip ||= await loadClip(`/media/v5/screens/${n}.mp4`, true));

  // ── Turning. ──
  let yaw = REST;
  let speed = 0; // degrees a second, after a flick
  type Move = { t0: number; ms: number; step: (x: number) => void; done?: () => void };
  let move: Move | null = null;
  let held = false;
  let touched = -1e9; // when the visitor last turned it
  let swayFrom = 0;
  let live = false;
  let dirty = true;
  let shownFrame = -1;
  let shownYaw = yaw;
  let raf = 0;
  let last = 0;
  let visible = true;

  const size = () => {
    const { w, h } = TURN[device];
    const tall = Math.min(h, Math.round(box.clientHeight * Math.min(devicePixelRatio || 1, 2)));
    canvas.height = tall;
    canvas.width = Math.round((tall * w) / h);
    dirty = true;
    wake();
  };

  const draw = () => {
    const want = wrap(Math.round(yaw / STEP));
    const best = nearest(want, (i) => !!shelf(device).blobs[i]);
    if (best >= 0) decode(best);
    const ahead = Math.sign(yaw - shownYaw) || 1;
    for (let d = 1; d < 7; d += 1) decode(wrap(want + ahead * d));
    shownYaw = yaw;
    const k = nearest(want, (i) => bitmaps.has(i));
    if (k < 0 || !pic) return;
    const playing = isClip(pic) && !pic.src.paused;
    if (k === shownFrame && !dirty && !playing) return;
    if (playing) upload(2, pic.src, false);
    if (k !== shownFrame) upload(0, bitmaps.get(k)!, false);
    shownFrame = k;
    dirty = false;
    const deg = k * STEP;
    const m = screenToFrame(device, deg);
    const at = (u: number, v: number) => {
      const w = m[6] * u + m[7] * v + m[8];
      return [(m[0] * u + m[1] * v + m[2]) / w, (m[3] * u + m[4] * v + m[5]) / w];
    };
    // Which way round the glass is seen: anticlockwise means from behind.
    const [a, b, c] = [at(0, 0), at(1, 0), at(0, 1)];
    const front = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]) > 0;
    gl.uniformMatrix3fv(uTo, true, invert(m));
    gl.uniform1f(uLit, front ? 1 : 0);
    gl.viewport(0, 0, canvas.width, canvas.height);
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    canvas.setAttribute('aria-valuenow', String(deg));
    if (!live) {
      live = true;
      stage.classList.add('is-live');
    }
  };

  const settle = (deg: number) => REST + Math.round((deg - REST) / 360) * 360;
  const tick = (now: number) => {
    raf = 0;
    const dt = Math.min(0.05, (now - last) / 1000 || 0.016);
    last = now;
    let moving = false;
    if (move) {
      const m = move;
      const x = Math.min(1, Math.max(0, (now - m.t0) / m.ms));
      m.step(x);
      if (x >= 1 && move === m) {
        move = null;
        swayFrom = now;
        m.done?.();
      }
      moving = true;
    } else if (!held && Math.abs(speed) > 4) {
      yaw += speed * dt;
      speed *= Math.exp(-dt * 2.6);
      swayFrom = 0;
      moving = true;
    } else if (!held && live && !reducedMotion.matches && now - touched > 2600) {
      if (!swayFrom) swayFrom = now;
      const goal = settle(yaw) + Math.sin((now - swayFrom) / 2100) * 9;
      yaw += (goal - yaw) * Math.min(1, dt * 1.8);
      moving = true;
    }
    draw();
    const playing = isClip(pic) && !pic.src.paused;
    if (moving || playing || held || now - touched <= 2700) wake();
  };
  function wake() {
    if (!raf && visible) raf = requestAnimationFrame(tick);
  }
  const stopMove = () => {
    // Finish what a turn was carrying, so a grab halfway never leaves half a change.
    while (move) {
      const m: Move = move;
      move = null;
      m.step(1);
      m.done?.();
    }
  };

  /** One full turn, with the picture changed while the back is showing. */
  const present = (p: Pic) => {
    stopMove();
    speed = 0;
    if (reducedMotion.matches || !live) return wear(p);
    const from = yaw;
    const to = settle(yaw) + 360;
    const back = settle(yaw) - REST + 180;
    let worn = false;
    move = {
      t0: performance.now(),
      ms: 1500,
      step: (x) => {
        yaw = from + (to - from) * (x < 0.5 ? 4 * x * x * x : 1 - (-2 * x + 2) ** 3 / 2);
        if (!worn && yaw >= back) {
          worn = true;
          wear(p);
        }
      },
    };
    wake();
  };

  // ── Changing device: one turns away as the next turns in. ──
  const tabs = [...stage.querySelectorAll<HTMLButtonElement>('[data-device]')];
  let ask = 0;
  const mount = (n: Name, p: Pic, play: boolean) => {
    era += 1;
    bitmaps.forEach((b) => b.close());
    bitmaps.clear();
    decoding.clear();
    shownFrame = -1;
    device = n;
    box.dataset.on = n;
    upload(1, shelf(n).mask!, false);
    size();
    wear(p, play);
  };
  const mark = (n: Name) => tabs.forEach((t) => t.setAttribute('aria-pressed', String(t.dataset.device === n)));
  const switchTo = async (n: Name, p?: Pic) => {
    const mine = ++ask;
    mark(n);
    try {
      const [next] = await Promise.all([p || own || getSample(n), getMask(n), getSome(n)]);
      if (mine !== ask) return;
      stopMove();
      if (n === device) return present(next);
      speed = 0;
      if (reducedMotion.matches || !live) {
        yaw = REST;
        return mount(n, next, false);
      }
      const from = yaw;
      const show = (v: number) => { box.style.opacity = v >= 1 ? '' : v.toFixed(3); };
      move = {
        t0: performance.now(),
        ms: 380,
        step: (x) => {
          yaw = from + 84 * x * x;
          show(1 - Math.max(0, (x - 0.45) / 0.55));
        },
        done: () => {
          mount(n, next, true);
          yaw = REST - 84;
          move = {
            t0: performance.now() + 40,
            ms: 900,
            step: (x) => {
              yaw = REST - 84 * (1 - x) ** 3;
              show(x / 0.3);
            },
          };
          wake();
        },
      };
      wake();
    } catch {
      if (mine === ask) mark(device); // what is on show stays
    }
  };

  // Left alone, it goes round the devices; any touch ends that.
  let touring = !reducedMotion.matches && !frugal;
  let tourTimer = 0;
  const tour = () => {
    window.clearTimeout(tourTimer);
    if (!touring) return;
    tourTimer = window.setTimeout(async () => {
      if (visible && !document.hidden) {
        const names = tabs.map((t) => t.dataset.device as Name);
        await switchTo(names[(names.indexOf(device) + 1) % names.length]);
      }
      tour();
    }, 5200);
  };
  const endTour = () => {
    touring = false;
    window.clearTimeout(tourTimer);
  };
  tabs.forEach((t) => t.addEventListener('click', () => {
    endTour();
    switchTo(t.dataset.device as Name);
  }));

  // ── Drag, flick, arrow keys. ──
  let px = 0;
  let pt = 0;
  const grab = () => {
    endTour();
    // Calls off a change of device, but never the first load: with nothing on show yet there
    // would be nothing to turn, and nothing would come.
    if (pic) {
      ask += 1;
      mark(device);
    }
    stopMove();
    speed = 0;
    getAll(device);
  };
  canvas.addEventListener('pointerdown', (e) => {
    if (e.button) return;
    grab();
    held = true;
    px = e.clientX;
    pt = e.timeStamp;
    canvas.setPointerCapture(e.pointerId);
    wake();
  });
  canvas.addEventListener('pointermove', (e) => {
    if (!held) return;
    const dt = Math.max(1, e.timeStamp - pt) / 1000;
    const turn = ((e.clientX - px) / Math.min(480, box.clientWidth)) * 150;
    yaw += turn;
    speed = speed * 0.6 + (turn / dt) * 0.4;
    px = e.clientX;
    pt = e.timeStamp;
  });
  const release = (e: PointerEvent) => {
    if (!held) return;
    held = false;
    touched = performance.now();
    if (e.timeStamp - pt > 90 || reducedMotion.matches) speed = 0;
    speed = Math.max(-900, Math.min(900, speed));
    wake();
  };
  canvas.addEventListener('pointerup', release);
  canvas.addEventListener('pointercancel', release);
  canvas.addEventListener('keydown', (e) => {
    const d = ({ ArrowLeft: -10, ArrowRight: 10 } as Record<string, number>)[e.key];
    if (!d) return;
    e.preventDefault();
    grab();
    yaw += d;
    touched = performance.now();
    wake();
  });

  // ── The visitor's own picture: drop, paste or choose. ──
  const input = document.getElementById('hxFile') as HTMLInputElement | null;
  const note = document.getElementById('hxNote');
  if (note && matchMedia('(pointer: coarse)').matches) note.textContent = 'Drag to turn. Your file stays in your browser.';
  let ownUrl = '';
  let pick = 0;
  /** The device a picture was most likely taken on. */
  const homeOf = (p: Pic): Name => {
    const k = p.h / p.w;
    if (k < 1) return 'mac';
    return k < 1.32 && Math.max(p.w, p.h) < 640 ? 'watch' : 'phone';
  };
  const useFile = async (file?: File | null) => {
    if (!file) return;
    endTour();
    const mine = ++pick;
    let url = '';
    try {
      let p: Pic;
      if (file.type.startsWith('video/')) {
        url = URL.createObjectURL(file);
        p = await loadClip(url, false);
      } else p = await loadImage(file);
      if (mine !== pick) {
        if (url) URL.revokeObjectURL(url);
        return;
      }
      const old = ownUrl;
      ownUrl = url;
      own = p;
      if (note) note.textContent = 'That’s your app. Bezelcut adds the camera moves.';
      await switchTo(homeOf(p), p);
      getAll(homeOf(p));
      if (old) window.setTimeout(() => URL.revokeObjectURL(old), 3000);
    } catch {
      if (url) URL.revokeObjectURL(url);
      if (mine === pick && note) note.textContent = 'That file didn’t open. Try a PNG, JPEG, MP4 or MOV.';
    }
  };
  input?.addEventListener('change', () => {
    useFile(input.files?.[0]);
    input.value = '';
  });
  let over = 0;
  const hasFile = (e: DragEvent) => !!e.dataTransfer && [...e.dataTransfer.types].includes('Files');
  stage.addEventListener('dragenter', (e) => { if (hasFile(e)) { e.preventDefault(); over += 1; stage.classList.add('is-over'); } });
  stage.addEventListener('dragover', (e) => { if (hasFile(e)) e.preventDefault(); });
  stage.addEventListener('dragleave', () => { over = Math.max(0, over - 1); if (!over) stage.classList.remove('is-over'); });
  stage.addEventListener('drop', (e) => {
    if (!hasFile(e)) return;
    e.preventDefault();
    over = 0;
    stage.classList.remove('is-over');
    useFile(e.dataTransfer!.files[0]);
  });
  addEventListener('paste', (e) => {
    const f = [...(e.clipboardData?.files || [])].find((x) => /^(image|video)\//.test(x.type));
    if (f && visible) useFile(f);
  });

  // ── Loading: the poster first, then enough frames to sway, then the next device. ──
  const start = async () => {
    const mine = ask;
    try {
      const [p] = await Promise.all([getSample(device), getMask(device), fetchFrames(device, [restFrame])]);
      if (mine !== ask) return;
      mount(device, p, false);
      await getSome(device);
      tour();
    } catch { /* the poster stays */ }
  };
  new ResizeObserver(size).observe(box);
  new IntersectionObserver((entries) => {
    visible = entries[entries.length - 1].isIntersecting;
    if (visible) wake();
    if (isClip(pic) && pic.src.loop) {
      if (!visible) pic.src.pause();
      else if (!reducedMotion.matches) pic.src.play().catch(() => {});
    }
  }).observe(box);
  canvas.addEventListener('webglcontextlost', () => { endTour(); stage.classList.remove('is-live', 'can-try'); });
  stage.classList.add('can-try');
  if (document.readyState === 'complete') start();
  else addEventListener('load', start, { once: true });
}

// ── "Play the film": the full film, with sound, over the page. ──
const film = document.getElementById('film') as HTMLDialogElement | null;
const filmVideo = document.getElementById('filmVideo') as HTMLVideoElement | null;
if (film && filmVideo) {
  document.getElementById('filmPlay')?.addEventListener('click', () => {
    if (!filmVideo.getAttribute('src')) filmVideo.src = filmVideo.dataset.src || '';
    film.showModal();
    filmVideo.currentTime = 0;
    filmVideo.play().catch(() => {});
  });
  film.addEventListener('close', () => filmVideo.pause());
  film.addEventListener('click', (e) => { if (e.target === film) film.close(); });
  filmVideo.addEventListener('ended', () => { if (!document.fullscreenElement) film.close(); });
}
