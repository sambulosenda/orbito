// All lighting is done in linear space. Render targets are *_srgb, so the hardware encodes.

struct Globals {
    view_proj: mat4x4<f32>,
    model: mat4x4<f32>,
    cam_pos: vec4<f32>,
    light_dir: vec4<f32>,   // unit vector pointing toward the light
    bg_top: vec4<f32>,      // linear
    bg_bottom: vec4<f32>,   // linear
    screen_uv: vec4<f32>,   // xy scale, zw offset (cover fit)
    phone: vec4<f32>,       // half_w, half_h, corner_r, shadow plane z
    shadow: vec4<f32>,      // strength, input quarter turns (clockwise), time, output aspect (w/h)
    resolution: vec4<f32>,  // width, height, 1/width, 1/height
    bg_params: vec4<f32>,   // mode (0 solid, 1 gradient, 2 image, 3 blurred video), image aspect, video display aspect, unused
    style: vec4<f32>,       // shadow blur scale, screen sleep (0 awake..1 off), nano-texture matte (0..1), fold crease shading (0..1)
    mirror: mat4x4<f32>,    // model mirrored about the floor
    refl: vec4<f32>,        // reflection strength, floor y, flat device (0/1), outline's middle above the screen's (`PhoneDims::centre_y`)
    // Per visible touch: [x, y, fill radius, fill alpha], [ring radius, ring alpha, ring width, hide original]
    touches: array<vec4<f32>, 16>,
    censor: array<vec4<f32>, 32>,  // x, y, w, h in displayed-video coordinates (MAX_CENSORS)
    censor_params: vec4<f32>,      // count, blur radius (screen heights)
    touch_params: vec4<f32>, // ripple radius, recorded-indicator radius, count, unused
    ripple_color: vec4<f32>, // linear
    env: vec4<f32>,          // intensity, yaw (rad), roll from light angle (rad), background tint share
    inv_view_proj: mat4x4<f32>,
    inv_model: mat4x4<f32>,
    dof: vec4<f32>,          // largest blur radius (px), focus distance, screen plane z (device space), unused
    bloom: vec4<f32>,        // amount, threshold, unused, screen light
    post: vec4<f32>,         // a hand: device units to a metre, metres to a unit of its UVs; unused; 1 = output takes sRGB-encoded floats
    pattern: vec4<f32>,      // kind (0 none, 1 dots, 2 grid, 3 lines, 4 checks, 5 diagonal, 6 waves), spacing, weight, rotation
    pattern_color: vec4<f32>, // linear colour, opacity
    bg_video: vec4<f32>,     // video blur, video dim, image blur, image dim
    clay: vec4<f32>,         // linear colour, 1 = clay mode
    shadow_tint: vec4<f32>,  // linear colour, 1 = tinted
    device_glow: vec4<f32>,  // the glow round the device: linear colour, strength
    shadow_geo: vec4<f32>,   // 1 = on the floor (else a wall), floor y, footprint depth, 1 = device on its side
    pointer: vec4<f32>,      // the drawn pointer: tip x, y (display coordinates), height (screen heights), alpha
    laptop: vec4<f32>,       // a laptop's base: sin and cos of the lid's lean, depth, thickness
    laptop_hinge: vec4<f32>, // its hinge y, z (the lid's space); 1 for a laptop
    highlight: array<vec4<f32>, 2>,       // controls picked out: x, y, w, h (displayed video; MAX_HIGHLIGHTS)
    highlight_fx: array<vec4<f32>, 2>,    // opacity, dim of the rest, room round it, corner radius (screen heights)
    highlight_color: array<vec4<f32>, 2>, // the outline's linear colour, width (screen heights)
    bg_motion: vec4<f32>,   // kind (0 none, 1 aurora, 2 sweep, 3 orbs), place in loop 0..1, cycles in it, grain
    bg_view: vec4<f32>,     // shift across, down (frame widths, heights), magnification, parallax
    face: vec4<f32>,        // a face cam: centre x, y (frame), diameter (frame heights), opacity
    face_style: vec4<f32>,  // 1 rounded square, ring width (share of diameter)
    face_ring: vec4<f32>,   // the ring's linear colour
    bg_grad: vec4<f32>,     // gradient kind (0 linear, 1 radial, 2 mesh), angle (rad), blend kind (0..5), unused
    bg_blend_color: vec4<f32>, // media blend tint (sRGB), strength (0..1)
    hand_limbs: array<vec4<f32>, 4>, // a hand's shadow: forearm, palm, fingers, thumb, each a line x, y to x, y in the device's plane
    hand_widths: vec4<f32>,  // and each one's half width (0: none)
    limb_a: array<vec4<f32>, 24>, // the hands' finger bones in the device's space: from xyz, w thick
    limb_b: array<vec4<f32>, 24>, // to xyz
    limb_n: vec4<f32>,       // how many (x)
};

@group(0) @binding(0) var<uniform> g: Globals;
@group(0) @binding(1) var env_tex: texture_2d<f32>;
@group(0) @binding(2) var env_samp: sampler;
// How much light reaches each pixel of a device (see "occlusion" below): 1 where nothing is in its way.
@group(0) @binding(3) var occl_tex: texture_2d<f32>;
@group(1) @binding(0) var video_tex: texture_2d<f32>;
@group(1) @binding(1) var video_samp: sampler;
@group(1) @binding(2) var bg_tex: texture_2d<f32>;
// The video averaged down to ~20 px wide (blurred-video background, screen light).
// Post passes reuse bindings 0, 2 and 3 for their own inputs.
@group(1) @binding(3) var small_tex: texture_2d<f32>;

// Display uv -> stored-frame uv, undoing the track's clockwise display rotation.
fn video_uv(d: vec2<f32>) -> vec2<f32> {
    let turns = u32(g.shadow.y + 0.5);
    if (turns == 1u) { return vec2<f32>(d.y, 1.0 - d.x); }
    if (turns == 2u) { return vec2<f32>(1.0 - d.x, 1.0 - d.y); }
    if (turns == 3u) { return vec2<f32>(1.0 - d.y, d.x); }
    return d;
}

// Maps output uv to source uv so a source of aspect `src` covers an output of aspect `dst`.
fn cover(uv: vec2<f32>, dst: f32, src: f32) -> vec2<f32> {
    var p = uv - 0.5;
    if (dst > src) { p.y *= src / dst; } else { p.x *= dst / src; }
    return p + 0.5;
}

fn to_srgb(c: vec3<f32>) -> vec3<f32> {
    let lo = c * 12.92;
    let hi = 1.055 * pow(max(c, vec3<f32>(0.0)), vec3<f32>(1.0 / 2.4)) - 0.055;
    return select(hi, lo, c <= vec3<f32>(0.0031308));
}

fn to_linear(c: vec3<f32>) -> vec3<f32> {
    let lo = c / 12.92;
    let hi = pow((max(c, vec3<f32>(0.0)) + 0.055) / 1.055, vec3<f32>(2.4));
    return select(hi, lo, c <= vec3<f32>(0.04045));
}

// Smooth noise 0..1 on a unit lattice, for mottled finishes.
fn grain_noise(p: vec3<f32>) -> f32 {
    let i = floor(p);
    let f = p - i;
    let u = f * f * (vec3<f32>(3.0) - 2.0 * f);
    let k = vec2<f32>(37.0, 17.0);
    let a = i.xy + i.z * k;
    let b = a + k;
    let lo = mix(mix(hash(a), hash(a + vec2<f32>(1.0, 0.0)), u.x), mix(hash(a + vec2<f32>(0.0, 1.0)), hash(a + vec2<f32>(1.0, 1.0)), u.x), u.y);
    let hi = mix(mix(hash(b), hash(b + vec2<f32>(1.0, 0.0)), u.x), mix(hash(b + vec2<f32>(0.0, 1.0)), hash(b + vec2<f32>(1.0, 1.0)), u.x), u.y);
    return mix(lo, hi, u.z);
}

fn hash(p: vec2<f32>) -> f32 {
    let q = fract(p * vec2<f32>(443.897, 441.423));
    let r = q + dot(q, q.yx + 19.19);
    return fract((r.x + r.y) * r.x);
}

// Adds +-0.5 LSB of noise in encoded space so gradients do not band after 8-bit encoding.
fn dither(c: vec3<f32>, frag: vec2<f32>) -> vec3<f32> {
    let n = (hash(frag + vec2<f32>(g.shadow.z * 37.0, 0.0)) - 0.5) / 255.0;
    return to_linear(to_srgb(c) + vec3<f32>(n));
}

const ENV_LEVELS: f32 = 6.0;

// Mip level for a roughness (0 mirror .. 1 diffuse); levels double their blur angle from 0.06 rad.
fn env_lod(rough: f32) -> f32 {
    let theta = rough * rough * 1.6;
    if (theta < 0.06) { return theta / 0.06; }
    return clamp(1.0 + log2(theta / 0.06), 0.0, ENV_LEVELS);
}

// Studio light arriving from world direction `dir`, blurred to `lod`. The studio is stored with
// its key straight up; it turns with the light angle (around the view axis) and its own yaw.
// Studios also pick up the background colours so the device sits in its scene.
fn env_lod_at(dir: vec3<f32>, lod: f32) -> vec3<f32> {
    return env_lod_tinted(dir, lod, 1.0);
}

// The environment with `k` of the background's tint (a laptop's aluminium keeps less of it: it
// stays silver on a coloured backdrop).
fn env_lod_tinted(dir: vec3<f32>, lod: f32, k: f32) -> vec3<f32> {
    let cr = cos(g.env.z);
    let sr = sin(g.env.z);
    var d = vec3<f32>(dir.x * cr - dir.y * sr, dir.x * sr + dir.y * cr, dir.z);
    let cy = cos(g.env.y);
    let sy = sin(g.env.y);
    d = vec3<f32>(d.x * cy - d.z * sy, d.y, d.x * sy + d.z * cy);
    let u = atan2(d.x, d.z) / 6.2831853 + 0.5;
    let v = acos(clamp(d.y, -1.0, 1.0)) / 3.1415927;
    let light = textureSampleLevel(env_tex, env_samp, vec2<f32>(u, v), lod).rgb * g.env.x;
    let tint = mix(g.bg_bottom.rgb, g.bg_top.rgb, clamp(dir.y * 0.5 + 0.5, 0.0, 1.0)) * 0.35 * g.env.w * k;
    return light + tint;
}

fn env(dir: vec3<f32>) -> vec3<f32> {
    return env_lod_at(dir, 0.0);
}

// Diffuse light on a surface facing `n` (the most blurred level is close to a cosine lobe).
fn irradiance(n: vec3<f32>) -> vec3<f32> {
    return env_lod_at(n, ENV_LEVELS);
}

// Rolls highlights off smoothly above `k` instead of clipping them (bright studio reflections).
fn shoulder(c: vec3<f32>) -> vec3<f32> {
    let k = 0.75;
    let over = max(c - vec3<f32>(k), vec3<f32>(0.0));
    return min(c, vec3<f32>(k)) + (1.0 - k) * (vec3<f32>(1.0) - exp(-over / (1.0 - k)));
}

// ---------- background ----------

struct BgOut {
    @builtin(position) pos: vec4<f32>,
    @location(0) uv: vec2<f32>,
};

@vertex
fn vs_bg(@builtin(vertex_index) i: u32) -> BgOut {
    let p = vec2<f32>(f32((i << 1u) & 2u), f32(i & 2u));
    var o: BgOut;
    o.pos = vec4<f32>(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = vec2<f32>(p.x, 1.0 - p.y);
    return o;
}

// Where the device is in the frame, for the glow behind it: its middle in output uv (y down),
// raised a little, and its size relative to resting (half a frame tall), 0.6..1.8.
fn device_glow_centre() -> vec3<f32> {
    let c = g.view_proj * g.model * vec4<f32>(0.0, 0.0, 0.0, 1.0);
    let t = g.view_proj * g.model * vec4<f32>(0.0, g.phone.y, 0.0, 1.0);
    if (c.w <= 1e-4 || t.w <= 1e-4) { return vec3<f32>(0.5, 0.42, 1.0); }
    let cu = vec2<f32>(c.x / c.w * 0.5 + 0.5, 0.5 - c.y / c.w * 0.5);
    let tu = vec2<f32>(t.x / t.w * 0.5 + 0.5, 0.5 - t.y / t.w * 0.5);
    let half_h = length((tu - cu) * vec2<f32>(g.shadow.w, 1.0));
    return vec3<f32>(cu - vec2<f32>(0.0, 0.16 * half_h), clamp(half_h / 0.5, 0.6, 1.8));
}

// The glow round the device at `uv`: a soft band of light hugging its outline as drawn (its
// rounded body, projected, so it turns and moves with it), strongest at the edge.
fn device_halo(uv: vec2<f32>) -> f32 {
    let c = g.view_proj * g.model * vec4<f32>(0.0, 0.0, 0.0, 1.0);
    let r = g.view_proj * g.model * vec4<f32>(g.phone.x, 0.0, 0.0, 1.0);
    let t = g.view_proj * g.model * vec4<f32>(0.0, g.phone.y, 0.0, 1.0);
    if (c.w <= 1e-4 || r.w <= 1e-4 || t.w <= 1e-4) { return 0.0; }
    let asp = vec2<f32>(g.shadow.w, 1.0);
    let cu = vec2<f32>(c.x / c.w * 0.5 + 0.5, 0.5 - c.y / c.w * 0.5) * asp;
    let ru = vec2<f32>(r.x / r.w * 0.5 + 0.5, 0.5 - r.y / r.w * 0.5) * asp - cu;
    let tu = vec2<f32>(t.x / t.w * 0.5 + 0.5, 0.5 - t.y / t.w * 0.5) * asp - cu;
    // The point in the device's own axes (its half width and height as drawn).
    let p = uv * asp - cu;
    let det = ru.x * tu.y - ru.y * tu.x;
    if (abs(det) < 1e-6) { return 0.0; }
    let a = (p.x * tu.y - p.y * tu.x) / det;
    let b = (ru.x * p.y - ru.y * p.x) / det;
    let hx = length(ru);
    let hy = length(tu);
    let d = sd_round_rect(vec2<f32>(a * hx, b * hy), vec2<f32>(hx, hy), 0.18 * min(hx, hy));
    // About an eighth of the device's height out from its edge, fading softly.
    let w = 0.13 * max(hy, hx);
    return exp(-max(d, 0.0) / max(w, 1e-4)) * (1.0 - smoothstep(0.0, 6.0 * w, d));
}

// A colour turned about the grey axis by `a` radians (a hue shift that keeps its lightness).
fn hue_turn(c: vec3<f32>, a: f32) -> vec3<f32> {
    let k = vec3<f32>(0.57735027);
    let ca = cos(a);
    return max(c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca), vec3<f32>(0.0));
}

// The background's motion goes round `g.bg_motion.z` whole cycles in its loop, so it ends where
// it began: everything below moves at whole multiples of `bg_phase()`.
fn bg_phase() -> f32 { return g.bg_motion.y * g.bg_motion.z; }

// Aurora: four soft fields of the background's colours (and two turned from them) drifting on
// slow loops and blending into each other, over `base`.
fn bg_aurora(uv: vec2<f32>, base: vec3<f32>) -> vec3<f32> {
    let w = 6.2831853 * bg_phase();
    let aspect = g.shadow.w;
    let p = (uv - 0.5) * vec2<f32>(aspect, 1.0);
    let top = g.bg_top.rgb;
    let bottom = g.bg_bottom.rgb;
    var cols = array<vec3<f32>, 4>(mix(top, vec3<f32>(1.0), 0.22), hue_turn(top, 0.5), bottom, hue_turn(mix(top, bottom, 0.5), -0.55));
    var acc = base * 0.35;
    var wsum = 0.35;
    for (var i = 0; i < 4; i++) {
        let fi = f32(i);
        // Whole-number rates: each is back where it started at the loop's end.
        let rx = f32(1 + i % 2);
        let ry = f32(1 + (i + 1) % 2);
        let q = vec2<f32>(sin(w * rx + fi * 1.7) * 0.32 * aspect, cos(w * ry + fi * 2.3) * 0.34);
        let d = p - q;
        let r = 0.38 + 0.07 * fi;
        let k = exp(-dot(d, d) / (r * r));
        acc += cols[i] * k;
        wsum += k;
    }
    return acc / wsum;
}

// Sweep: a soft band of light crossing the frame diagonally once a cycle, in its first half,
// off the frame the rest (so the loop's seam falls where nothing shows). How bright it adds.
fn bg_sweep(uv: vec2<f32>) -> f32 {
    let s = fract(bg_phase());
    let at = mix(-0.45, 1.45, smoothstep(0.0, 0.5, s));
    let along = (uv.x * g.shadow.w + uv.y * 0.7) / (g.shadow.w + 0.7);
    let d = (along - at) / 0.11;
    return exp(-d * d);
}

// Orbs: out-of-focus discs floating up, nearer ones larger, brighter, faster and moved more by
// the camera. What they add.
fn bg_orbs(uv: vec2<f32>) -> vec3<f32> {
    var add = vec3<f32>(0.0);
    let ph = bg_phase();
    let aspect = g.shadow.w;
    let ink = mix(g.bg_top.rgb, vec3<f32>(1.0), 0.55);
    for (var i = 0; i < 14; i++) {
        let fi = f32(i);
        // Each orb's place, size and pace from low-discrepancy sequences, not the usual
        // fract(sin(n) * 43758.5): fast-math folds that into `uv - at` with a value near 40000,
        // where a float can't tell pixels 8 apart, and the orbs' edges came out in steps.
        let h1 = fract(fi * 0.6180340 + 0.13);
        let h2 = fract(fi * 0.7548777 + 0.41);
        let h3 = fract(fi * 0.5698403 + 0.77);
        let near = 0.35 + 0.65 * h3;
        let rate = f32(1 + i % 2);
        let y = fract(h2 + ph * rate);
        let x = h1 + 0.025 * sin(6.2831853 * ph * rate + fi);
        let at = vec2<f32>(x, 1.15 - y * 1.3) + g.bg_view.xy * near * 1.6;
        let r = 0.018 + 0.05 * near;
        let d = length((uv - at) * vec2<f32>(aspect, 1.0));
        let disc = 1.0 - smoothstep(r * 0.82, r, d);
        let rim = smoothstep(r * 0.55, r * 0.97, d) * disc;
        add += ink * (disc * 0.07 + rim * 0.05) * near;
    }
    return add;
}

// Smooth 16-tap Vogel-disk blur over `bg_tex` with radius `r` (frame heights) and dimming `dim`.
fn sample_bg_media(b_uv: vec2<f32>, r: f32, dim: f32) -> vec3<f32> {
    var c: vec3<f32>;
    if (r <= 0.0001) {
        c = textureSampleLevel(bg_tex, video_samp, b_uv, 0.0).rgb;
    } else {
        var acc = textureSampleLevel(bg_tex, video_samp, b_uv, 0.0).rgb;
        var wsum = 1.0;
        for (var k = 0; k < 16; k++) {
            let fk = f32(k);
            let rad = sqrt((fk + 0.5) / 16.0) * r;
            let ang = fk * 2.3999632;
            let w = exp(-2.0 * (fk + 0.5) / 16.0);
            let off = vec2<f32>(cos(ang) / g.shadow.w, sin(ang)) * rad;
            let suv = clamp(b_uv + off, vec2<f32>(0.001), vec2<f32>(0.999));
            acc += textureSampleLevel(bg_tex, video_samp, suv, 0.0).rgb * w;
            wsum += w;
        }
        c = acc / wsum;
    }
    return c * (1.0 - dim);
}

fn blend_soft_light_ch(b: f32, s: f32) -> f32 {
    if (s <= 0.5) {
        return b - (1.0 - 2.0 * s) * b * (1.0 - b);
    }
    let d = select(sqrt(max(b, 0.0)), ((16.0 * b - 12.0) * b + 4.0) * b, b <= 0.25);
    return b + (2.0 * s - 1.0) * (d - b);
}

// Perceptual sRGB blend modes (Multiply, Screen, Overlay, Soft Light, Color) over a media backdrop.
fn apply_bg_blend(lin_base: vec3<f32>, kind: u32, srgb_blend: vec3<f32>, opacity: f32) -> vec3<f32> {
    if (kind == 0u || opacity <= 0.0001) { return lin_base; }
    let b = clamp(to_srgb(max(lin_base, vec3<f32>(0.0))), vec3<f32>(0.0), vec3<f32>(1.0));
    let s = clamp(srgb_blend, vec3<f32>(0.0), vec3<f32>(1.0));
    var out = b;
    if (kind == 1u) {
        out = b * s;
    } else if (kind == 2u) {
        out = 1.0 - (1.0 - b) * (1.0 - s);
    } else if (kind == 3u) {
        let lo = 2.0 * b * s;
        let hi = 1.0 - 2.0 * (1.0 - b) * (1.0 - s);
        out = select(hi, lo, b < vec3<f32>(0.5));
    } else if (kind == 4u) {
        out = vec3<f32>(
            blend_soft_light_ch(b.r, s.r),
            blend_soft_light_ch(b.g, s.g),
            blend_soft_light_ch(b.b, s.b),
        );
    } else if (kind == 5u) {
        let lum_b = dot(b, vec3<f32>(0.299, 0.587, 0.114));
        let lum_s = dot(s, vec3<f32>(0.299, 0.587, 0.114));
        var col = s + vec3<f32>(lum_b - lum_s);
        let mn = min(col.r, min(col.g, col.b));
        let mx = max(col.r, max(col.g, col.b));
        if (mn < 0.0) { col = lum_b + (col - lum_b) * (lum_b / max(lum_b - mn, 1e-4)); }
        if (mx > 1.0) { col = lum_b + (col - lum_b) * ((1.0 - lum_b) / max(mx - lum_b, 1e-4)); }
        out = clamp(col, vec3<f32>(0.0), vec3<f32>(1.0));
    }
    return to_linear(mix(b, out, clamp(opacity, 0.0, 1.0)));
}

// Static four-lobe mesh gradient derived from `bg_top` and `bg_bottom`, rotated by `angle`.
fn bg_mesh(uv: vec2<f32>, angle: f32) -> vec3<f32> {
    let aspect = g.shadow.w;
    let p0 = (uv - 0.5) * vec2<f32>(aspect, 1.0);
    let ca = cos(angle);
    let sa = sin(angle);
    let p = vec2<f32>(p0.x * ca - p0.y * sa, p0.x * sa + p0.y * ca);
    let top = g.bg_top.rgb;
    let bottom = g.bg_bottom.rgb;
    let c0 = mix(top, vec3<f32>(1.0), 0.14);
    let c1 = bottom;
    let c2 = hue_turn(top, 0.55);
    let c3 = hue_turn(mix(top, bottom, 0.45), -0.65);
    let s = max(aspect, 1.0);
    let pts = array<vec2<f32>, 4>(
        vec2<f32>(-0.34 * s, -0.32),
        vec2<f32>( 0.36 * s,  0.34),
        vec2<f32>( 0.34 * s, -0.28),
        vec2<f32>(-0.32 * s,  0.32),
    );
    let cols = array<vec3<f32>, 4>(c0, c1, c2, c3);
    let radii = array<f32, 4>(0.68, 0.72, 0.58, 0.62);
    var acc = mix(top, bottom, 0.5) * 0.18;
    var wsum = 0.18;
    for (var i = 0; i < 4; i++) {
        let d = p - pts[i];
        let r = radii[i] * sqrt(s);
        let w = exp(-dot(d, d) / (r * r));
        acc += cols[i] * w;
        wsum += w;
    }
    return acc / wsum;
}

@fragment
fn fs_bg(in: BgOut) -> @location(0) vec4<f32> {
    let uv = in.uv;
    let mode = u32(g.bg_params.x + 0.5);
    // As the camera sees it (parallax): fields shift fully; pictures shift less, magnified a
    // little so their edges never show.
    let par = g.bg_view.w;
    let uvp = (uv - 0.5) / g.bg_view.z + 0.5 + g.bg_view.xy;
    let uvi = (uv - 0.5) / (g.bg_view.z * (1.0 + 0.12 * par)) + 0.5 + clamp(g.bg_view.xy * 0.3, vec2<f32>(-0.05), vec2<f32>(0.05));
    // Sample unconditionally (uniform control flow), then choose.
    let buv = cover(uvi, g.shadow.w, g.bg_params.z);
    let o = vec2<f32>(0.035, 0.035 * g.shadow.w);
    var blur = textureSample(small_tex, video_samp, buv).rgb * 0.36;
    blur += textureSample(small_tex, video_samp, buv + vec2<f32>(o.x, 0.0)).rgb * 0.16;
    blur += textureSample(small_tex, video_samp, buv - vec2<f32>(o.x, 0.0)).rgb * 0.16;
    blur += textureSample(small_tex, video_samp, buv + vec2<f32>(0.0, o.y)).rgb * 0.16;
    blur += textureSample(small_tex, video_samp, buv - vec2<f32>(0.0, o.y)).rgb * 0.16;
    var c: vec3<f32>;
    let blend_kind = u32(g.bg_grad.z + 0.5);
    if (mode == 0u) {
        c = g.bg_top.rgb;
    } else if (mode == 2u) {
        let img_uv = cover(uvi, g.shadow.w, g.bg_params.y);
        c = sample_bg_media(img_uv, g.bg_video.z, g.bg_video.w);
        c = apply_bg_blend(c, blend_kind, g.bg_blend_color.rgb, g.bg_blend_color.w);
    } else if (mode == 5u) {
        // A background video frame: cover-fitted, softened and dimmed by the style.
        let dims = vec2<f32>(textureDimensions(bg_tex));
        let vuv = cover(uvi, g.shadow.w, dims.x / max(dims.y, 1.0));
        c = sample_bg_media(vuv, g.bg_video.x, g.bg_video.y);
        c = apply_bg_blend(c, blend_kind, g.bg_blend_color.rgb, g.bg_blend_color.w);
    } else if (mode == 3u) {
        // Dim and slightly desaturate so the phone stays the subject.
        let luma = dot(blur, vec3<f32>(0.2126, 0.7152, 0.0722));
        c = mix(vec3<f32>(luma), blur, 0.85) * 0.55;
        c = apply_bg_blend(c, blend_kind, g.bg_blend_color.rgb, g.bg_blend_color.w);
    } else {
        let gkind = u32(g.bg_grad.x + 0.5);
        let gang = g.bg_grad.y;
        if (gkind == 1u) {
            let d = length((uvp - 0.5) * vec2<f32>(1.42, 1.42));
            c = mix(g.bg_top.rgb, g.bg_bottom.rgb, smoothstep(0.0, 1.0, d));
        } else if (gkind == 2u) {
            c = bg_mesh(uvp, gang);
        } else {
            let dir = vec2<f32>(sin(gang), cos(gang));
            let t_grad = clamp(dot(uvp - 0.5, dir) + 0.5, 0.0, 1.0);
            c = mix(g.bg_top.rgb, g.bg_bottom.rgb, smoothstep(0.0, 1.0, t_grad));
            // Soft glow behind the phone, wherever it is in the frame (to one side beside a headline,
            // moving with the camera), a little above its middle and as wide as it is tall.
            let glow = device_glow_centre();
            let q = (uv - glow.xy) * vec2<f32>(g.shadow.w, 1.0) / glow.z;
            c += g.bg_top.rgb * 0.35 * exp(-dot(q, q) * 4.0);
        }
    }
    // The glow round the device, over the background and under it.
    if (g.device_glow.w > 0.0) {
        c += g.device_glow.rgb * device_halo(uv) * g.device_glow.w;
    }
    // Motion: the aurora over colours (pictures and video have their own); the sweep and the
    // orbs over anything.
    let motion = u32(g.bg_motion.x + 0.5);
    if (motion == 1u && (mode == 0u || mode == 1u)) {
        c = bg_aurora(uvp, c);
    } else if (motion == 2u) {
        c += mix(g.bg_top.rgb, vec3<f32>(1.0), 0.6) * bg_sweep(uvp) * 0.16;
    } else if (motion == 3u) {
        c += bg_orbs(uv);
    }
    // Vignette.
    let v = uv - 0.5;
    c *= 1.0 - 0.35 * dot(v, v);
    // Grain, new each frame: hides banding in soft gradients, as film does. In proportion to
    // the colour under it (added evenly, it would swamp a dark background).
    if (g.bg_motion.w > 0.0) {
        let n = hash(in.pos.xy * 0.37 + vec2<f32>(g.bg_motion.y * 977.0, g.bg_motion.y * 613.0)) - 0.5;
        c *= 1.0 + n * 0.22 * g.bg_motion.w;
    }
    // Patterns go on solid and gradient backgrounds (images and video have their own detail).
    if (g.pattern.x > 0.5 && (mode == 0u || mode == 1u)) {
        c = mix(c, g.pattern_color.rgb, pattern_mask(in.pos.xy) * g.pattern_color.a);
    }
    if (mode == 4u) {
        // Transparent: nothing behind the scene (premultiplied, so all zero).
        return vec4<f32>(0.0);
    }
    if (g.bloom.w > 0.0) {
        c += screen_glow(in.pos.xy);
    }
    return vec4<f32>(c, 1.0);
}

// Coverage 0..1 of the background pattern at a pixel, anti-aliased by the pixel's size in cells.
fn pattern_mask(frag: vec2<f32>) -> f32 {
    // Frame heights from the centre, turned, in cells.
    let p0 = (frag - 0.5 * g.resolution.xy) * g.resolution.w;
    let cr = cos(g.pattern.w);
    let sr = sin(g.pattern.w);
    let p = vec2<f32>(p0.x * cr + p0.y * sr, -p0.x * sr + p0.y * cr) / g.pattern.y;
    let aa = g.resolution.w / g.pattern.y; // one pixel, in cells
    let w = g.pattern.z;
    let kind = u32(g.pattern.x + 0.5);
    let f = fract(p) - 0.5; // -0.5..0.5 within a cell
    if (kind == 1u) {
        let r = 0.5 * w;
        return 1.0 - smoothstep(r - aa, r + aa, length(f));
    }
    if (kind == 2u) {
        // Distance to the nearest cell edge on either axis.
        let d = min(0.5 - abs(f.x), 0.5 - abs(f.y));
        return 1.0 - smoothstep(0.25 * w - aa, 0.25 * w + aa, d);
    }
    if (kind == 3u) {
        return 1.0 - smoothstep(0.25 * w - aa, 0.25 * w + aa, abs(f.y));
    }
    if (kind == 4u) {
        let cell = floor(p);
        let checker = abs((cell.x + cell.y) - 2.0 * floor((cell.x + cell.y) * 0.5));
        // Soften the edges a pixel.
        let edge = smoothstep(0.0, aa, 0.5 - max(abs(f.x), abs(f.y)));
        return checker * edge;
    }
    if (kind == 5u) {
        let d = abs(fract(p.x + p.y) - 0.5);
        return 1.0 - smoothstep(0.25 * w - aa, 0.25 * w + aa, d);
    }
    if (kind == 6u) {
        let y = p.y + 0.18 * sin(p.x * 6.2831853 * 0.5);
        let d = abs(fract(y) - 0.5);
        return 1.0 - smoothstep(0.25 * w - aa, 0.25 * w + aa, d);
    }
    return 0.0;
}

// World-space ray through a pixel: origin (near plane) and unit direction.
fn pixel_ray(frag: vec2<f32>) -> array<vec3<f32>, 2> {
    let ndc = vec2<f32>(frag.x * g.resolution.z * 2.0 - 1.0, 1.0 - frag.y * g.resolution.w * 2.0);
    let n = g.inv_view_proj * vec4<f32>(ndc, 0.0, 1.0);
    let f = g.inv_view_proj * vec4<f32>(ndc, 1.0, 1.0);
    let o = n.xyz / n.w;
    return array<vec3<f32>, 2>(o, normalize(f.xyz / f.w - o));
}

// The screen's average colour, from the small blurred video.
fn screen_average() -> vec3<f32> {
    var acc = vec3<f32>(0.0);
    for (var j = 0; j < 3; j++) {
        for (var i = 0; i < 3; i++) {
            acc += textureSampleLevel(small_tex, video_samp, (vec2<f32>(f32(i), f32(j)) + 0.5) / 3.0, 0.0).rgb;
        }
    }
    return acc / 9.0;
}

// Light from the screen falling on the backdrop behind the device: the screen's colour, fading
// with distance from the device's outline, stronger on the side the screen turns toward.
fn screen_glow(frag: vec2<f32>) -> vec3<f32> {
    let ray = pixel_ray(frag);
    if (abs(ray[1].z) < 1e-4) { return vec3<f32>(0.0); }
    let s = (g.phone.w - ray[0].z) / ray[1].z;
    if (s <= 0.0) { return vec3<f32>(0.0); }
    let p = ray[0] + ray[1] * s;
    let local = (g.inv_model * vec4<f32>(p, 1.0)).xyz;
    let d = max(sd_round_rect(local.xy - vec2<f32>(0.0, g.refl.w), g.phone.xy, g.phone.z), 0.0) / max(g.phone.y, 1e-3);
    let centre = (g.model * vec4<f32>(0.0, 0.0, 0.0, 1.0)).xyz;
    let normal = normalize((g.model * vec4<f32>(0.0, 0.0, 1.0, 0.0)).xyz);
    let toward = p.xy - centre.xy;
    let facing = clamp(0.65 + 0.6 * dot(normal.xy, toward / max(length(toward), 1e-4)), 0.15, 1.0);
    return screen_average() * g.bloom.w * 0.55 * exp(-d * 3.5) * facing;
}

// Averages an 8x8 grid of video samples over each texel of the small blur target.
@fragment
fn fs_downsample(in: BgOut) -> @location(0) vec4<f32> {
    let fw = fwidth(in.uv);
    var acc = vec3<f32>(0.0);
    for (var j = 0; j < 8; j++) {
        for (var i = 0; i < 8; i++) {
            let off = (vec2<f32>(f32(i), f32(j)) + 0.5) / 8.0 - 0.5;
            acc += textureSampleLevel(video_tex, video_samp, video_uv(in.uv + off * fw), 0.0).rgb;
        }
    }
    return vec4<f32>(acc / 64.0, 1.0);
}

// ---------- soft shadow on a plane behind the phone ----------

struct ShOut {
    @builtin(position) pos: vec4<f32>,
    @location(0) local: vec2<f32>,
};

const SHADOW_MARGIN: f32 = 1.5; // covers the widest blur (scale 1.6 x 0.9)

@vertex
fn vs_shadow(@builtin(vertex_index) i: u32) -> ShOut {
    let corners = array<vec2<f32>, 6>(
        vec2<f32>(-1.0, -1.0), vec2<f32>(1.0, -1.0), vec2<f32>(1.0, 1.0),
        vec2<f32>(-1.0, -1.0), vec2<f32>(1.0, 1.0), vec2<f32>(-1.0, 1.0));
    // A hand reaches well past the device: the shadow's card grows to hold it (post.z).
    let local = corners[i] * max(g.phone.xy + vec2<f32>(SHADOW_MARGIN), vec2<f32>(select(0.0, g.post.z + SHADOW_MARGIN, g.shadow_geo.x < 0.5))) + vec2<f32>(0.0, g.refl.w);
    let world = g.model * vec4<f32>(local, 0.0, 1.0);
    var p: vec3<f32>;
    if (g.shadow_geo.x > 0.5) {
        // On the floor: a soft footprint under the device's lower edge, lying flat, deeper the
        // further the shadow distance, nudged away from the light.
        let centre = (g.model * vec4<f32>(0.0, 0.0, 0.0, 1.0)).xyz;
        let depth = g.shadow_geo.z;
        var across = local.x;
        var along = (local.y - g.refl.w) / (g.phone.y + SHADOW_MARGIN);
        if (g.shadow_geo.w > 0.5) {
            across = local.y - g.refl.w;
            along = local.x / (g.phone.x + SHADOW_MARGIN);
        }
        p = vec3<f32>(centre.x + across - g.light_dir.x * depth * 0.5,
                      g.shadow_geo.y,
                      centre.z + along * depth * 1.6);
        if (g.laptop_hinge.z > 0.5) {
            // A laptop: under its base, in the plane the base stands on (in the lid's space).
            let dir = vec3<f32>(0.0, -g.laptop.x, g.laptop.y);
            let up = vec3<f32>(0.0, g.laptop.y, g.laptop.x);
            // The footprint's shape spans the lid's height (local.y -1..1): the base's depth.
            let s = (local.y / g.phone.y * 0.5 + 0.5) * g.laptop.z;
            let q = vec3<f32>(local.x, g.laptop_hinge.x, g.laptop_hinge.y) + dir * s - up * (g.laptop.w + 0.004);
            p = (g.model * vec4<f32>(q, 1.0)).xyz;
        }
    } else {
        // Project the phone's mid-plane onto the shadow plane along the light direction (never forward).
        let travel = -g.light_dir.xyz;
        let s = max((g.phone.w - world.z) / travel.z, 0.0);
        p = world.xyz + travel * s;
    }
    var o: ShOut;
    o.pos = g.view_proj * vec4<f32>(p, 1.0);
    o.local = local;
    return o;
}

fn sd_round_rect(p: vec2<f32>, half: vec2<f32>, r: f32) -> f32 {
    let q = abs(p) - half + vec2<f32>(r);
    return length(max(q, vec2<f32>(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

@fragment
fn fs_shadow(in: ShOut) -> @location(0) vec4<f32> {
    if (floor_light()) { return light_pool(in.local); }
    var d = sd_round_rect(in.local - vec2<f32>(0.0, g.refl.w), g.phone.xy, g.phone.z);
    // The hand holding it, on a wall behind: its limbs' shadows run into the device's (the limbs
    // are in the model's space, as `local` is). A floor shadow is the device's footprint; a hand
    // in the air leaves none there.
    if (g.shadow_geo.x < 0.5) {
        for (var i = 0; i < 4; i++) {
            let w = g.hand_widths[i];
            if (w > 0.0) {
                let a = g.hand_limbs[i].xy;
                let ab = g.hand_limbs[i].zw - a;
                let t = clamp(dot(in.local - a, ab) / max(dot(ab, ab), 1e-6), 0.0, 1.0);
                let dl = length(in.local - a - ab * t) - w;
                // A smooth union: no crease where a limb's shadow meets the next.
                let h = clamp(0.5 + 0.5 * (dl - d) / 0.15, 0.0, 1.0);
                d = mix(dl, d, h) - 0.15 * h * (1.0 - h);
            }
        }
    }
    return shadow_at(d);
}

// A pale colour of its own, on the floor: not a shadow but a light under the device.
fn floor_light() -> bool {
    return g.shadow_geo.x > 0.5 && g.shadow_tint.w > 0.5 && dot(g.shadow_tint.rgb, vec3<f32>(0.2126, 0.7152, 0.0722)) > 0.4;
}

// A light under the device is a pool: brightest under its middle and falling away on every
// side, with no outline. (The device's footprint, as a shadow's is, lay on the floor as an even
// band with an edge along its front and back: a strip light, not a glow.)
fn light_pool(local: vec2<f32>) -> vec4<f32> {
    let e = length((local - vec2<f32>(0.0, g.refl.w)) / (g.phone.xy + vec2<f32>(SHADOW_MARGIN - 0.1)));
    // Seen edge-on (a laptop's floor turns with it, and is side-on halfway through a spin) the
    // pool was one bright line across the frame: it goes as the floor closes to a sliver.
    let jx = dpdx(local);
    let jy = dpdy(local);
    let open = 2.0 * abs(jx.x * jy.y - jx.y * jy.x) / max(dot(jx, jx) + dot(jy, jy), 1e-12);
    // (Half as strong under a laptop: its whole base lies on the floor, so the pool is wide and
    // right against its edge, where it greyed the black the edge has to stand out from.)
    let k = select(1.0, 0.5, g.laptop_hinge.z > 0.5);
    let a = k * g.shadow.x * exp(-e * e * 4.5) * (1.0 - smoothstep(0.75, 1.0, e)) * smoothstep(0.02, 0.1, open);
    return vec4<f32>(g.shadow_tint.rgb * a, a);
}

// The shadow a distance `d` outside the device's outline (inside it when negative).
fn shadow_at(d: f32) -> vec4<f32> {
    // Two lobes: a tighter contact-ish shadow and a wide ambient one.
    let k = g.style.x;
    let tight = 1.0 - smoothstep(-0.12 * k, 0.28 * k, d);
    let wide = 1.0 - smoothstep(-0.3 * k, 0.9 * k, d);
    let a = g.shadow.x * (0.55 * tight + 0.45 * wide * wide);
    let tint = select(g.bg_bottom.rgb * 0.25, g.shadow_tint.rgb, g.shadow_tint.w > 0.5);
    return vec4<f32>(tint * a, a);
}

// ---------- occlusion ----------
// The devices shading themselves. Their depth is drawn alone first (`occl_depth`); from it, for
// each pixel of a device: how much of the room's light its surroundings keep from it (it's in a
// crease: between keys, under a lid), and whether a part of the device stands between it and the
// key light (a button's shadow on the frame). The result is the share of light left, which the
// device's shading multiplies by.

@group(1) @binding(4) var occl_depth: texture_depth_2d;
@group(1) @binding(5) var occl_raw: texture_2d<f32>;

// The point of a device seen at a pixel (world space); w is 0 where there's none.
fn occl_point(px: vec2<i32>) -> vec4<f32> {
    let q = clamp(px, vec2<i32>(0), vec2<i32>(textureDimensions(occl_depth)) - vec2<i32>(1));
    let d = textureLoad(occl_depth, q, 0);
    if (d >= 1.0) { return vec4<f32>(0.0); }
    let ndc = vec2<f32>((f32(q.x) + 0.5) * g.resolution.z * 2.0 - 1.0, 1.0 - (f32(q.y) + 0.5) * g.resolution.w * 2.0);
    let p = g.inv_view_proj * vec4<f32>(ndc, d, 1.0);
    return vec4<f32>(p.xyz / p.w, 1.0);
}

// How far a point is from the camera along its view (the w of its clip position).
fn view_distance(p: vec3<f32>) -> f32 {
    return dot(vec4<f32>(g.view_proj[0].w, g.view_proj[1].w, g.view_proj[2].w, g.view_proj[3].w), vec4<f32>(p, 1.0));
}

const OCCL_TAPS: i32 = 10;
const SHADOW_STEPS: i32 = 14;

@fragment
fn fs_occlusion(in: BgOut) -> @location(0) vec4<f32> {
    let px = vec2<i32>(in.pos.xy);
    let here = occl_point(px);
    if (here.w < 0.5) { return vec4<f32>(1.0); }
    let p = here.xyz;
    // The surface's facing, from its neighbours: across and down, each from the nearer side so
    // an edge doesn't bend it.
    let left = occl_point(px - vec2<i32>(1, 0));
    let right = occl_point(px + vec2<i32>(1, 0));
    let up = occl_point(px - vec2<i32>(0, 1));
    let down = occl_point(px + vec2<i32>(0, 1));
    var dx = right.xyz - p;
    let dxl = p - left.xyz;
    if (right.w < 0.5 || (left.w > 0.5 && dot(dxl, dxl) < dot(dx, dx))) { dx = dxl; }
    var dy = down.xyz - p;
    let dyu = p - up.xyz;
    if (down.w < 0.5 || (up.w > 0.5 && dot(dyu, dyu) < dot(dy, dy))) { dy = dyu; }
    let view = normalize(g.cam_pos.xyz - p);
    var n = cross(dy, dx);
    if (dot(n, n) < 1e-14) { return vec4<f32>(1.0); }
    n = normalize(n);
    if (dot(n, view) < 0.0) { n = -n; }

    // Pixels to a unit of length here.
    let clip = g.view_proj * vec4<f32>(p, 1.0);
    let beside = g.view_proj * vec4<f32>(p + normalize(cross(view, vec3<f32>(0.0, 1.0, 0.0))), 1.0);
    let per_unit = length((beside.xy / beside.w - clip.xy / clip.w) * 0.5 * g.resolution.xy);
    // A different turn and step at each pixel; the smoothing pass evens it out.
    let noise = fract(52.9829189 * fract(dot(in.pos.xy, vec2<f32>(0.06711056, 0.00583715))));

    // Creases, at two sizes (a device is 2 units tall): fine ones (round a key, a button) and
    // broad ones (a lid over its keyboard). Each tap asks how far above this surface its
    // neighbour stands, for how near it is.
    var blocked = 0.0;
    for (var s = 0; s < 2; s++) {
        let radius = select(0.035, 0.22, s == 1);
        let reach = radius * per_unit;
        if (reach < 1.5) { continue; }
        var sum = 0.0;
        for (var i = 0; i < OCCL_TAPS; i++) {
            let turn = (f32(i) + noise) * 2.3999632 + f32(s) * 1.3;
            let away = sqrt((f32(i) + 0.5) / f32(OCCL_TAPS)) * reach;
            let q = occl_point(px + vec2<i32>(round(vec2<f32>(cos(turn), sin(turn)) * away)));
            if (q.w < 0.5) { continue; }
            let v = (q.xyz - p) / radius;
            let vv = dot(v, v);
            sum += max(dot(v, n) - 0.05, 0.0) / (vv + 0.06) * (1.0 - smoothstep(0.5, 1.0, vv));
        }
        blocked += sum / f32(OCCL_TAPS) * select(0.95, 1.15, s == 1);
    }
    let clear = clamp(1.0 - blocked, 0.0, 1.0);

    // The key light: walk toward it and see whether the device is in the way, nearer steps
    // first; a nearer blocker makes a darker shadow.
    let l = normalize(g.light_dir.xyz);
    var shade = 0.0;
    if (dot(n, l) > 0.03) {
        let start = p + n * 0.006;
        for (var i = 0; i < SHADOW_STEPS; i++) {
            let k = (f32(i) + noise) / f32(SHADOW_STEPS);
            let at = start + l * (0.004 + k * k * 0.32);
            let c = g.view_proj * vec4<f32>(at, 1.0);
            let spot = vec2<i32>((c.xy / c.w * vec2<f32>(0.5, -0.5) + 0.5) * g.resolution.xy);
            let q = occl_point(spot);
            if (q.w < 0.5) { continue; }
            // In the way when the device there is nearer the camera than this step, by no more
            // than a part of it is thick.
            let gap = c.w - view_distance(q.xyz);
            if (gap > 0.004 && gap < 0.1) { shade = max(shade, 1.0 - k); }
        }
    }
    return vec4<f32>(clear * (1.0 - 0.55 * shade));
}

// Evens out the noise over each 4 x 4 pixels, keeping to the pixel's own surface (those about
// as far away as it is) so a shadow doesn't leak round an edge.
@fragment
fn fs_occlusion_smooth(in: BgOut) -> @location(0) vec4<f32> {
    let px = vec2<i32>(in.pos.xy);
    let size = vec2<i32>(textureDimensions(occl_depth));
    let d = textureLoad(occl_depth, px, 0);
    if (d >= 1.0) { return vec4<f32>(1.0); }
    var sum = 0.0;
    var weight = 0.0;
    for (var j = -2; j < 2; j++) {
        for (var i = -2; i < 2; i++) {
            let q = clamp(px + vec2<i32>(i, j), vec2<i32>(0), size - vec2<i32>(1));
            let dq = textureLoad(occl_depth, q, 0);
            // 1 - depth falls as 1 / distance, so their ratio compares distances.
            let apart = abs((1.0 - dq) / max(1.0 - d, 1e-7) - 1.0) * 350.0;
            let w = exp(-apart * apart);
            sum += textureLoad(occl_raw, q, 0).r * w;
            weight += w;
        }
    }
    return vec4<f32>(sum / max(weight, 1e-4));
}

// ---------- phone body ----------

struct VIn {
    @location(0) pos: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) material: f32,
    @location(4) color: vec3<f32>,
    @location(5) pbr: vec2<f32>,
};

struct VOut {
    @builtin(position) pos: vec4<f32>,
    @location(0) world: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) material: f32,
    @location(4) color: vec3<f32>,
    @location(5) pbr: vec2<f32>,
};

@vertex
fn vs_phone(in: VIn) -> VOut {
    let world = g.model * vec4<f32>(in.pos, 1.0);
    var o: VOut;
    o.pos = g.view_proj * world;
    o.world = world.xyz;
    o.normal = (g.model * vec4<f32>(in.normal, 0.0)).xyz;
    o.uv = in.uv;
    o.material = in.material;
    o.color = in.color;
    o.pbr = in.pbr;
    return o;
}

fn fresnel(cos_t: f32, f0: f32) -> f32 {
    return f0 + (1.0 - f0) * pow(1.0 - cos_t, 5.0);
}

@vertex
fn vs_reflect(in: VIn) -> VOut {
    let world = g.mirror * vec4<f32>(in.pos, 1.0);
    var o: VOut;
    o.pos = g.view_proj * world;
    o.world = world.xyz;
    o.normal = (g.mirror * vec4<f32>(in.normal, 0.0)).xyz;
    o.uv = in.uv;
    o.material = in.material;
    o.color = in.color;
    o.pbr = in.pbr;
    return o;
}

// Reflection opacity at a mirrored point: fades with depth below the floor.
fn reflection_alpha(world_y: f32) -> f32 {
    let depth = g.refl.y - world_y;
    return g.refl.x * 0.42 * exp(-depth * 1.6) * step(0.0, depth);
}

@fragment
fn fs_reflect_phone(in: VOut) -> @location(0) vec4<f32> {
    let c = phone_color(in);
    let a = reflection_alpha(in.world.y);
    if (a <= 0.0) { discard; }
    return vec4<f32>(shoulder(c) * a, a);
}

@fragment
fn fs_reflect_screen(in: VOut) -> @location(0) vec4<f32> {
    let c = screen_color(in);
    let a = reflection_alpha(in.world.y);
    if (a <= 0.0) { discard; }
    return vec4<f32>(c * a, a);
}

// Motion blur: copy a sub-frame (weighted by the blend constant) into the accumulation. Alpha
// is kept: the Front titles layer is premultiplied, and its coverage matters when composited.
@fragment
fn fs_load(in: BgOut) -> @location(0) vec4<f32> {
    return textureLoad(video_tex, vec2<i32>(in.pos.xy), 0);
}

// ---------- post: lens blur ----------

// Per pixel: lens blur radius (px) and distance from the camera. The device is taken as its
// screen plane (its outline from `phone`); everything else is far away.
@fragment
fn fs_coc(in: BgOut) -> @location(0) vec4<f32> {
    let far_coc = g.dof.x;
    let ray = pixel_ray(in.pos.xy);
    let lo = (g.inv_model * vec4<f32>(ray[0], 1.0)).xyz;
    let ld = (g.inv_model * vec4<f32>(ray[1], 0.0)).xyz;
    if (abs(ld.z) > 1e-5) {
        let s = (g.dof.z - lo.z) / ld.z;
        let lp = lo + ld * s;
        if (s > 0.0 && sd_round_rect(lp.xy - vec2<f32>(0.0, g.refl.w), g.phone.xy, g.phone.z) <= 0.0) {
            let world = (g.model * vec4<f32>(lp, 1.0)).xyz;
            let depth = distance(world, g.cam_pos.xyz);
            let k = clamp(abs(depth - g.dof.y) / g.dof.y * 5.0, 0.0, 1.0);
            return vec4<f32>(far_coc * k, depth, 0.0, 1.0);
        }
    }
    return vec4<f32>(far_coc, 1.0e4, 0.0, 1.0);
}

// Gathers a disc of samples. A sample counts where its own blur reaches this pixel; samples
// behind this pixel are limited to this pixel's blur, so a sharp device doesn't get a halo of
// background.
@fragment
fn fs_dof(in: BgOut) -> @location(0) vec4<f32> {
    let px = vec2<i32>(in.pos.xy);
    let size = vec2<i32>(textureDimensions(video_tex));
    let centre = textureLoad(bg_tex, px, 0).xy;
    // Premultiplied colour and alpha blur together, so a clear background stays clear.
    var acc = textureLoad(video_tex, px, 0);
    var wsum = 1.0;
    let r_max = g.dof.x;
    if (r_max < 0.5) { return acc; }
    for (var i = 0; i < 64; i++) {
        let r = r_max * sqrt((f32(i) + 0.5) / 64.0);
        let a = f32(i) * 2.3999632;
        let q = clamp(vec2<i32>(in.pos.xy + vec2<f32>(cos(a), sin(a)) * r), vec2<i32>(0), size - 1);
        let sc = textureLoad(bg_tex, q, 0).xy;
        var reach = sc.x;
        if (sc.y > centre.y + 0.01) { reach = min(sc.x, centre.x); }
        let w = clamp(reach - r + 1.0, 0.0, 1.0);
        acc += textureLoad(video_tex, q, 0) * w;
        wsum += w;
    }
    return acc / wsum;
}

// ---------- post: bloom ----------

// 4 bilinear taps = a 4x4 box of the source around this texel.
fn box4(uv: vec2<f32>) -> vec3<f32> {
    let t = 1.0 / vec2<f32>(textureDimensions(video_tex));
    var c = textureSampleLevel(video_tex, video_samp, uv + vec2<f32>(-t.x, -t.y), 0.0).rgb;
    c += textureSampleLevel(video_tex, video_samp, uv + vec2<f32>(t.x, -t.y), 0.0).rgb;
    c += textureSampleLevel(video_tex, video_samp, uv + vec2<f32>(-t.x, t.y), 0.0).rgb;
    c += textureSampleLevel(video_tex, video_samp, uv + vec2<f32>(t.x, t.y), 0.0).rgb;
    return c * 0.25;
}

// Keeps what is brighter than the threshold, with a soft knee.
@fragment
fn fs_bloom_prefilter(in: BgOut) -> @location(0) vec4<f32> {
    let c = box4(in.uv);
    let br = max(c.r, max(c.g, c.b));
    let th = g.bloom.y;
    let knee = th * 0.5;
    var soft = clamp(br - th + knee, 0.0, 2.0 * knee);
    soft = soft * soft / (4.0 * knee + 1e-4);
    let w = max(soft, br - th) / max(br, 1e-4);
    return vec4<f32>(c * w, 1.0);
}

@fragment
fn fs_bloom_down(in: BgOut) -> @location(0) vec4<f32> {
    return vec4<f32>(box4(in.uv), 1.0);
}

// 3x3 tent upsample of the smaller level (added onto the larger one).
@fragment
fn fs_bloom_up(in: BgOut) -> @location(0) vec4<f32> {
    let t = 1.0 / vec2<f32>(textureDimensions(video_tex));
    var c = vec3<f32>(0.0);
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let w = (2.0 - abs(f32(i))) * (2.0 - abs(f32(j))) / 16.0;
            c += textureSampleLevel(video_tex, video_samp, in.uv + vec2<f32>(f32(i), f32(j)) * t, 0.0).rgb * w;
        }
    }
    return vec4<f32>(c, 1.0);
}

// ---------- post: final ----------

// Scene (binding 0) + bloom (binding 2) + Front titles (binding 3, premultiplied) to the output.
@fragment
fn fs_final(in: BgOut) -> @location(0) vec4<f32> {
    let px = vec2<i32>(in.pos.xy);
    // Premultiplied throughout: scene, plus glow (which brings its own coverage), then Front titles.
    let scene = textureLoad(video_tex, px, 0);
    var c = scene.rgb;
    var a = scene.a;
    let glow = textureSampleLevel(bg_tex, video_samp, in.uv, 0.0).rgb * g.bloom.x * 0.45;
    c += glow;
    a = max(a, min(max(glow.r, max(glow.g, glow.b)), 1.0));
    let front = textureLoad(small_tex, px, 0);
    c = c * (1.0 - front.a) + front.rgb;
    a = clamp(a * (1.0 - front.a) + front.a, 0.0, 1.0);
    // Outputs are premultiplied in encoded (sRGB) space, as Core Image and video encoders read
    // them: un-premultiply, dither and encode, then premultiply. Opaque pixels are unchanged.
    let straight = select(vec3<f32>(0.0), c / max(a, 1e-5), a > 1e-5);
    let s = dither(clamp(straight, vec3<f32>(0.0), vec3<f32>(1.0)), in.pos.xy);
    let encoded = to_srgb(clamp(s, vec3<f32>(0.0), vec3<f32>(1.0))) * a;
    if (g.post.w > 0.5) {
        return vec4<f32>(encoded, a);
    }
    // sRGB targets encode on write: hand over the linear value that encodes to `encoded`.
    return vec4<f32>(to_linear(encoded), a);
}

// ---------- a hand holding the device ----------

@group(1) @binding(0) var hand_tex: texture_2d<f32>;
@group(1) @binding(1) var hand_samp: sampler;
// height (0.5 flat, a millimetre either way), ambient occlusion, how thin the flesh is, fingernail
@group(1) @binding(2) var hand_detail: texture_2d<f32>;
// The video averaged small: the screen's light on the fingers over it.
@group(1) @binding(3) var hand_screen: texture_2d<f32>;

// How near the ray from `p` along `l` (a unit vector) comes to finger bone `i`: the gap between
// them (negative: it goes through), and how far along the ray that is.
fn limb_ray(p: vec3<f32>, l: vec3<f32>, i: i32) -> vec2<f32> {
    let a = g.limb_a[i].xyz;
    let ab = g.limb_b[i].xyz - a;
    let ao = p - a;
    let abab = max(dot(ab, ab), 1e-8);
    let abl = dot(ab, l);
    let aol = dot(ao, l);
    let aoab = dot(ao, ab);
    let den = abab - abl * abl;
    var s = 0.0;
    if (den > 1e-7) { s = clamp((aoab - aol * abl) / den, 0.0, 1.0); }
    var t = max(s * abl - aol, 0.0);
    s = clamp((aoab + t * abl) / abab, 0.0, 1.0);
    t = max(s * abl - aol, 0.0);
    return vec2<f32>(length(ao + l * t - ab * s) - g.limb_a[i].w, t);
}

// How much of a light along `l` reaches `p` past the fingers: 1 all of it. The shadow's edge is
// sharp where the finger is close and soft where it is far.
fn limb_light(p: vec3<f32>, l: vec3<f32>) -> f32 {
    var lit = 1.0;
    let n = i32(g.limb_n.x + 0.5);
    for (var i = 0; i < 24; i++) {
        if (i >= n) { break; }
        let h = limb_ray(p, l, i);
        // The limbs are rounder than the fingers they stand for: a shadow from one is kept soft
        // and partial, so its outline never shows.
        let soft = 0.03 + 0.34 * h.y;
        lit = min(lit, mix(0.45, 1.0, smoothstep(-soft * 0.4, soft, h.x)));
    }
    return lit;
}

// How closed in `p` is by the fingers near it: 0 open, 1 touched.
fn limb_near(p: vec3<f32>, reach: f32) -> f32 {
    var near = 0.0;
    let n = i32(g.limb_n.x + 0.5);
    for (var i = 0; i < 24; i++) {
        if (i >= n) { break; }
        let a = g.limb_a[i].xyz;
        let ab = g.limb_b[i].xyz - a;
        let s = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-8), 0.0, 1.0);
        let d = length(p - a - ab * s) - g.limb_a[i].w;
        near = max(near, 1.0 - smoothstep(0.0, reach, d));
    }
    return near;
}

fn hash2(p: vec2<f32>) -> vec2<f32> {
    let q = vec2<f32>(dot(p, vec2<f32>(127.1, 311.7)), dot(p, vec2<f32>(269.5, 183.3)));
    return fract(sin(q) * 43758.5453);
}

// The skin's finest relief: a net of furrows between cells, 0 on a cell and 1 in a furrow.
fn skin_cells(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    var d1 = 8.0;
    var d2 = 8.0;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let o = vec2<f32>(f32(x), f32(y));
            let d = length(o + hash2(i + o) - f);
            if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
        }
    }
    return 1.0 - smoothstep(0.0, 0.22, d2 - d1);
}

// The hand's surface height at `uv`, in metres: the baked creases and wrinkles, and under them
// the furrows (`fine` fades those out before they get smaller than a pixel).
fn hand_height(uv: vec2<f32>, fine: f32, nail: f32) -> f32 {
    let baked = (textureSample(hand_detail, hand_samp, uv).r - 0.5) * 0.002;
    let mm = uv * g.post.y * 1000.0;
    let furrows = skin_cells(mm / 0.42) * 0.6 + skin_cells(mm / 0.17 + vec2<f32>(3.7, 1.3)) * 0.4;
    return baked - furrows * 0.000028 * fine * (1.0 - nail);
}

// ---------- the hand's own lights ----------
// A hand is lit as a photographer lights one: a key from above the camera to the left, a rim
// either side from behind (its outline glows on a dark backdrop), a top light and a fill from by
// the lens. They are fixed to the view, so the hand is modelled whichever way the device turns.
// On a dark backdrop the rims lead and the fill all but goes; on a light one the room fills in.
const HAND_LIGHTS: i32 = 5;

// Where light `i` comes from, in view space (x right, y up, z toward the camera), on a light
// backdrop (`dark` 0) and a dark one (1): there the key comes round to the side and a little
// behind, so much of the hand falls into shadow, as in a low-key photograph.
fn hand_light_dir(i: i32, dark: f32) -> vec3<f32> {
    switch i {
        case 0: { return normalize(mix(vec3<f32>(-0.55, 0.62, 0.56), vec3<f32>(0.88, 0.4, -0.08), dark)); }
        case 1: { return normalize(vec3<f32>(0.82, 0.28, -0.5)); }
        case 2: { return normalize(mix(vec3<f32>(-0.86, 0.12, -0.49), vec3<f32>(-0.7, 0.45, -0.55), dark)); }
        case 3: { return normalize(vec3<f32>(0.05, 0.96, -0.27)); }
        default: { return normalize(vec3<f32>(0.5, -0.18, 0.85)); }
    }
}

// Its colour and strength.
fn hand_light_col(i: i32, dark: f32) -> vec3<f32> {
    switch i {
        case 0: { return vec3<f32>(1.0, 0.95, 0.89) * mix(1.15, 1.0, dark); }
        case 1: { return vec3<f32>(1.0, 0.93, 0.86) * mix(0.35, 0.7, dark); }
        case 2: { return vec3<f32>(0.92, 0.95, 1.0) * mix(0.2, 0.3, dark); }
        case 3: { return vec3<f32>(1.0, 0.97, 0.93) * mix(0.3, 0.25, dark); }
        default: { return vec3<f32>(0.95, 0.96, 1.0) * mix(0.32, 0.04, dark); }
    }
}

// How big it is (soft shadows, wide highlights).
fn hand_light_size(i: i32) -> f32 {
    switch i {
        case 0: { return 0.35; }
        case 3: { return 0.5; }
        default: { return 0.25; }
    }
}

// The camera's axes in the world (right, up, toward the camera), from the view-projection:
// its last row is the view's depth axis, its first the view's x.
fn view_axes() -> mat3x3<f32> {
    let m = g.view_proj;
    let back = -normalize(vec3<f32>(m[0].w, m[1].w, m[2].w));
    let x = vec3<f32>(m[0].x, m[1].x, m[2].x);
    let right = normalize(x - back * dot(x, back));
    return mat3x3<f32>(right, cross(back, right), back);
}

// The device as a box with rounded sides, in its own space: the distance from `p` to it.
fn sd_phone(p: vec3<f32>) -> f32 {
    let r = min(g.phone.z, min(g.phone.x, g.phone.y));
    let q = abs(p.xy) - g.phone.xy + vec2<f32>(r);
    let w = vec2<f32>(length(max(q, vec2<f32>(0.0))) + min(max(q.x, q.y), 0.0) - r, abs(p.z) - g.dof.z);
    return min(max(w.x, w.y), 0.0) + length(max(w, vec2<f32>(0.0)));
}

// How much of a light along `l` reaches `p` past the device: its edge sharp near the device and
// softer further off, wider for a bigger light (stepping along the ray, the nearest it passes).
fn phone_light(p: vec3<f32>, l: vec3<f32>, size: f32) -> f32 {
    var lit = 1.0;
    var t = 0.0;
    let unit = g.phone.y;
    for (var i = 0; i < 24; i++) {
        let h = sd_phone(p + l * t);
        lit = min(lit, clamp(h / (size * 0.6 * max(t, 0.02 * unit)), 0.0, 1.0));
        t += clamp(h, 0.01 * unit, 0.3 * unit);
        if (lit < 0.005 || t > 3.0 * unit) { break; }
    }
    return smoothstep(0.0, 1.0, lit);
}

// A highlight's shape (GGX, with its visibility term), widened for a light of `size`.
fn ggx(n: vec3<f32>, h: vec3<f32>, ndv: f32, nl: f32, rough: f32, size: f32) -> f32 {
    let a = min(rough * rough + size * 0.12, 1.0);
    let a2 = a * a;
    let nh = max(dot(n, h), 0.0);
    let dd = nh * nh * (a2 - 1.0) + 1.0;
    let k = a * 0.5;
    let vis = 0.25 / max((nl * (1.0 - k) + k) * (ndv * (1.0 - k) + k), 1e-4);
    return a2 / (3.14159 * dd * dd) * vis;
}

// A shadow in skin: light that went in nearby comes out in it, red the most, so its edge warms.
fn skin_shadow(s: f32) -> vec3<f32> {
    let c = clamp(s, 0.0, 1.0);
    return mix(vec3<f32>(c), pow(vec3<f32>(c), vec3<f32>(0.5, 0.82, 1.0)), 0.45);
}

@fragment
fn fs_hand(in: VOut) -> @location(0) vec4<f32> {
    let ng = normalize(in.normal);
    let v = normalize(g.cam_pos.xyz - in.world);
    let base = textureSample(hand_tex, hand_samp, in.uv).rgb;
    let det = textureSample(hand_detail, hand_samp, in.uv);
    let nail = det.a;

    // The relief turns the normal: the height's slope along the texture's axes, carried into the
    // world by how the texture lies on the surface here (its derivatives across the pixel).
    let dp1 = dpdx(in.world);
    let dp2 = dpdy(in.world);
    let duv1 = dpdx(in.uv);
    let duv2 = dpdy(in.uv);
    let metre = g.post.x * length(g.model[1].xyz);             // world units to a metre of hand
    let px_mm = length(duv1) * g.post.y * 1000.0;              // millimetres of skin under a pixel
    let fine = 1.0 - smoothstep(0.05, 0.14, px_mm);
    let e = max(0.5 / f32(textureDimensions(hand_detail).x), length(duv1) * 0.5);
    let hu = (hand_height(in.uv + vec2<f32>(e, 0.0), fine, nail) - hand_height(in.uv - vec2<f32>(e, 0.0), fine, nail)) / (2.0 * e);
    let hv = (hand_height(in.uv + vec2<f32>(0.0, e), fine, nail) - hand_height(in.uv - vec2<f32>(0.0, e), fine, nail)) / (2.0 * e);
    let dhdx = (hu * duv1.x + hv * duv1.y) * metre;
    let dhdy = (hu * duv2.x + hv * duv2.y) * metre;
    let r1 = cross(dp2, ng);
    let r2 = cross(ng, dp1);
    let det3 = dot(dp1, r1);
    let n = normalize(abs(det3) * ng - sign(det3) * (dhdx * r1 + dhdy * r2));

    let ndv = max(dot(n, v), 0.0);
    let p = (g.inv_model * vec4<f32>(in.world, 1.0)).xyz;
    let n_own = normalize((g.inv_model * vec4<f32>(ng, 0.0)).xyz);
    let albedo = base;
    // Light scatters under skin, red furthest: red is lit as if the surface were smooth and goes
    // on round past where it turns from the light, blue sees every furrow and stops at the edge.
    let n_red = normalize(mix(n, ng, 0.75));
    let n_green = normalize(mix(n, ng, 0.35));
    let wrap = vec3<f32>(0.32, 0.14, 0.07);
    let axes = view_axes();
    // A backdrop counts as light if any of it is (a gradient that runs dark is still a light scene).
    let backdrop = max(dot(g.bg_top.rgb, vec3<f32>(0.2126, 0.7152, 0.0722)), dot(g.bg_bottom.rgb, vec3<f32>(0.2126, 0.7152, 0.0722)));
    let dark = 1.0 - smoothstep(0.03, 0.3, backdrop);
    let exposure = mix(1.0, g.env.x, 0.5);
    let rough = mix(0.48, 0.2, nail);
    let f0 = mix(0.028, 0.05, nail);
    var lit = vec3<f32>(0.0);
    var shine = vec3<f32>(0.0);
    var through = vec3<f32>(0.0);
    for (var i = 0; i < HAND_LIGHTS; i++) {
        let l = normalize(axes * hand_light_dir(i, dark));
        let col = hand_light_col(i, dark) * exposure;
        let size = hand_light_size(i);
        let l_own = normalize((g.inv_model * vec4<f32>(l, 0.0)).xyz);
        // The device in the way, and (for the key) a finger in the way of it.
        var s = phone_light(p + n_own * 0.01 * g.phone.y, l_own, size);
        if (i == 0) { s = min(s, limb_light(p + n_own * 0.012, l_own)); }
        let ndl = vec3<f32>(dot(n_red, l), dot(n_green, l), dot(n, l));
        lit += col * max((ndl + wrap) / (1.0 + wrap), vec3<f32>(0.0)) * skin_shadow(s);
        // Its highlight: the skin's oil, broken up by the furrows (they turn `n`), wider for a
        // bigger light.
        // Two lobes: a sharp one from the film of oil, a broad one from the skin under it.
        let h = normalize(l + v);
        let nl = max(dot(n, l), 0.0);
        let fr = f0 + (1.0 - f0) * pow(1.0 - max(dot(v, h), 0.0), 5.0);
        let lobes = mix(0.28 * ggx(n, h, ndv, nl, rough * 0.72, size) + 0.72 * ggx(n, h, ndv, nl, rough, size),
                        0.5 * ggx(n, h, ndv, nl, 0.14, size * 0.4) + 0.5 * ggx(n, h, ndv, nl, 0.3, size * 1.5), nail);
        shine += col * fr * nl * s * lobes;
        // Thin flesh (fingers, their tips, the web of the thumb) glows red with a light behind it.
        let behind = max(dot(-ng, l), 0.0) * (0.35 + 0.65 * pow(max(dot(v, -l), 0.0), 2.0));
        through += col * behind * s;
    }
    // The room's own light fills in, more on a light backdrop.
    let room = vec3<f32>(irradiance(n_red).r, irradiance(n_green).g, irradiance(n).b) * mix(0.5, 0.07, dark);
    // The screen lights what is over it and turned towards it, in its own colours.
    let over = p.z - g.dof.z;
    let beside = max(abs(p.x) - g.phone.x, abs(p.y) - g.phone.y);
    let screen_d = (vec2<f32>(p.x / g.phone.x, -p.y / g.phone.y) * 0.5) * g.screen_uv.xy + 0.5 + g.screen_uv.zw;
    let screen_light = textureSampleLevel(hand_screen, hand_samp, video_uv(clamp(screen_d, vec2<f32>(0.0), vec2<f32>(1.0))), 0.0).rgb;
    let glow = screen_light * (1.0 - clamp(g.style.y, 0.0, 1.0)) * smoothstep(-0.02, 0.03, over) * exp(-max(over, 0.0) / 0.42)
        * (1.0 - smoothstep(-0.05, 0.3, beside)) * pow(clamp(0.5 - 0.5 * n_own.z, 0.0, 1.0), 1.5) * 0.62;
    let glows = (through * 0.3 + irradiance(-ng) * 0.1) * vec3<f32>(1.0, 0.36, 0.24) * (0.15 + 0.85 * det.b);
    // Shadow in skin is warm: where little light reaches (between fingers, in creases, against
    // the device) red is lost last.
    let q = abs(p) - vec3<f32>(g.phone.x, g.phone.y, g.dof.z);
    let gap = length(max(q, vec3<f32>(0.0))) + min(max(q.x, max(q.y, q.z)), 0.0);
    // Over the glass there is the screen's own light: only what all but touches it is closed in.
    let open = max(smoothstep(-0.01, 0.16, gap), smoothstep(0.0, 0.035, over) * (1.0 - smoothstep(-0.04, 0.02, beside)));
    let shade = mix(0.38, 1.0, open) * mix(1.0, det.g, 0.85);
    let occl = pow(vec3<f32>(shade), vec3<f32>(0.72, 1.0, 1.12));
    let crease = pow(vec3<f32>(mix(1.0, det.g, 0.45)), vec3<f32>(0.72, 1.0, 1.12));
    let diffuse = albedo * (lit * crease + room * occl + glow) + albedo * glows;
    // The room in the skin's sheen, and the lights' own highlights.
    let r = reflect(-v, n);
    let fe = f0 + (1.0 - f0) * pow(1.0 - ndv, 5.0) * mix(0.5, 0.9, nail);
    let spec = env_lod_at(r, env_lod(rough)) * fe * shade * mix(mix(0.5, 0.25, dark), 1.0, nail) + shine * mix(1.0, det.g, 0.7);
    // Fine hairs catch light at grazing angles.
    let sheen = irradiance(ng) * pow(1.0 - max(dot(ng, v), 0.0), 3.0) * 0.05 * (1.0 - nail);
    return vec4<f32>(shoulder(diffuse + spec + sheen), 1.0);
}

@fragment
fn fs_phone(in: VOut) -> @location(0) vec4<f32> {
    let lit = textureLoad(occl_tex, vec2<i32>(in.pos.xy), 0).r;
    return vec4<f32>(shoulder(phone_color(in) * lit), 1.0);
}

fn phone_color(in: VOut) -> vec3<f32> {
    let n = normalize(in.normal);
    let v = normalize(g.cam_pos.xyz - in.world);
    let l = g.light_dir.xyz;
    let h = normalize(l + v);
    let r = reflect(-v, n);
    let ndl = max(dot(n, l), 0.0);
    let ndv = max(dot(n, v), 0.0);
    // The metal's grain, in cells fixed to the surface, and how finely the pixel resolves them.
    // Screen-space derivatives are only defined outside branches that differ pixel to pixel, so
    // this is worked out here, before the materials part ways.
    let grain_cell = (g.inv_model * vec4<f32>(in.world, 1.0)).xyz * 620.0;
    let grain_step = length(fwidth(grain_cell));
    let grain_fine = 1.0 - smoothstep(0.3, 0.8, grain_step);
    let grain_wide = 1.0 - smoothstep(0.35, 0.9, grain_step / 3.5);
    // Negative grain selects satin-brushed metal (currently the Duo rails).
    // Evaluate derivatives before material branches to retain valid uniform control flow.
    let brush_coord = dot(grain_cell.xz, vec2<f32>(0.81, 0.59));
    let brush_filter = 1.0 - smoothstep(0.25, 0.75, fwidth(brush_coord));
    // Geometric specular anti-aliasing (Tokuyoshi / Kaplanyan): widen roughness where the normal
    // curves sharply across a single pixel (outer rail curves, lens collars, flash/LiDAR rings,
    // button chamfers) so narrow bevels and diagonal silhouettes filter smoothly instead of
    // stair-stepping or sparkling.
    let dndx = dpdx(n);
    let dndy = dpdy(n);
    let spec_aa = min(1.5 * (dot(dndx, dndx) + dot(dndy, dndy)), 0.45);
    // Derivatives must be evaluated before branching by material. Optical UVs
    // reconstruct a tangent frame which follows each folding leaf and reflection.
    let world_dx = dpdx(in.world);
    let world_dy = dpdy(in.world);
    let uv_dx = dpdx(in.uv);
    let uv_dy = dpdy(in.uv);
    let optic_aa = max(length(fwidth(in.uv)), 0.001);

    var c: vec3<f32>;
    if (g.clay.w > 0.5) {
        // Clay: one soft matte material everywhere, lit by the studio, with a faint sheen so
        // the form still reads.
        let sheen = env_lod_at(r, env_lod(0.55)) * fresnel(ndv, 0.04) * 0.5;
        c = g.clay.rgb * irradiance(n) * 1.15 + sheen;
    } else if (g.refl.z > 0.5) {
        // Flat device: matte near-black bezel with a faint rim so it reads on dark backgrounds.
        let rim = pow(1.0 - ndv, 3.0) * 0.06;
        c = select(vec3<f32>(0.006), vec3<f32>(0.03), in.material < 0.5) + vec3<f32>(rim) * 0.2 + vec3<f32>(0.004) * ndl;
    } else if (in.material > 6.5) {
        // Absorbing display mask with restrained AR glass, never a grey raised sticker.
        let mask_f = fresnel(ndv, 0.008);
        // (Its ceiling keeps it darker than a dark app's background round it: lighter, the
        // island was a grey pill on the screen.)
        c = in.color + min(env_lod_at(r, env_lod(0.09)) * mask_f * 0.30, vec3<f32>(0.004));
    } else if (in.material > 4.5 && in.material < 5.5) {
        let determinant = uv_dx.x * uv_dy.y - uv_dx.y * uv_dy.x;
        let handedness = select(-1.0, 1.0, determinant >= 0.0);
        let tx = normalize((world_dx * uv_dy.y - world_dy * uv_dx.y) * handedness);
        let ty = normalize((world_dy * uv_dx.x - world_dx * uv_dy.x) * handedness);
        let view_xy = vec2<f32>(dot(v, tx), dot(v, ty));
        let ray = view_xy / max(ndv, 0.18);
        let deep_uv = in.uv - ray * in.pbr.y;
        let radius = length(deep_uv);
        var pupil_radius = radius;
        if (in.material > 5.15) {
            // Rounded-square telephoto aperture, behind the same circular cover.
            let q = abs(deep_uv);
            pupil_radius = pow(pow(q.x, 6.0) + pow(q.y, 6.0), 1.0 / 6.0);
        } else if (in.material > 5.05) {
            // Six-sided main-camera iris. Keep its silhouette in the optical depth plane.
            let q = abs(deep_uv);
            pupil_radius = max(q.x, 0.5 * q.x + 0.8660254 * q.y);
        }
        let pupil = 1.0 - smoothstep(in.pbr.x - optic_aa, in.pbr.x + optic_aa, pupil_radius);
        let cavity = 1.0 - smoothstep(0.75, 0.98, radius);
        let curved = normalize(n + tx * deep_uv.x * 0.48 + ty * deep_uv.y * 0.48);
        let rear_uv = in.uv - ray * (in.pbr.y + 0.14);
        let rear_normal = normalize(n - tx * rear_uv.x * 0.32 - ty * rear_uv.y * 0.32);
        let size = max(length(g.model[1].xyz) * max(g.phone.x, g.phone.y), 1e-4);
        let at = (in.world - g.model[3].xyz) / size;
        let room = 2.0;
        let b = dot(at, r);
        let near = normalize(at + r * (sqrt(max(b * b - dot(at, at) + room * room, 0.0)) - b));
        // Dark absorbing barrel; coloured AR reflections are carried by curved
        // elements rather than bright painted rings. A pupil lies behind them.
        let element = env_lod_at(reflect(-v, curved), env_lod(0.07));
        let rear = env_lod_at(reflect(-v, rear_normal), env_lod(0.11));
        let coating = mix(in.color, vec3<f32>(0.38, 0.20, 0.52), pow(1.0 - ndv, 2.0));
        var interior = vec3<f32>(0.0015, 0.002, 0.003) + element * coating * 0.085 * cavity;
        interior += rear * vec3<f32>(0.16, 0.35, 0.24) * 0.035 * cavity;
        interior *= mix(1.0, 0.12, pupil);
        // Both rolled off: facing a softbox square on, the elements and the cover took enough
        // of it to turn the lens a milky grey-green with its iris drawn in. A lens is black
        // glass with light moving in it, from any side.
        interior = interior / (vec3<f32>(1.0) + interior / 0.02);
        // Flat sapphire remains continuous across pupil and barrel, independent
        // of the internal curved reflections; its normal is the actual leaf normal.
        let cover_f = fresnel(ndv, 0.035);
        let cover = env_lod_at(near, env_lod(0.025)) * cover_f;
        c = interior * (1.0 - cover_f) + cover / (vec3<f32>(1.0) + cover / 0.035);
    } else if (in.material > 2.5) {
        // A loaded model's part: its own colour, metalness and roughness. Metals tint their
        // reflections and have no diffuse; rough surfaces get a wider, dimmer highlight.
        let metal = clamp(in.pbr.x, 0.0, 1.0);
        let base_rough = clamp(in.pbr.y, 0.04, 1.0);
        let rough = sqrt(clamp(base_rough * base_rough + spec_aa, 0.0016, 1.0));
        let f0 = mix(vec3<f32>(0.04), in.color, metal);
        // Rough surfaces see less of the grazing-angle boost (split-sum approximation).
        let f = f0 + (max(vec3<f32>(1.0 - rough), f0) - f0) * pow(1.0 - ndv, 5.0);
        let tint_k = select(1.0, 0.25, g.laptop_hinge.z > 0.5);
        let diffuse = in.color * (1.0 - metal) * env_lod_tinted(n, ENV_LEVELS, tint_k);
        // The studio's lights are close, not at infinity: what a point reflects depends on
        // where on the device it is, so a flat face carries a soft sweep of light across it
        // instead of one even tone. The reflection is taken where the ray meets a room a
        // couple of device lengths across.
        let size = max(length(g.model[1].xyz) * max(g.phone.x, g.phone.y), 1e-4);
        let at = (in.world - g.model[3].xyz) / size;
        let room = 2.0;
        let b = dot(at, r);
        let near = normalize(at + r * (sqrt(max(b * b - dot(at, at) + room * room, 0.0)) - b));
        // The backdrop's wash is an even glow from every side: right for a satin surface, which
        // blurs whatever it sees, wrong for a mirror, which then shows one flat tone instead of
        // the studio's lights against a dim room. Polished metal keeps only a little of it.
        let polish = metal * (1.0 - smoothstep(0.1, 0.3, base_rough));
        let spec_k = tint_k * (1.0 - 0.85 * polish);
        c = diffuse + env_lod_tinted(near, env_lod(rough), spec_k) * f;
        // A broad directional reflection lobe gives brushed titanium a satin sweep.
        // Other materials keep the existing isotropic shading path.
        if (in.uv.y < 0.0) {
            let axis = normalize(g.model[1].xyz);
            let tangent_raw = axis - n * dot(axis, n);
            let fallback = cross(n, normalize(g.model[0].xyz));
            let tangent = normalize(select(fallback, tangent_raw, dot(tangent_raw, tangent_raw) > 0.01));
            let spread = 0.18 * abs(in.uv.y);
            let streak = (env_lod_tinted(normalize(near + tangent * spread), env_lod(rough), spec_k)
                        + env_lod_tinted(normalize(near - tangent * spread), env_lod(rough), spec_k)) * 0.5;
            c = diffuse + mix(env_lod_tinted(near, env_lod(rough), spec_k), streak, 0.65) * f;
            let brush = sin(brush_coord * 6.2831853) * sin(brush_coord * 2.3999632);
            c *= 1.0 + brush * 0.025 * brush_filter * abs(in.uv.y);
        }
        // Light also falls off from the lit end of the device to the far one.
        let along = dot(in.world - g.model[3].xyz, l) / size;
        c *= 1.0 + 0.11 * clamp(along, -1.0, 1.0);
        // Blasted metal: a fine grain fixed to the surface. It fades out before its cells get
        // smaller than a pixel, so it shows in a close-up and never shimmers at a distance.
        if (in.uv.y > 0.0 && grain_fine > 0.0) {
            let id = floor(grain_cell);
            let speck = hash(id.xy + id.z * vec2<f32>(37.0, 17.0)) - 0.5;
            c *= 1.0 + speck * 0.09 * grain_fine * in.uv.y;
        }
        // Grain above 1 is a coarser blast as well (the Duo's spine): soft mottling a few
        // cells wide, which still reads when the whole device is in frame.
        if (in.uv.y > 1.0 && grain_wide > 0.0) {
            c *= 1.0 + (grain_noise(grain_cell / 3.5) + grain_noise(grain_cell / 1.6) - 1.0) * 0.36 * grain_wide * (in.uv.y - 1.0);
        }
        // Contact shadows baked into the mesh where parts meet.
        c *= 1.0 - clamp(in.uv.x, 0.0, 1.0);
        // Behind glass: the flat sapphire pane over a camera reflects the studio sharply, in one
        // unbroken sweep across the ring of cover glass and the opening inside it.
        if (in.material > 5.5) {
            // Frosted glass: a soft substrate beneath a separate dielectric coat.
            let coat_f = fresnel(ndv, 0.04);
            // (Etched, the coat blurs the studio to a sheen. Smoother, it showed a softbox's
            // edge as a line across the back when the device faced the light.)
            let coat_rough = sqrt(0.36 * 0.36 + spec_aa);
            c = c * (1.0 - coat_f) + env_lod_tinted(near, env_lod(coat_rough), tint_k) * coat_f;
        }
        if (in.material > 3.5 && in.material < 4.5) {
            var pane = normalize(g.model[2].xyz);
            if (dot(pane, v) < 0.0) { pane = -pane; }
            let ndp = max(dot(pane, v), 0.0);
            let fp = 0.018 + 0.942 * pow(1.0 - ndp, 5.0);
            // The inside is lit only through the glass, so it sits darker than the open metal.
            // Taken in the same near room as the cover glass beside it, so the two join up.
            let rp = reflect(-v, pane);
            let bp = dot(at, rp);
            let near_p = normalize(at + rp * (sqrt(max(bp * bp - dot(at, at) + room * room, 0.0)) - bp));
            c = c * 0.54 * (1.0 - fp) + env_lod_at(near_p, env_lod(0.032)) * fp;
            // Dual-stage optical AR coating reflections: a cool violet outer element sheen and a
            // deeper curved emerald-cyan caustic from the internal glass group.
            let inner1 = normalize(pane * 0.92 + n * 0.40);
            let inner2 = normalize(pane * 0.78 - n * 0.35);
            c += env_lod_at(reflect(-v, inner1), env_lod(0.09)) * vec3<f32>(0.38, 0.48, 0.95) * 0.008;
            c += env_lod_at(reflect(-v, inner2), env_lod(0.14)) * vec3<f32>(0.30, 0.85, 0.65) * 0.007;
        }
    } else if (in.material < 0.5) {
        // Brushed metal frame.
        let albedo = vec3<f32>(0.62, 0.63, 0.66);
        c = albedo * env_lod_at(r, env_lod(0.32)) + albedo * irradiance(n) * 0.05;
    } else if (in.material < 1.5) {
        // Black front Ceramic Shield glass (bezel): uses the same near-room studio reflection as
        // the display so one continuous reflection sweeps across the front without bright edge
        // sparkles along the glass-to-rail join.
        let front_axis = normalize(g.model[2].xyz);
        let face_n = select(-front_axis, front_axis, dot(front_axis, v) >= 0.0);
        let glass_n = normalize(mix(face_n, n, 0.35));
        let glass_r = reflect(-v, glass_n);
        let glass_ndv = max(dot(glass_n, v), 0.0);
        let size = max(length(g.model[1].xyz) * max(g.phone.x, g.phone.y), 1e-4);
        let at = (in.world - g.model[3].xyz) / size;
        let room = 2.0;
        let b = dot(at, glass_r);
        let near = normalize(at + glass_r * (sqrt(max(b * b - dot(at, at) + room * room, 0.0)) - b));
        let f = fresnel(glass_ndv, 0.036);
        let glass_rough = sqrt(clamp(0.035 * 0.035 + spec_aa, 0.0012, 1.0));
        let glass_refl = env_lod_at(near, env_lod(glass_rough)) * f * 0.48;
        // Rolled off softly, never clipped: a hard ceiling flattened every bright reflection
        // into one even grey band, which read as painted plastic rather than black glass.
        // Ceiling measured off Apple's own Duo model in Matte: its border sits at ~25/255 and
        // only lifts toward ~50 where the glass rolls over at the edge.
        // A phone's border (its colour's red says so) is deeper: it sits against the app, and
        // has to stay darker than a dark app's background, as Matte's iPhone border does (5-14).
        let deep = step(0.5, in.color.r);
        c = vec3<f32>(mix(0.0035, 0.0012, deep)) + glass_refl / (vec3<f32>(1.0) + glass_refl / mix(0.016, 0.0042, deep));
    } else {
        // Back: dark satin glass.
        let albedo = vec3<f32>(0.03, 0.032, 0.036);
        c = albedo * irradiance(n) + env_lod_at(r, env_lod(0.4)) * fresnel(ndv, 0.04) * 0.8;
    }
    // A shoulder on the brightest tones: a pale device turned square to the key light went to
    // flat white over its whole back, the camera plateau lost in it. Below 0.6 nothing changes.
    let lum = dot(c, vec3<f32>(0.2126, 0.7152, 0.0722));
    if (lum > 0.6) {
        c *= (0.6 + 0.34 * (1.0 - exp(-(lum - 0.6) / 0.34))) / lum;
    }
    return c;
}

// ---------- screen ----------

@fragment
fn fs_screen(in: VOut) -> @location(0) vec4<f32> {
    return vec4<f32>(screen_color(in), 1.0);
}

// Blurs the censored rectangles: a wide 24-tap frosted blur, slightly flattened, so nothing
// underneath can be read.
fn censor_layer(d: vec2<f32>, base: vec3<f32>) -> vec3<f32> {
    var c = base;
    let n = u32(g.censor_params.x + 0.5);
    let aspect = g.bg_params.z;
    let r = g.censor_params.y;
    for (var i = 0u; i < 32u; i++) {
        if (i >= n) { break; }
        let rc = g.censor[i];
        let q = (d - rc.xy) / max(rc.zw, vec2<f32>(1e-4));
        if (q.x >= 0.0 && q.x <= 1.0 && q.y >= 0.0 && q.y <= 1.0) {
            var acc = vec3<f32>(0.0);
            for (var k = 0; k < 24; k++) {
                let a = f32(k) * 0.2617994;
                let rad = r * (0.35 + 0.65 * f32(k % 3) / 2.0);
                let off = vec2<f32>(cos(a) / aspect, sin(a)) * rad;
                acc += textureSampleLevel(video_tex, video_samp, video_uv(d + off), 0.0).rgb;
            }
            let blurred = acc / 24.0;
            let luma = dot(blurred, vec3<f32>(0.2126, 0.7152, 0.0722));
            c = mix(blurred, vec3<f32>(luma), 0.25);
        }
    }
    return c;
}

// Ripples for touches, and (optionally) paint over the touch indicators recorded in the video by
// filling each with colours sampled just outside it. `aa` is one pixel in screen heights.
fn touch_layer(d: vec2<f32>, base: vec3<f32>, aa: f32) -> vec3<f32> {
    var c = base;
    let n = u32(g.touch_params.z + 0.5);
    let aspect = g.bg_params.z;
    for (var i = 0u; i < 8u; i++) {
        if (i >= n) { break; }
        let a = g.touches[2u * i];
        let b = g.touches[2u * i + 1u];
        let p = (d - a.xy) * vec2<f32>(aspect, 1.0);
        let dist = length(p);
        if (b.w > 0.5) {
            let r = g.touch_params.y;
            let cover = 1.0 - smoothstep(r * 1.05, r * 1.25, dist);
            if (cover > 0.0) {
                var acc = vec3<f32>(0.0);
                var wsum = 0.0;
                for (var k = 0; k < 12; k++) {
                    let ang = f32(k) * 0.5235988;
                    let off = vec2<f32>(cos(ang), sin(ang)) * r * 1.4;
                    let s = textureSampleLevel(video_tex, video_samp, video_uv(a.xy + off / vec2<f32>(aspect, 1.0)), 0.0).rgb;
                    let w = 1.0 / (dot(p - off, p - off) + 1e-5);
                    acc += s * w;
                    wsum += w;
                }
                c = mix(c, acc / wsum, cover);
            }
        }
        let col = g.ripple_color.rgb;
        // Fill: soft-edged dot.
        let fill = (1.0 - smoothstep(a.z - aa, a.z + aa, dist)) * a.w;
        c = mix(c, col, fill);
        // Ring: anti-aliased band.
        let band = 1.0 - smoothstep(b.z * 0.5 - aa, b.z * 0.5 + aa, abs(dist - b.x));
        c = mix(c, col, band * b.y);
    }
    return c;
}

// Signed distance to the arrow (a polygon, corners in order), negative inside.
fn sd_arrow(p: vec2<f32>) -> f32 {
    // The macOS arrow, its tip at the origin, x right, y down, 1 tall.
    var v = array<vec2<f32>, 7>(
        vec2<f32>(0.0, 0.0), vec2<f32>(0.0, 0.8), vec2<f32>(0.19, 0.62), vec2<f32>(0.32, 0.93),
        vec2<f32>(0.45, 0.87), vec2<f32>(0.32, 0.57), vec2<f32>(0.57, 0.57));
    var d = dot(p - v[0], p - v[0]);
    var s = 1.0;
    var j = 6u;
    for (var i = 0u; i < 7u; i++) {
        let e = v[j] - v[i];
        let w = p - v[i];
        let b = w - e * clamp(dot(w, e) / dot(e, e), 0.0, 1.0);
        d = min(d, dot(b, b));
        let c1 = p.y >= v[i].y;
        let c2 = v[j].y > p.y;
        let c3 = e.x * w.y > e.y * w.x;
        if ((c1 && c2 && c3) || (!c1 && !c2 && !c3)) { s = -s; }
        j = i;
    }
    return s * sqrt(d);
}

// The pointer Orbito draws on a Mac recording: a black arrow with a white edge and a soft shadow,
// its tip at the recorded point. `aa` is one pixel in screen heights.
fn pointer_layer(d: vec2<f32>, base: vec3<f32>, aa: f32) -> vec3<f32> {
    let h = g.pointer.z;
    if (g.pointer.w <= 0.001 || h <= 0.0) { return base; }
    let aspect = g.bg_params.z;
    let p = (d - g.pointer.xy) * vec2<f32>(aspect, 1.0) / h;
    let px = aa / h;
    let edge = 0.06;
    let dist = sd_arrow(p);
    let shadow = sd_arrow(p - vec2<f32>(0.03, 0.06));
    var c = mix(base, base * 0.55, (1.0 - smoothstep(-0.02, 0.12, shadow)) * 0.5 * g.pointer.w);
    c = mix(c, vec3<f32>(1.0), (1.0 - smoothstep(edge - px, edge + px, dist)) * g.pointer.w);
    c = mix(c, vec3<f32>(0.0), (1.0 - smoothstep(-px, px, dist)) * g.pointer.w);
    return c;
}

// Controls picked out on the screen: an outline just round each, the rest of the screen dimmed
// for a spotlight. Drawn on the screen itself, so it's in perspective and moves with the device.
// `aa` is one pixel in screen heights.
fn highlight_layer(d: vec2<f32>, base: vec3<f32>, aa: f32) -> vec3<f32> {
    var c = base;
    let aspect = g.bg_params.z;
    // The spotlight: dim what's outside every lit control (the darkest dim wins).
    var shade = 0.0;
    for (var i = 0u; i < 2u; i++) {
        let fx = g.highlight_fx[i];
        if (fx.x <= 0.001) { continue; }
        let rc = g.highlight[i];
        let half = rc.zw * 0.5 * vec2<f32>(aspect, 1.0) + vec2<f32>(fx.z);
        let p = d * vec2<f32>(aspect, 1.0) - (rc.xy + rc.zw * 0.5) * vec2<f32>(aspect, 1.0);
        let dist = sd_round_rect(p, half, min(fx.w + fx.z, min(half.x, half.y)));
        shade = max(shade, fx.y * fx.x * smoothstep(-aa, 0.02, dist));
    }
    c *= 1.0 - shade;
    for (var i = 0u; i < 2u; i++) {
        let fx = g.highlight_fx[i];
        if (fx.x <= 0.001) { continue; }
        let rc = g.highlight[i];
        let col = g.highlight_color[i];
        let half = rc.zw * 0.5 * vec2<f32>(aspect, 1.0) + vec2<f32>(fx.z);
        let p = d * vec2<f32>(aspect, 1.0) - (rc.xy + rc.zw * 0.5) * vec2<f32>(aspect, 1.0);
        let dist = sd_round_rect(p, half, min(fx.w + fx.z, min(half.x, half.y)));
        // A line `col.w` wide lying just outside the room round the control, with a soft glow.
        let w = max(col.w, aa);
        let line = 1.0 - smoothstep(w * 0.5 - aa, w * 0.5 + aa, abs(dist - w * 0.5));
        let glow = exp(-max(dist - w, 0.0) / max(w * 1.5, aa)) * step(0.0, dist) * 0.25;
        c = mix(c, col.rgb, clamp(line + glow * (1.0 - line), 0.0, 1.0) * fx.x * select(1.0, 0.0, col.w <= 0.0));
    }
    return c;
}

fn screen_color(in: VOut) -> vec3<f32> {
    let d = (in.uv - 0.5) * g.screen_uv.xy + 0.5 + g.screen_uv.zw;
    // The video has no mipmaps, so when the screen is drawn smaller than the video (most
    // exports) plain bilinear sampling skips texels and fine text shimmers. Average a 3x3 grid
    // across this pixel's footprint instead (a box filter); when magnified the taps collapse
    // onto one bilinear sample.
    let dx = dpdx(d);
    let dy = dpdy(d);
    var c = vec3<f32>(0.0);
    for (var j = 0; j < 3; j++) {
        for (var i = 0; i < 3; i++) {
            let o = vec2<f32>(f32(i), f32(j)) / 3.0 - 1.0 / 3.0;
            c += textureSampleLevel(video_tex, video_samp, video_uv(d + dx * o.x + dy * o.y), 0.0).rgb;
        }
    }
    c /= 9.0;
    // How far asleep the screen is here. The iPhone Duo's inner display goes a half at a time:
    // the second half is `bg_params.w` further asleep than the first (4 more than that when
    // the hinge lies across the picture).
    let across = g.bg_params.w > 2.0;
    let second = smoothstep(-0.02, 0.02, select(in.uv.x - 0.5, 0.5 - in.uv.y, across));
    let sleep = clamp(g.style.y + (g.bg_params.w - select(0.0, 4.0, across)) * second, 0.0, 1.0);
    // Going to sleep, and waking, the picture goes soft before it goes dark: a disc of samples,
    // most of the weight at its middle. Spread wide, samples of the picture itself show as so
    // many faint copies of it (a weave, over a grid of small things), so as the disc widens
    // they're taken from the picture averaged small instead (`small_tex`, for these screens),
    // where each is already an area of it.
    if (sleep > 0.004 && sleep < 0.996) {
        let reach = 0.042 * smoothstep(0.0, 0.55, sleep);
        let small = smoothstep(0.006, 0.016, reach);
        let wide = vec2<f32>(1.0 / max(g.bg_params.z, 1e-3), 1.0);
        var soft = vec3<f32>(0.0);
        var total = 0.0;
        for (var i = 0; i < 16; i++) {
            let at = sqrt((f32(i) + 0.5) / 16.0);
            let a = f32(i) * 2.3999632;
            let w = exp(-2.0 * at * at);
            let centre = vec2<f32>(cos(a), sin(a)) * at * reach;
            for (var j = 0; j < 8; j++) {
                let b = f32(j) * 0.7853982 + a * 1.7;
                let p = d + (centre + vec2<f32>(cos(b), sin(b)) * reach * select(0.27, 0.14, (j & 1) == 1)) * wide;
                var s = vec3<f32>(0.0);
                if (small < 1.0) { s = textureSampleLevel(video_tex, video_samp, video_uv(p), 0.0).rgb; }
                if (small > 0.0) { s = mix(s, textureSampleLevel(small_tex, video_samp, clamp(p, vec2<f32>(0.0), vec2<f32>(1.0)), 0.0).rgb, small); }
                soft += s * w;
            }
            total += 8.0 * w;
        }
        c = soft / total;
    }
    c = censor_layer(d, c);
    c = touch_layer(d, c, length(fwidth(d * vec2<f32>(g.bg_params.z, 1.0))));
    c = pointer_layer(d, c, length(fwidth(d * vec2<f32>(g.bg_params.z, 1.0))));
    c = highlight_layer(d, c, length(fwidth(d * vec2<f32>(g.bg_params.z, 1.0))));
    if (g.refl.z > 0.5) { return mix(c, vec3<f32>(0.004, 0.0045, 0.0055), sleep); }
    let n = normalize(in.normal);
    let v = normalize(g.cam_pos.xyz - in.world);
    let r = reflect(-v, n);
    // Ceramic Shield 2 cover glass: continuous near-room studio reflection matching the bezel
    // (kept subtle via AR-coated f0 so app colours stay punchy) plus a faint diagonal glass sweep.
    let size = max(length(g.model[1].xyz) * max(g.phone.x, g.phone.y), 1e-4);
    let at = (in.world - g.model[3].xyz) / size;
    let room = 2.0;
    let b = dot(at, r);
    let near = normalize(at + r * (sqrt(max(b * b - dot(at, at) + room * room, 0.0)) - b));
    let nano = clamp(g.style.z, 0.0, 1.0);
    let crease = abs(g.style.w);
    let crease_horiz = g.style.w < 0.0;
    // How much of the glass's reflection shows over the picture: a lit screen outshines the room
    // in its glass, and over a dark app what's left reads as a grey haze (round the Dynamic
    // Island, where the studio's light lands), so it's faint there and fainter over black. Asleep,
    // the glass is a dark mirror: a little more of the room than over a black picture, but
    // black glass with a soft light in it, not grey.
    let lit = dot(c, vec3<f32>(0.2126, 0.7152, 0.0722));
    // (Lit, it shows a tenth of what it did: a dark app under a softbox went grey from corner to
    // corner, where a screen that's on shows its picture and the faintest of the room.)
    let glass = mix(mix(0.07, 0.3, smoothstep(0.02, 0.35, lit)), 0.6, sleep);
    let glass_most = mix(0.08, 0.12, sleep);
    // Sleep: powered-off OLED drops to deep obsidian black while preserving cover-glass reflections.
    c = mix(c, vec3<f32>(0.004, 0.0045, 0.0055), sleep);
    // Subtle physical fold-valley ambient occlusion along the hinge crease when bent in Book/Tabletop.
    if (crease > 0.001) {
        let fold_axis = select(in.uv.x - 0.5, in.uv.y - 0.5, crease_horiz);
        let valley = exp(-fold_axis * fold_axis / 0.0022);
        c *= 1.0 - valley * crease * 0.11;
    }
    // Ceramic Shield 2 glossy outer glass vs. Apple Nano-Texture matte inner folding OLED:
    // nano-texture scatters studio highlights into a wider, softer satin sheen with lower glare.
    // Across the bend the glass turns through the whole fold angle in a few millimetres: a sharp
    // reflection there squeezes the studio's lights into a bright line down the hinge. The bend
    // scatters instead, so one half's reflection runs softly into the other's.
    var bend = 0.0;
    if (crease > 0.001) {
        bend = smoothstep(0.045, 0.02, abs(select(in.uv.x - 0.5, in.uv.y - 0.5, crease_horiz))) * min(crease * 5.0, 1.0);
    }
    let rough = mix(mix(0.035, 0.24, nano), 0.8, bend);
    let f0 = mix(0.018, 0.013, nano);
    let refl_gain = mix(0.42, 0.30, nano);
    var spec_env = min(env_lod_at(near, env_lod(rough)) * fresnel(max(dot(n, v), 0.0), f0) * refl_gain, vec3<f32>(glass_most)) * glass;
    if (g.limb_n.x > 0.5) {
        let p_own = (g.inv_model * vec4<f32>(in.world, 1.0)).xyz;
        // A fingertip close to the glass shades it: tight and dark where it touches.
        let close = limb_near(p_own, 0.11);
        c *= 1.0 - 0.30 * close * close;
        // And the glass mirrors the finger in place of the room behind it.
        var seen = 0.0;
        let r_own = normalize((g.inv_model * vec4<f32>(r, 0.0)).xyz);
        let count = i32(g.limb_n.x + 0.5);
        for (var i = 0; i < 24; i++) {
            if (i >= count) { break; }
            let h = limb_ray(p_own, r_own, i);
            seen = max(seen, 1.0 - smoothstep(-0.006, 0.006 + 0.08 * h.y + 0.1 * nano, h.x));
        }
        spec_env = mix(spec_env, irradiance(-n) * vec3<f32>(0.62, 0.42, 0.34) * fresnel(max(dot(n, v), 0.0), f0) * refl_gain * glass, seen);
    }
    c += spec_env;
    let sheen = smoothstep(0.32, 0.0, abs(in.uv.x * 0.62 - in.uv.y + 0.24)) * mix(0.018, 0.009, nano);
    c += vec3<f32>(sheen * glass);
    return c;
}

// ---------- overlay layers (titles, cards) ----------

struct OverlayParams {
    center: vec4<f32>, // flat: NDC centre; scene: world centre; w = 1 for scene layers
    half: vec4<f32>,   // half size: world (scene), or frame heights x2 (flat)
    fx: vec4<f32>,     // opacity, blur (texels), reveal (visible share of the picture's width), unused
    texel: vec4<f32>,  // 1/width, 1/height, cos and sin of the clockwise turn
    uv: vec4<f32>,     // the piece's part of the picture: x, y, width, height
};
@group(1) @binding(0) var ov_tex: texture_2d<f32>;
@group(1) @binding(1) var ov_samp: sampler;
@group(1) @binding(2) var<uniform> ov: OverlayParams;

struct OvOut {
    @builtin(position) pos: vec4<f32>,
    @location(0) uv: vec2<f32>,
};

@vertex
fn vs_overlay(@builtin(vertex_index) i: u32) -> OvOut {
    var corners = array<vec2<f32>, 6>(
        vec2<f32>(-1.0, -1.0), vec2<f32>(1.0, -1.0), vec2<f32>(1.0, 1.0),
        vec2<f32>(-1.0, -1.0), vec2<f32>(1.0, 1.0), vec2<f32>(-1.0, 1.0));
    let c = corners[i];
    // Turn clockwise on screen (y up here, so negate the angle's sine).
    let local = c * ov.half.xy;
    let turned = vec2<f32>(local.x * ov.texel.z + local.y * ov.texel.w, -local.x * ov.texel.w + local.y * ov.texel.z);
    var o: OvOut;
    if (ov.center.w > 0.5) {
        let wp = ov.center.xyz + vec3<f32>(turned, 0.0);
        o.pos = g.view_proj * vec4<f32>(wp, 1.0);
    } else {
        // Frame heights to NDC: x shrinks by the frame's aspect.
        o.pos = vec4<f32>(ov.center.xy + vec2<f32>(turned.x / g.shadow.w, turned.y), 0.0, 1.0);
    }
    o.uv = ov.uv.xy + vec2<f32>(c.x * 0.5 + 0.5, 0.5 - c.y * 0.5) * ov.uv.zw;
    return o;
}

@fragment
fn fs_overlay(in: OvOut) -> @location(0) vec4<f32> {
    // Pictures are premultiplied; blur is a 13-tap disc around the pixel, kept inside the piece
    // so neighbouring letters don't bleed in.
    let lo = ov.uv.xy;
    let hi = ov.uv.xy + ov.uv.zw;
    let b = ov.fx.y;
    var c = textureSampleLevel(ov_tex, ov_samp, in.uv, 0.0);
    if (b > 0.5) {
        var acc = c;
        for (var k = 0; k < 12; k++) {
            let a = f32(k) * 0.5235988;
            let r = select(0.5, 1.0, k % 2 == 0) * b;
            acc += textureSampleLevel(ov_tex, ov_samp, clamp(in.uv + vec2<f32>(cos(a), sin(a)) * r * ov.texel.xy, lo, hi), 0.0);
        }
        c = acc / 13.0;
    }
    let reveal = 1.0 - smoothstep(ov.fx.z - 0.06, ov.fx.z, in.uv.x);
    return c * (ov.fx.x * reveal);
}

// A device picture's shadow on the wall: of its outline, whose distances are `ov_tex` over the
// rectangle `ov.center` (left, bottom, right, top). On the floor it's a footprint of its box.
@fragment
fn fs_shadow_outline(in: ShOut) -> @location(0) vec4<f32> {
    let uv = (in.local - ov.center.xy) / (ov.center.zw - ov.center.xy);
    let outline = textureSampleLevel(ov_tex, ov_samp, vec2<f32>(uv.x, 1.0 - uv.y), 0.0).r;
    if (floor_light()) { return light_pool(in.local); }
    let box = sd_round_rect(in.local - vec2<f32>(0.0, g.refl.w), g.phone.xy, g.phone.z);
    return shadow_at(select(outline, box, g.shadow_geo.x > 0.5));
}

// ---------- device picture ----------
// A picture of the device (a product bezel) over its card, in the device's own space: `ov.center`
// is its rectangle (left, bottom, right, top), `ov.half.x` its depth, `ov.half.y` 1 when drawn as
// the floor reflection.

struct PicOut {
    @builtin(position) pos: vec4<f32>,
    @location(0) uv: vec2<f32>,
    @location(1) world: vec3<f32>,
};

@vertex
fn vs_picture(@builtin(vertex_index) i: u32) -> PicOut {
    var corners = array<vec2<f32>, 6>(
        vec2<f32>(0.0, 0.0), vec2<f32>(1.0, 0.0), vec2<f32>(1.0, 1.0),
        vec2<f32>(0.0, 0.0), vec2<f32>(1.0, 1.0), vec2<f32>(0.0, 1.0));
    let c = corners[i];
    let local = vec4<f32>(mix(ov.center.x, ov.center.z, c.x), mix(ov.center.y, ov.center.w, c.y), ov.half.x, 1.0);
    var world = g.model * local;
    if (ov.half.y > 0.5) {
        world = g.mirror * local;
    }
    var o: PicOut;
    o.pos = g.view_proj * world;
    o.uv = vec2<f32>(c.x, 1.0 - c.y);
    o.world = world.xyz;
    return o;
}

@fragment
fn fs_picture(in: PicOut) -> @location(0) vec4<f32> {
    // Premultiplied. The clear hole is discarded so it writes no depth over the screen.
    let c = textureSample(ov_tex, ov_samp, in.uv);
    if (c.a < 0.004) { discard; }
    if (ov.half.y > 0.5) {
        let a = reflection_alpha(in.world.y);
        if (a <= 0.0) { discard; }
        return c * a;
    }
    return c;
}

// ---------- face cam ----------

struct FaceOut {
    @builtin(position) pos: vec4<f32>,
    @location(0) p: vec2<f32>, // -1..1 across the bubble (a little more, for its shadow), y up
};

@vertex
fn vs_face(@builtin(vertex_index) i: u32) -> FaceOut {
    var corners = array<vec2<f32>, 6>(vec2<f32>(-1.0, -1.0), vec2<f32>(1.0, -1.0), vec2<f32>(1.0, 1.0),
                                      vec2<f32>(-1.0, -1.0), vec2<f32>(1.0, 1.0), vec2<f32>(-1.0, 1.0));
    let c = corners[i] * 1.3;
    let r = g.face.z; // radius in NDC heights (the diameter in frame heights, halved, doubled)
    let centre = vec2<f32>(g.face.x * 2.0 - 1.0, 1.0 - g.face.y * 2.0);
    var o: FaceOut;
    o.pos = vec4<f32>(centre + vec2<f32>(c.x * r / g.shadow.w, c.y * r), 0.0, 1.0);
    o.p = c;
    return o;
}

// The track's video, its middle square, in a circle (or a rounded square) with a ring and a soft
// shadow under it; premultiplied.
@fragment
fn fs_face(in: FaceOut) -> @location(0) vec4<f32> {
    let p = in.p;
    let rounded = g.face_style.x > 0.5;
    let dist = select(length(p) - 1.0, sd_round_rect(p, vec2<f32>(1.0), 0.32), rounded);
    let aa = max(fwidth(dist), 1e-4);
    let va = max(g.bg_params.z, 1e-3);
    // The middle square of the picture (displayed coordinates, y down).
    let half = select(vec2<f32>(0.5 / va, 0.5), vec2<f32>(0.5, 0.5 * va), va < 1.0);
    let d = vec2<f32>(0.5 + p.x * half.x, 0.5 - p.y * half.y);
    let video = textureSampleLevel(video_tex, video_samp, video_uv(clamp(d, vec2<f32>(0.0), vec2<f32>(1.0))), 0.0).rgb;
    let inside = 1.0 - smoothstep(-aa, aa, dist);
    let w = g.face_style.y * 2.0;
    // The ring: the last `w` inside the edge (dist runs from -1 at the middle to 0 at the edge).
    let ring = select(0.0, smoothstep(-w - aa, -w + aa, dist), w > 0.0);
    let col = mix(video, g.face_ring.rgb, ring);
    // Its shadow: soft, a little below.
    let sd = select(length(p - vec2<f32>(0.0, -0.06)) - 1.0, sd_round_rect(p - vec2<f32>(0.0, -0.06), vec2<f32>(1.0), 0.32), rounded);
    let shadow = (1.0 - smoothstep(-0.05, 0.25, sd)) * 0.35;
    let a = (inside + shadow * (1.0 - inside)) * g.face.w;
    return vec4<f32>(col * inside * g.face.w, a);
}
