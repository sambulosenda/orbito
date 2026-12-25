// All lighting is done in linear space. Render targets are *_srgb, so the hardware encodes.

struct DeskContact {
    bounds: vec4<f32>,
    shape: vec4<f32>,
};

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
    bg_params: vec4<f32>,   // mode (0 solid, 1 gradient, 2 image, 3 blurred video, 4 transparent, 5 video), image aspect, video display aspect, Duo state
    style: vec4<f32>,       // shadow blur scale, screen sleep (0 awake..1 off), Duo pane (+1 inner, -1 cover), sin(half bend)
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
    bloom: vec4<f32>,        // amount, threshold, 1 for a background as bright at its edges, screen light
    post: vec4<f32>,         // vignette amount, its softness, whole-frame grain, 1 = output takes sRGB-encoded floats
    pattern: vec4<f32>,      // kind (0 none, 1 dots, 2 grid, 3 lines, 4 checks, 5 diagonal, 6 waves), spacing, weight, rotation
    pattern_color: vec4<f32>, // linear colour, opacity
    bg_video: vec4<f32>,     // video blur, video dim, image blur, image dim
    clay: vec4<f32>,         // linear colour, 1 = clay mode
    shadow_tint: vec4<f32>,  // linear colour, 1 = tinted
    device_glow: vec4<f32>,  // the glow round the device: linear colour, strength
    shadow_geo: vec4<f32>,   // 1 = on the floor (else a wall), floor y, footprint depth, 1 = device on its side
    pointer: vec4<f32>,      // the drawn pointer: tip x, y (display coordinates), height (screen heights), alpha
    laptop: vec4<f32>,       // a laptop's base: sin and cos of the lid's lean, depth, thickness
    laptop_hinge: vec4<f32>, // its hinge y, z (the lid's space); 1 for a laptop or negative loop centre z for a watch; 1 for a desktop display, -1 for a phone from Apple's model
    highlight: array<vec4<f32>, 2>,       // controls picked out: x, y, w, h (displayed video; MAX_HIGHLIGHTS)
    highlight_fx: array<vec4<f32>, 2>,    // opacity, dim of the rest, room round it, corner radius (screen heights)
    highlight_color: array<vec4<f32>, 2>, // the outline's linear colour, width (screen heights)
    bg_motion: vec4<f32>,   // kind (0 none, 1 aurora, 2 sweep, 3 orbs, 4 silk, 5 flow, 6 rays, 7 horizon), place in loop 0..1, cycles in it, grain
    bg_view: vec4<f32>,     // shift across, down (frame widths, heights), magnification, parallax
    face: vec4<f32>,        // a face cam: centre x, y (frame), diameter (frame heights), opacity
    face_style: vec4<f32>,  // 1 rounded square, ring width (share of diameter)
    face_ring: vec4<f32>,   // the ring's linear colour
    bg_grad: vec4<f32>,     // gradient kind (0 linear, 1 radial, 2 mesh), angle (rad), blend kind (0..5), motion amount (0..2)
    bg_blend_color: vec4<f32>, // media blend tint (sRGB), strength (0..1)
    lid: vec4<f32>,         // a laptop's lid turning shut: cos, sin of the turn, pivot y, z (`LaptopBase::lid_uniform`)
    lid_slide: vec4<f32>,   // and how far it slides back as it does: y, z, how open it is, how brightly the keys are lit
    env_bg: vec4<f32>,      // the studio as the background (1 = on), its tilt (rad), its contrast, the studio's light left on (`laptop::room_light`)
    stage_model: mat4x4<f32>, // 3D desk stage world transform (stage-local y = 0 is the resting surface)
    stage: vec4<f32>,         // kind, wall_z, mood, unused
    desk_lamp: vec4<f32>,     // local diffuser position and lamp scale (0 when hidden)
    lamp_direction: vec4<f32>,
    contacts: array<DeskContact, 8>,
    light_vp: mat4x4<f32>,    // orthographic light-space view-projection for the 2048x2048 3D shadow map
    grade: vec4<f32>,         // exposure (EV), contrast (1 neutral), saturation (1 neutral), dip-to-black (0..1)
    chrome_rect: vec4<f32>,   // x, y, w, h in 0..1 screen space occupied by the recording (default 0,0,1,1)
    screen_fx: vec4<f32>,     // close-up sharpen (0..1), chrome active (0/1), fade composite opacity (0..1), unused
    hand_limbs: array<vec4<f32>, 8>, // the shadows of the hands that hold it: forearm, palm, fingers, thumb, each a line x, y to x, y in the device's plane
    hand_widths: array<vec4<f32>, 2>, // and each one's half width (0: none)
    limb_a: array<vec4<f32>, 48>, // the hands' bones in the device's space: from xyz, w thick
    limb_b: array<vec4<f32>, 48>, // to xyz; w which limb they are part of (a finger's bones share it; 100 and up the palm)
    limb_n: vec4<f32>,       // how many (x)
    hand_units: vec4<f32>,   // a hand: device units to a metre, metres to a unit of its UVs, the holding hand's reach past the device, unused
    half_a: mat4x4<f32>,     // a Duo in a hand: the device's space to the right half's own (its middle, x from the hinge, z out of the inner screen)
    half_b: mat4x4<f32>,     // and to the left half's
    half_box: vec4<f32>,     // half a half's width, height and depth; 1 = a Duo (0: the device is one box)
    keys: array<vec4<f32>, 4>, // a laptop's keys that are down: across, along from the deck's back edge, half as wide, how far down
    keys_deep: vec4<f32>,    // and half of each from back to front
};

@group(0) @binding(0) var<uniform> g: Globals;
@group(0) @binding(1) var env_tex: texture_2d<f32>;
@group(0) @binding(2) var env_samp: sampler;
// How much light reaches each pixel of a device (see "occlusion" below): 1 where nothing is in its way.
@group(0) @binding(3) var occl_tex: texture_2d<f32>;
// Optional screen-space UI chrome (iOS status bar, macOS menu bar / dock / browser window), premultiplied sRGB RGBA8.
@group(0) @binding(4) var chrome_tex: texture_2d<f32>;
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
// The key light's level the iPhone Pro's fitted finishes were measured under.
const PRO_KEY: f32 = 0.787;
const PRO_LENS_BLUR: f32 = 0.15;
const PRO_LENS_GLOW: f32 = 0.0;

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
// PRO-STUDIO-BEGIN (generated: iPhone Pro finishes fitted to Apple's model under a studio set)
// blend 0.35
fn pro_metal_light(q: vec3<f32>, r: vec3<f32>) -> f32 {
    let x = q.x; let y = q.y; let x2 = x*x; let y2 = y*y; let x3 = x2*x; let y3 = y2*y; let x4 = x3*x; let y4 = y3*y; let x5 = x4*x; let y5 = y4*y; let x6 = x5*x; let y6 = y5*y;
    let soft = 0.14799 * exp(30.0 * (dot(r, vec3<f32>(-0.7707, 0.4815, 0.4173)) - 1.0));
    return max(soft + 0.500463 + 0.483156*y - 0.489829*y2 - 0.495963*y3 + 0.21577*y4 + 0.299483*y5 + 0.0897535*y6 - 0.239859*x - 0.0435972*x*y + 0.33868*x*y2 + 0.139398*x*y3 + 0.0658494*x*y4 + 0.209968*x*y5 - 0.350398*x2 - 0.0852586*x2*y + 0.494372*x2*y2 + 0.403856*x2*y3 + 0.314277*x2*y4 + 0.0625146*x3 + 0.146386*x3*y + 0.0273998*x3*y2 - 0.0916005*x3*y3 + 0.658428*x4 + 0.438504*x4*y + 0.104876*x4*y2 + 0.0306794*x5 + 0.0752703*x5*y - 0.229411*x6
        + q.z * (0.132639 + 0.368202*y - 0.266848*y2 - 1.03796*y3 + 0.0581263*y4 + 0.529863*y5 - 0.379844*x - 0.660139*x*y + 0.0934947*x*y2 + 0.642197*x*y3 + 0.12928*x*y4 - 0.464012*x2 - 1.40565*x2*y + 0.563982*x2*y2 + 1.69774*x2*y3 + 0.488724*x3 + 0.574014*x3*y + 0.228746*x3*y2 + 0.2579*x4 + 1.00491*x4*y - 0.161263*x5), 0.0);
}
// blend 0.2
fn pro_metal_dark(q: vec3<f32>, r: vec3<f32>) -> f32 {
    let x = q.x; let y = q.y; let x2 = x*x; let y2 = y*y; let x3 = x2*x; let y3 = y2*y; let x4 = x3*x; let y4 = y3*y; let x5 = x4*x; let y5 = y4*y; let x6 = x5*x; let y6 = y5*y;
    let soft = 0.13604 * exp(100.0 * (dot(r, vec3<f32>(-0.7863, 0.4477, 0.4258)) - 1.0));
    return max(soft + 0.0297015 + 0.0781347*y + 0.0218509*y2 - 0.137003*y3 - 0.127561*y4 + 0.0621629*y5 + 0.0801669*y6 - 0.0150721*x + 0.0228337*x*y + 0.158568*x*y2 + 0.128196*x*y3 - 0.0975934*x*y4 - 0.10201*x*y5 + 0.0538168*x2 + 0.0934354*x2*y + 0.0455084*x2*y2 - 0.0819825*x2*y3 - 0.110145*x2*y4 - 0.0678809*x3 + 0.0210581*x3*y - 0.0476787*x3*y2 - 0.176141*x3*y3 - 0.0466321*x4 - 0.0915474*x4*y - 0.0889838*x4*y2 + 0.0702654*x5 - 0.0772605*x5*y - 0.0242104*x6
        + q.z * (-0.0189368 - 0.0334633*y - 0.0173904*y2 - 0.0169499*y3 + 0.0282254*y4 + 0.0546737*y5 - 0.016258*x - 0.146118*x*y - 0.178129*x*y2 + 0.0403191*x*y3 + 0.109291*x*y4 - 0.0695261*x2 - 0.104436*x2*y - 0.0500341*x2*y2 + 0.0344412*x2*y3 + 0.124055*x3 + 0.12269*x3*y - 0.0485062*x3*y2 + 0.0215073*x4 - 0.027691*x4*y - 0.060939*x5), 0.0);
}
// blend 0.35, gradient 0.14
fn pro_glass_light(q: vec3<f32>, r: vec3<f32>) -> f32 {
    let x = q.x; let y = q.y; let x2 = x*x; let y2 = y*y; let x3 = x2*x; let y3 = y2*y; let x4 = x3*x; let y4 = y3*y; let x5 = x4*x; let y5 = y4*y;
    let soft = 0.06268 * exp(12.0 * (dot(r, vec3<f32>(-0.7707, 0.4815, 0.4173)) - 1.0));
    return max(soft + 0.435871 + 0.686205*y - 0.353705*y2 - 0.879024*y3 + 0.233416*y4 + 0.485379*y5 - 0.324335*x - 0.270516*x*y + 0.330042*x*y2 + 0.522277*x*y3 + 0.171313*x*y4 - 0.0212764*x2 - 0.227491*x2*y + 0.521479*x2*y2 + 0.704531*x2*y3 + 0.200836*x3 + 0.325626*x3*y + 0.139*x3*y2 + 0.165366*x4 + 0.356167*x4*y - 0.078486*x5
        + q.z * (0.145569 + 0.0559826*y - 0.191946*y2 - 0.251086*y3 - 0.0936215*y4 - 0.319102*x - 0.549765*x*y + 0.0632926*x*y2 + 0.379062*x*y3 - 0.295722*x2 - 0.279807*x2*y + 0.0172677*x2*y2 + 0.260514*x3 + 0.319273*x3*y + 0.024242*x4), 0.0);
}
// blend 0.2, gradient 0.1
fn pro_glass_dark(q: vec3<f32>, r: vec3<f32>) -> f32 {
    let x = q.x; let y = q.y; let x2 = x*x; let y2 = y*y; let x3 = x2*x; let y3 = y2*y; let x4 = x3*x; let y4 = y3*y; let x5 = x4*x; let y5 = y4*y;
    let soft = 0.02164 * exp(25.0 * (dot(r, vec3<f32>(-0.7863, 0.4477, 0.4258)) - 1.0));
    return max(soft + 0.0288003 + 0.0625277*y - 0.0214396*y2 - 0.0955712*y3 - 0.00473583*y4 + 0.0361222*y5 - 0.0203933*x + 0.0228993*x*y + 0.0804944*x*y2 + 0.00360615*x*y3 - 0.0339072*x*y4 + 0.0140991*x2 + 0.0179553*x2*y - 0.0150101*x2*y2 - 0.0207109*x2*y3 + 0.0143637*x3 - 0.034065*x3*y - 0.0462381*x3*y2 - 0.031693*x4 - 0.0432834*x4*y - 0.00101287*x5
        + q.z * (-0.0223312 - 0.0432798*y + 0.00796244*y2 + 0.0299863*y3 - 0.00525588*y4 + 0.00373487*x - 0.0627519*x*y - 0.0586831*x*y2 + 0.0210552*x*y3 - 0.0246345*x2 - 0.0407073*x2*y - 0.0204245*x2*y2 + 0.00893476*x3 + 0.0538512*x3*y + 0.0130766*x4), 0.0);
}
fn pro_tone(y: vec3<f32>) -> vec3<f32> {
    let u = pow(max(y, vec3<f32>(0.0)), vec3<f32>(0.5721));
    return u * (0.94 * u + 0.0059) / (u * u + 0.281 * u + 0.0576);
}
fn pro_untone(l: f32) -> f32 {
    let c = clamp(l, 0.0, 0.925);
    let a = 0.94 - c; let b = 0.0059 - 0.281 * c;
    return pow((-b + sqrt(b * b + 4.0 * a * 0.0576 * c)) / (2.0 * a), 1.74795);
}
// PRO-STUDIO-END
// The studio Apple's model was measured in, as a mirror sees it: a softbox in front and up-left
// of the camera, a strip light down the left, another behind on the right, the key between the
// first two, and a dim room that goes black toward the floor. (Read off the LiDAR window.)
fn pro_band(v: f32, lo: f32, hi: f32, e: f32) -> f32 {
    return smoothstep(lo - e, lo + e, v) * (1.0 - smoothstep(hi - e, hi + e, v));
}
fn pro_studio(r: vec3<f32>) -> f32 {
    return pro_studio_blur(r, 0.0);
}
// The studio seen in a slightly rough mirror: `blur` widens every light's edge (in r units).
fn pro_studio_blur(r: vec3<f32>, blur: f32) -> f32 {
    let turn = atan2(r.x, r.z) * 57.29578;
    let front = pro_band(r.x, -0.78, 0.10, 0.07 + blur) * pro_band(r.y, -0.04, 0.66, 0.08) * smoothstep(0.3, 0.5, r.z)
        * (0.47 - 0.26 * r.x);
    let left = pro_band(turn, -150.0, -74.0, 5.0 + 57.0 * blur) * pro_band(r.y, 0.0, 0.68, 0.07 + blur)
        * mix(0.55, 1.1, clamp((-78.0 - turn) / 60.0, 0.0, 1.0));
    let behind = pro_band(turn, 88.0, 166.0, 6.0 + 57.0 * blur) * pro_band(r.y, 0.2, 0.92, 0.07 + blur)
        * mix(0.6, 1.25, clamp((turn - 100.0) / 40.0, 0.0, 1.0));
    // (Blurred, the key is lost in the softbox round it.)
    let key = select(35.0, 0.0, blur > 0.0) * exp(1700.0 * (dot(r, vec3<f32>(-0.7962, 0.4379, 0.4180)) - 1.0));
    return front + left + behind + key;
}
// The LiDAR window's own dark grey under that studio, on top of what it mirrors.
// What `shoulder` turns into `c`: a display value the output's shoulder gives back unchanged.
fn pro_unshoulder(c: vec3<f32>) -> vec3<f32> {
    let k = 0.75;
    let over = -(1.0 - k) * log(max(vec3<f32>(1.0) - (min(c, vec3<f32>(0.995)) - vec3<f32>(k)) / (1.0 - k), vec3<f32>(1e-4)));
    return select(c, vec3<f32>(k) + over, c > vec3<f32>(k));
}
fn pro_room(r: vec3<f32>) -> f32 {
    return 0.004 + 0.036 * smoothstep(-1.0, 0.3, r.y) * (0.3 + 0.7 * smoothstep(-0.8, 0.6, r.z));
}

// A phone drawn from Apple's own model: how much of the backdrop's wash it takes, and how
// strongly its back's frosted coat mirrors the studio (both measured against Matte's render).
const PHONE_WASH: f32 = 0.06;
const PHONE_COAT: f32 = 0.16;

fn env_lod_tinted(dir: vec3<f32>, lod: f32, k: f32) -> vec3<f32> {
    let light = env_sample(dir, lod) * g.env.x;
    // A solid backdrop is one colour all round. Its `bg_bottom` is a darkened copy kept for the
    // shadow, and lit from that the underside of a device on white went grey.
    let below = select(g.bg_bottom.rgb, g.bg_top.rgb, g.bg_params.x < 0.5);
    let tint = mix(below, g.bg_top.rgb, clamp(dir.y * 0.5 + 0.5, 0.0, 1.0)) * 0.35 * g.env.w * k;
    return light + tint;
}

// The studio map from world direction `dir`, blurred to `lod`, with its contrast: turned with
// the light angle (around the view axis), its own yaw and its tilt.
fn env_sample(dir: vec3<f32>, lod: f32) -> vec3<f32> {
    let cr = cos(g.env.z);
    let sr = sin(g.env.z);
    var d = vec3<f32>(dir.x * cr - dir.y * sr, dir.x * sr + dir.y * cr, dir.z);
    let cy = cos(g.env.y);
    let sy = sin(g.env.y);
    d = vec3<f32>(d.x * cy - d.z * sy, d.y, d.x * sy + d.z * cy);
    let cp = cos(g.env_bg.y);
    let sp = sin(g.env_bg.y);
    d = vec3<f32>(d.x, d.y * cp - d.z * sp, d.y * sp + d.z * cp);
    let u = atan2(d.x, d.z) / 6.2831853 + 0.5;
    let v = acos(clamp(d.y, -1.0, 1.0)) / 3.1415927;
    let c = textureSampleLevel(env_tex, env_samp, vec2<f32>(u, v), lod).rgb;
    // Contrast about a mid grey, on brightness so colours keep their hue.
    let k = g.env_bg.z;
    if (abs(k - 1.0) < 1e-3) { return c; }
    let lum = max(dot(c, vec3<f32>(0.2126, 0.7152, 0.0722)), 1e-4);
    return c * pow(lum / 0.18, k - 1.0);
}

// The studio itself as the camera sees it past the device (no background tint), softened so
// its lights read as glowing panels rather than the map's pixels, and rolled off rather than
// clipped where they're brighter than white.
fn env_backdrop(dir: vec3<f32>) -> vec3<f32> {
    return shoulder(env_sample(dir, 1.2) * g.env.x);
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
    var local_mid = vec3<f32>(0.0, 0.0, 0.0);
    if (g.laptop_hinge.z > 0.5) {
        // As a laptop lid shuts, shift the backdrop glow down from the upright lid to the closed base.
        let open = clamp(g.lid_slide.z, 0.0, 1.0);
        let base_mid = vec3<f32>(0.0, g.laptop_hinge.x - g.laptop.x * g.laptop.z * 0.5, g.laptop_hinge.y + g.laptop.y * g.laptop.z * 0.5);
        local_mid = mix(base_mid, vec3<f32>(0.0), open);
    }
    let c = g.view_proj * g.model * vec4<f32>(local_mid, 1.0);
    let t = g.view_proj * g.model * vec4<f32>(local_mid + vec3<f32>(0.0, g.phone.y, 0.0), 1.0);
    if (c.w <= 1e-4 || t.w <= 1e-4) { return vec3<f32>(0.5, 0.42, 1.0); }
    let cu = vec2<f32>(c.x / c.w * 0.5 + 0.5, 0.5 - c.y / c.w * 0.5);
    let tu = vec2<f32>(t.x / t.w * 0.5 + 0.5, 0.5 - t.y / t.w * 0.5);
    let half_h = length((tu - cu) * vec2<f32>(g.shadow.w, 1.0));
    let lift = select(0.16, 0.16 * clamp(g.lid_slide.z, 0.0, 1.0), g.laptop_hinge.z > 0.5);
    return vec3<f32>(cu - vec2<f32>(0.0, lift * half_h), clamp(half_h / 0.5, 0.6, 1.8));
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

// Silk: the cloth's height at `p` (frame heights from the middle) when the loop is at angle `w`:
// long folds running diagonally, bent by slower ones. Whole-number rates, so it loops.
fn silk_height(p: vec2<f32>, w: f32) -> f32 {
    let along = dot(p, vec2<f32>(0.80, 0.60));
    let across = dot(p, vec2<f32>(-0.60, 0.80));
    let bend = sin(along * 2.3 + w) * 0.6 + sin(along * 1.1 - 2.0 * w + 1.3) * 0.4;
    return sin(across * 6.5 + bend * 3.0 + w) * 0.55
        + sin(across * 10.5 - bend * 2.0 - 2.0 * w + 0.7) * 0.2
        + sin(along * 3.1 + across * 2.3 + 3.0 * w) * 0.12;
}

// Silk: soft folds of satin in the background's colours, lit from above, a sheen on the crests.
fn bg_silk(uv: vec2<f32>) -> vec3<f32> {
    let w = 6.2831853 * bg_phase();
    let p = (uv - 0.5) * vec2<f32>(g.shadow.w, 1.0);
    let e = 0.004;
    let h = silk_height(p, w);
    let hx = silk_height(p + vec2<f32>(e, 0.0), w);
    let hy = silk_height(p + vec2<f32>(0.0, e), w);
    // The surface's normal (y runs down the frame), and a light above and a little left.
    let n = normalize(vec3<f32>((h - hx) / e, (h - hy) / e, 2.6));
    let l = normalize(vec3<f32>(-0.35, -0.75, 0.55));
    let diffuse = clamp(dot(n, l), 0.0, 1.0);
    let sheen = pow(clamp(dot(n, normalize(l + vec3<f32>(0.0, 0.0, 1.0))), 0.0, 1.0), 24.0);
    let top = g.bg_top.rgb;
    let bottom = g.bg_bottom.rgb;
    let tone = mix(bottom, top, clamp(0.55 + 0.3 * h - 0.4 * (uv.y - 0.5), 0.0, 1.0));
    return tone * (0.3 + 0.9 * diffuse) + mix(top, vec3<f32>(1.0), 0.45) * sheen * 0.45;
}

// Flow: liquid marbling, noise folded into itself twice. Its sources travel round circles at
// whole-number rates, so the loop's end meets its start.
fn bg_flow(uv: vec2<f32>) -> vec3<f32> {
    let w = 6.2831853 * bg_phase();
    let p = (uv - 0.5) * vec2<f32>(g.shadow.w, 1.0) * 1.1;
    let o1 = vec2<f32>(cos(w), sin(w)) * 0.5;
    let o2 = vec2<f32>(cos(2.0 * w + 1.7), sin(2.0 * w + 1.7)) * 0.3;
    let q = vec2<f32>(fbm2(p + o1), fbm2(p + vec2<f32>(5.2, 1.3) - o1));
    let r = vec2<f32>(fbm2(p + 1.8 * q + vec2<f32>(1.7, 9.2) + o2), fbm2(p + 1.8 * q + vec2<f32>(8.3, 2.8) - o2));
    let v = fbm2(p + 1.8 * r);
    let top = g.bg_top.rgb;
    var c = mix(g.bg_bottom.rgb, top, smoothstep(0.3, 0.7, v));
    c = mix(c, hue_turn(top, 0.5), smoothstep(0.35, 0.7, r.y) * 0.35);
    c = mix(c, mix(top, vec3<f32>(1.0), 0.25), smoothstep(0.6, 0.85, r.x) * 0.25);
    return c;
}

// Rays: soft beams fanning down from a light above the frame, which sways; the beams turn by
// whole beam-widths each cycle. How bright they add.
fn bg_rays(uv: vec2<f32>) -> f32 {
    let w = 6.2831853 * bg_phase();
    let src = vec2<f32>(0.5 + 0.12 * sin(w), -0.3);
    let d = (uv - src) * vec2<f32>(g.shadow.w, 1.0);
    let a = atan2(d.x, d.y);
    var b = pow(0.5 + 0.5 * sin(a * 9.0 + w + 0.3), 6.0) * 0.6;
    b += pow(0.5 + 0.5 * sin(a * 14.0 - 2.0 * w + 1.9), 8.0) * 0.45;
    b += pow(0.5 + 0.5 * sin(a * 5.0 + 3.0 * w + 4.1), 4.0) * 0.35;
    // Strongest near the light, gone by the bottom; only within the fan below it.
    let fall = exp(-length(d) * 1.2);
    let fan = 1.0 - smoothstep(0.35, 1.1, abs(a));
    return b * fall * fan + exp(-length(d) * 3.0) * 0.25;
}

// Horizon: a grid floor running to a horizon a little below the middle, gliding towards the
// camera by whole cells each cycle, and a glow along the horizon. What it adds.
fn bg_horizon(uv: vec2<f32>) -> vec3<f32> {
    let horizon = 0.6;
    let below = uv.y - horizon;
    // Floor coordinates, worked out everywhere (derivatives need every pixel), used below it.
    let depth = 0.3 / max(below, 0.001);
    let gx = (uv.x - 0.5) * g.shadow.w * depth;
    let gz = depth + bg_phase();
    let fx = abs(fract(gx + 0.5) - 0.5) / max(fwidth(gx), 1e-4);
    let fz = abs(fract(gz + 0.5) - 0.5) / max(fwidth(gz), 1e-4);
    let line = 1.0 - min(min(fx, fz) / 1.25, 1.0);
    // Far lines crowd together at the horizon: they fade into its glow before they do.
    let near = smoothstep(0.015, 0.12, below);
    let ink = mix(g.bg_top.rgb, vec3<f32>(1.0), 0.5);
    let glow = exp(-abs(below) * 16.0) * 0.3 + exp(-abs(below) * 4.0) * 0.08;
    return ink * (line * near * 0.24 + glow);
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
            // Tempered on bright backdrops so a light studio never clips to a harsh white disc,
            // and softened when a laptop lid is shut.
            let glow = device_glow_centre();
            let q = (uv - glow.xy) * vec2<f32>(g.shadow.w, 1.0) / glow.z;
            let bg_lum = dot(g.bg_top.rgb, vec3<f32>(0.2126, 0.7152, 0.0722));
            let lid_k = select(1.0, mix(0.35, 1.0, clamp(g.lid_slide.z, 0.0, 1.0)), g.laptop_hinge.z > 0.5);
            let glow_k = 0.35 * (1.0 - smoothstep(0.25, 0.85, bg_lum) * 0.82) * lid_k;
            c += g.bg_top.rgb * glow_k * exp(-dot(q, q) * 4.0);
        }
    }
    // The studio as the backdrop: what lights the device, seen behind it.
    if (g.env_bg.x > 0.5 && mode != 4u) {
        c = env_backdrop(pixel_ray(in.pos.xy)[1]);
    }
    // The glow round the device, over the background and under it.
    if (g.device_glow.w > 0.0) {
        c += g.device_glow.rgb * device_halo(uv) * g.device_glow.w;
    }
    // Motion: the aurora, silk and flow over colours (pictures and video have their own); the
    // sweep, orbs, rays and horizon over anything. Its amount scales what it adds, or how far
    // it moves the colours from the plain background (past 1, further).
    let motion = u32(g.bg_motion.x + 0.5);
    let amount = g.bg_grad.w;
    let colours = mode == 0u || mode == 1u;
    if (motion == 1u && colours) {
        c = max(mix(c, bg_aurora(uvp, c), amount), vec3<f32>(0.0));
    } else if (motion == 2u) {
        c += mix(g.bg_top.rgb, vec3<f32>(1.0), 0.6) * bg_sweep(uvp) * 0.16 * amount;
    } else if (motion == 3u) {
        c += bg_orbs(uv) * amount;
    } else if (motion == 4u && colours) {
        c = max(mix(c, bg_silk(uvp), amount), vec3<f32>(0.0));
    } else if (motion == 5u && colours) {
        c = max(mix(c, bg_flow(uvp), amount), vec3<f32>(0.0));
    } else if (motion == 6u) {
        c += mix(g.bg_top.rgb, vec3<f32>(1.0), 0.6) * bg_rays(uvp) * 0.3 * amount;
    } else if (motion == 7u) {
        c += bg_horizon(uvp) * amount;
    }
    // The corners a little darker, unless the background is even.
    let v = uv - 0.5;
    c *= 1.0 - 0.35 * dot(v, v) * (1.0 - g.bloom.z);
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
    // (A laptop's shut lid faces its keyboard, not the backdrop: none until it's well open.)
    return screen_average() * g.bloom.w * 0.55 * exp(-d * 3.5) * facing * smoothstep(0.2, 0.9, g.lid_slide.z);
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
    let local = corners[i] * max(g.phone.xy + vec2<f32>(SHADOW_MARGIN), vec2<f32>(select(0.0, g.hand_units.z + SHADOW_MARGIN, g.shadow_geo.x < 0.5))) + vec2<f32>(0.0, g.refl.w);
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
    } else if (g.laptop_hinge.z < 0.0) {
        // A watch has almost as much depth as height. A planar shadow
        // collapses to a line as it turns. Project the three semi-axes of
        // the loop's bounding ellipsoid onto the wall along the key light.
        let centre = (g.model * vec4<f32>(0.0, 0.0, g.laptop_hinge.z, 1.0)).xyz;
        let slope = g.light_dir.xy / max(g.light_dir.z, 0.001);
        let origin = centre.xy + slope * min(g.phone.w - centre.z, 0.0);
        let radii = vec3<f32>(g.phone.x * 0.88, g.phone.y, 0.96);
        let axes = mat3x3<f32>(g.model[0].xyz, g.model[1].xyz, g.model[2].xyz);
        let dx = (vec3<f32>(1.0, 0.0, -slope.x) * axes) * radii;
        let dy = (vec3<f32>(0.0, 1.0, -slope.y) * axes) * radii;
        // Factor the projected ellipse into a scale and shear of a unit
        // disc, preserving the blur in both axes throughout a rotation.
        let width = max(length(dx), 1e-5);
        let shear = dot(dx, dy) / width;
        let height = sqrt(max(dot(dy, dy) - shear * shear, 1e-8));
        p = vec3<f32>(origin + vec2<f32>(local.x * width, dot(local, vec2<f32>(shear, height))), g.phone.w);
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
    if (g.shadow_geo.x < 0.5 && g.laptop_hinge.z < 0.0) {
        // The open loop blocks less light than a solid slab.
        return 0.58 * shadow_at(length(in.local) - 0.94);
    }
    let p = in.local - vec2<f32>(0.0, g.refl.w);
    if (g.stage.x > 0.5 && g.refl.w < -0.1) {
        // A stand-mounted display (Studio Display): crisp soft shadow right under the foot
        // plus a broad, faint diffused shadow from the raised panel above.
        let foot_d = sd_round_rect(p, vec2<f32>(g.phone.x * 0.36, g.phone.y * 0.36), 0.08);
        let canopy_d = sd_round_rect(p, g.phone.xy * vec2<f32>(0.85, 0.45), 0.18);
        let foot = 1.0 - smoothstep(-0.08, 0.28, foot_d);
        let canopy = 1.0 - smoothstep(-0.25, 0.95, canopy_d);
        let a = g.shadow.x * (0.48 * foot + 0.24 * canopy * canopy);
        return vec4<f32>(vec3<f32>(0.0), a);
    }
    var d = sd_round_rect(p, g.phone.xy, g.phone.z);
    // The hand holding it, on a wall behind: its limbs' shadows run into the device's (the limbs
    // are in the model's space, as `local` is). A floor shadow is the device's footprint; a hand
    // in the air leaves none there.
    if (g.shadow_geo.x < 0.5) {
        for (var i = 0; i < 8; i++) {
            let w = g.hand_widths[i / 4][i % 4];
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
    var out = shadow_at(d);
    if (g.laptop_hinge.z > 0.5 && g.limb_n.x > 0.5) {
        // The hand that opens a laptop, on the desk under it (as `vs_shadow` lays it out).
        let up = vec3<f32>(0.0, g.laptop.y, g.laptop.x);
        let s = (in.local.y / g.phone.y * 0.5 + 0.5) * g.laptop.z;
        let q = vec3<f32>(in.local.x, g.laptop_hinge.x, g.laptop_hinge.y) + vec3<f32>(0.0, -g.laptop.x, g.laptop.y) * s - up * g.laptop.w;
        let l = hand_shadow_dir();
        let e = abs(in.local - vec2<f32>(0.0, g.refl.w)) / (g.phone.xy + vec2<f32>(SHADOW_MARGIN));
        let near = 1.0 - smoothstep(0.7, 1.0, max(e.x, e.y));
        let hand = (0.45 * limb_cover(q, up) + 0.5 * (1.0 - limb_shade(q, l))) * near * g.shadow.x;
        out = vec4<f32>(out.rgb * (1.0 - hand), 1.0 - (1.0 - out.a) * (1.0 - hand));
    }
    if (g.stage.x > 0.5) {
        // On a 3D desk, SSAO already supplies the tight contact occlusion; keep cast shadow pure dark & soft.
        out = vec4<f32>(vec3<f32>(0.0), out.a * 0.62);
    }
    return out;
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

// A laptop's lid and screen (their materials raised by `laptop::LID`) turned about the hinge,
// and the material put back: the position, normal and material, in the device's own space.
struct Lid {
    pos: vec3<f32>,
    normal: vec3<f32>,
    material: f32,
};

// How far a point of a laptop's base goes down with a key that is typed.
fn key_down(pos: vec3<f32>) -> vec3<f32> {
    if (g.keys[0].w <= 0.0) { return vec3<f32>(0.0); }
    let up = vec3<f32>(0.0, g.laptop.y, g.laptop.x);
    let p = pos - vec3<f32>(0.0, g.laptop_hinge.x, g.laptop_hinge.y);
    let along = dot(p, vec3<f32>(0.0, -g.laptop.x, g.laptop.y));
    // (the deck's own top is cut round the keys, and its underside is far below them)
    if (dot(p, up) < -0.5 * g.laptop.w) { return vec3<f32>(0.0); }
    for (var i = 0; i < 4; i++) {
        if (g.keys[i].w > 0.0 && abs(p.x - g.keys[i].x) < g.keys[i].z && abs(along - g.keys[i].y) < g.keys_deep[i]) { return up * g.keys[i].w; }
    }
    return vec3<f32>(0.0);
}

fn turn_lid(in: VIn) -> Lid {
    if (in.material < 50.0) {
        return Lid(in.pos - key_down(in.pos), in.normal, in.material);
    }
    let c = g.lid.x;
    let s = g.lid.y;
    let q = in.pos.yz - g.lid.zw;
    let pos = vec3<f32>(in.pos.x, q.x * c - q.y * s + g.lid.z, q.x * s + q.y * c + g.lid.w) + vec3<f32>(0.0, g.lid_slide.xy);
    let normal = vec3<f32>(in.normal.x, in.normal.y * c - in.normal.z * s, in.normal.y * s + in.normal.z * c);
    return Lid(pos, normal, in.material - 100.0);
}

@vertex
fn vs_phone(in: VIn) -> VOut {
    let lid = turn_lid(in);
    let world = g.model * vec4<f32>(lid.pos, 1.0);
    var o: VOut;
    o.pos = g.view_proj * world;
    o.world = world.xyz;
    o.normal = (g.model * vec4<f32>(lid.normal, 0.0)).xyz;
    o.uv = in.uv;
    o.material = lid.material;
    o.color = in.color;
    o.pbr = in.pbr;
    return o;
}

fn fresnel(cos_t: f32, f0: f32) -> f32 {
    return f0 + (1.0 - f0) * pow(1.0 - cos_t, 5.0);
}

@vertex
fn vs_reflect(in: VIn) -> VOut {
    let lid = turn_lid(in);
    let world = g.mirror * vec4<f32>(lid.pos, 1.0);
    var o: VOut;
    o.pos = g.view_proj * world;
    o.world = world.xyz;
    o.normal = (g.mirror * vec4<f32>(lid.normal, 0.0)).xyz;
    o.uv = in.uv;
    o.material = lid.material;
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
    return vec4<f32>(shoulder(c + key_glow(in)) * a, a);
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

// The scene's depth buffer (lens blur only): multisampled, or not when the engine draws
// without MSAA.
@group(2) @binding(0) var scene_depth_ms: texture_depth_multisampled_2d;
@group(2) @binding(1) var scene_depth: texture_depth_2d;

// Per pixel: lens blur radius (px) and distance from the camera, from the depth the scene drew
// there: every device, front or back, and the floor's reflections, at its own distance; what
// the scene didn't draw over (the background) is far away.
fn coc_at(frag: vec2<f32>, d: f32) -> vec4<f32> {
    let far_coc = g.dof.x;
    if (d >= 1.0) {
        return vec4<f32>(far_coc, 1.0e4, 0.0, 1.0);
    }
    let ndc = vec2<f32>(frag.x * g.resolution.z * 2.0 - 1.0, 1.0 - frag.y * g.resolution.w * 2.0);
    let p = g.inv_view_proj * vec4<f32>(ndc, d, 1.0);
    let depth = distance(p.xyz / p.w, g.cam_pos.xyz);
    let k = clamp(abs(depth - g.dof.y) / g.dof.y * 5.0, 0.0, 1.0);
    return vec4<f32>(far_coc * k, depth, 0.0, 1.0);
}

@fragment
fn fs_coc(in: BgOut) -> @location(0) vec4<f32> {
    return coc_at(in.pos.xy, textureLoad(scene_depth, vec2<i32>(in.pos.xy), 0));
}

// Multisampled: the nearest of the pixel's samples, so a device's edge keeps the device's blur.
@fragment
fn fs_coc_ms(in: BgOut) -> @location(0) vec4<f32> {
    let px = vec2<i32>(in.pos.xy);
    var d = 1.0;
    for (var i = 0; i < i32(textureNumSamples(scene_depth_ms)); i++) {
        d = min(d, textureLoad(scene_depth_ms, px, i));
    }
    return coc_at(in.pos.xy, d);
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

// Composites a fading device rendered opaquely into an offscreen linear buffer onto the scene.
@fragment
fn fs_fade_comp(in: BgOut) -> @location(0) vec4<f32> {
    let px = vec2<i32>(in.pos.xy);
    return textureLoad(video_tex, px, 0) * g.screen_fx.z;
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
    let opaque = u32(g.bg_params.x + 0.5) != 4u;
    // Colour grading (exposure EV, perceptual contrast, Rec.709 saturation) in straight space so
    // transparent exports keep clean alpha edges; skipped bit-for-bit when neutral.
    if (abs(g.grade.x) > 1e-4 || abs(g.grade.y - 1.0) > 1e-4 || abs(g.grade.z - 1.0) > 1e-4) {
        var gc = select(vec3<f32>(0.0), c / max(a, 1e-5), a > 1e-5);
        gc *= exp2(g.grade.x);
        if (abs(g.grade.y - 1.0) > 1e-4) {
            let s = clamp((to_srgb(max(gc, vec3<f32>(0.0))) - 0.5) * g.grade.y + 0.5, vec3<f32>(0.0), vec3<f32>(4.0));
            gc = to_linear(s);
        }
        if (abs(g.grade.z - 1.0) > 1e-4) {
            let luma = dot(gc, vec3<f32>(0.2126, 0.7152, 0.0722));
            gc = max(mix(vec3<f32>(luma), gc, g.grade.z), vec3<f32>(0.0));
        }
        c = gc * a;
    }
    // The vignette darkens the picture towards its corners, under Front titles; not on a
    // transparent output, whose picture is only the device.
    if (g.post.x > 0.0 && opaque) {
        let r = length(in.uv - 0.5) * 1.41421356;
        let fall = smoothstep(mix(0.8, 0.05, g.post.y), 1.05, r);
        c *= 1.0 - g.post.x * 0.9 * fall;
    }
    // Dip-to-Black clip/entrance/exit transition: fades scene cleanly to black (or clear on transparent).
    if (g.grade.w > 1e-4) {
        let keep = clamp(1.0 - g.grade.w, 0.0, 1.0);
        c *= keep;
        if (!opaque) { a *= keep; }
    }
    let front = textureLoad(small_tex, px, 0);
    c = c * (1.0 - front.a) + front.rgb;
    a = clamp(a * (1.0 - front.a) + front.a, 0.0, 1.0);
    // Outputs are premultiplied in encoded (sRGB) space, as Core Image and video encoders read
    // them: un-premultiply, dither and encode, then premultiply. Opaque pixels are unchanged.
    var straight = select(vec3<f32>(0.0), c / max(a, 1e-5), a > 1e-5);
    // Grain over the whole picture, titles too, new each frame (as the background's: in
    // proportion to the colour under it).
    if (g.post.z > 0.0 && opaque) {
        let n = hash(in.pos.xy * 0.37 + vec2<f32>(g.bg_motion.y * 977.0, g.bg_motion.y * 613.0)) - 0.5;
        straight *= 1.0 + n * 0.22 * g.post.z;
    }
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
    for (var i = 0; i < 48; i++) {
        if (i >= n) { break; }
        if (g.limb_b[i].w > 99.5) { continue; }       // the palm shades the device, not these
        let h = limb_ray(p, l, i);
        // The limbs are rounder than the fingers they stand for: a shadow from one is kept soft
        // and partial, so its outline never shows.
        let soft = 0.03 + 0.34 * h.y;
        lit = min(lit, mix(0.45, 1.0, smoothstep(-soft * 0.4, soft, h.x)));
    }
    return lit;
}

// `limb_light` for a laptop under a hand, which may be a hand's breadth off it: there the shadows of
// fingers side by side have run together, and the nearest one's alone would leave a streak for each.
fn limb_shade(p: vec3<f32>, l: vec3<f32>) -> f32 {
    var sum = 1e-6;
    let n = i32(g.limb_n.x + 0.5);
    for (var i = 0; i < 48; i++) {
        if (i >= n) { break; }
        if (g.limb_b[i].w > 99.5) { continue; }
        let h = limb_ray(p, l, i);
        sum += exp(-4.0 * h.x / (0.03 + 0.34 * h.y));
    }
    return mix(0.45, 1.0, smoothstep(-0.4, 1.0, -0.25 * log(sum)));
}

// `limb_light` for a point of a hand's own skin. The finger it belongs to is right under it and
// not in its light: only a bone the ray comes to some way off throws a shadow.
fn limb_light_on_skin(p: vec3<f32>, l: vec3<f32>) -> f32 {
    var lit = 1.0;
    let n = i32(g.limb_n.x + 0.5);
    for (var i = 0; i < 48; i++) {
        if (i >= n) { break; }
        if (g.limb_b[i].w > 99.5) { continue; }
        let h = limb_ray(p, l, i);
        let soft = 0.03 + 0.34 * h.y;
        let r = g.limb_a[i].w;
        lit = min(lit, mix(1.0, mix(0.45, 1.0, smoothstep(-soft * 0.4, soft, h.x)), smoothstep(r, 2.6 * r, h.y)));
    }
    return lit;
}

// How much of finger bone `i`, where it is nearest `p`, stands in front of the glass there (facing
// `n`): 1 all of it, 0 for a finger behind the device, which on a thin one is as near as one on it.
fn limb_before(p: vec3<f32>, n: vec3<f32>, i: i32) -> f32 {
    let a = g.limb_a[i].xyz;
    let ab = g.limb_b[i].xyz - a;
    let s = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-8), 0.0, 1.0);
    return smoothstep(-g.limb_a[i].w, 0.0, dot(a + ab * s - p, n));
}

// How closed in `p`, on glass facing `n`, is by the fingers near it: 0 open, 1 touched.
fn limb_near(p: vec3<f32>, n: vec3<f32>, reach: f32) -> f32 {
    var near = 0.0;
    let count = i32(g.limb_n.x + 0.5);
    for (var i = 0; i < 48; i++) {
        if (i >= count) { break; }
        if (g.limb_b[i].w > 99.5) { continue; }       // the palm shades the device, not these
        let a = g.limb_a[i].xyz;
        let ab = g.limb_b[i].xyz - a;
        let s = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-8), 0.0, 1.0);
        let d = length(p - a - ab * s) - g.limb_a[i].w;
        near = max(near, (1.0 - smoothstep(0.0, reach, d)) * limb_before(p, n, i));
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
fn hand_height(uv: vec2<f32>, fine: f32, nail: f32, taut: f32) -> f32 {
    // Taut skin (over a bent knuckle) has its folds drawn out: the relief keeps its broad run
    // and its finest grain, and loses what lies between.
    var relief = textureSample(hand_detail, hand_samp, uv).r;
    if (taut > 0.0) {
        relief += taut * (textureSampleLevel(hand_detail, hand_samp, uv, TAUT_LOD).r - textureSampleLevel(hand_detail, hand_samp, uv, TAUT_FINE).r);
    }
    let baked = (relief - 0.5) * 0.002;
    if (fine <= 0.0) { return baked; }       // (most hands in most videos: the furrows are the costly part)
    let mm = uv * g.hand_units.y * 1000.0;
    let furrows = skin_cells(mm / 0.42) * 0.6 + skin_cells(mm / 0.17 + vec2<f32>(3.7, 1.3)) * 0.4;
    return baked - furrows * 0.000028 * fine * (1.0 - nail);
}

// The smaller copies of the hand's textures that taut skin is read from. In the one a texel is
// some 3 mm of skin across (in a 4096 atlas): a knuckle's folds are gone and its tone is left.
// In the other it is a third of a millimetre: all but the pores. Their difference is the folds.
const TAUT_LOD: f32 = 5.0;
const TAUT_FINE: f32 = 2.0;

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
        case 0: { return vec3<f32>(1.0, 0.97, 0.95) * mix(1.08, 0.9, dark); }
        case 1: { return vec3<f32>(1.0, 0.96, 0.92) * mix(0.24, 0.54, dark); }
        case 2: { return vec3<f32>(0.92, 0.95, 1.0) * mix(0.2, 0.3, dark); }
        case 3: { return vec3<f32>(1.0, 0.97, 0.93) * mix(0.21, 0.2, dark); }
        default: { return vec3<f32>(0.88, 0.94, 1.0) * mix(0.16, 0.14, dark); }
    }
}

// What is left of it in a dark scene when the screen faces the camera: little but what comes from
// behind, and that warm, as light that has been through skin is.
fn hand_light_shown(i: i32) -> vec3<f32> {
    switch i {
        case 0: { return vec3<f32>(0.36, 0.31, 0.28); }
        case 1: { return vec3<f32>(1.15, 1.0, 0.92); }
        case 2: { return vec3<f32>(1.9, 1.5, 1.28); }
        case 3: { return vec3<f32>(0.4, 0.36, 0.33); }
        default: { return vec3<f32>(0.3, 0.26, 0.24); }
    }
}

// How big it is (soft shadows, wide highlights).
fn hand_light_size(i: i32) -> f32 {
    switch i {
        case 0: { return 0.56; }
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
    if (g.half_box.w > 0.5) {        // a Duo: its two halves, wherever they have folded to
        return min(sd_slab((g.half_a * vec4<f32>(p, 1.0)).xyz, g.half_box.xyz), sd_slab((g.half_b * vec4<f32>(p, 1.0)).xyz, g.half_box.xyz));
    }
    return sd_slab(p, vec3<f32>(g.phone.xy, g.dof.z));
}

fn sd_slab(p: vec3<f32>, half: vec3<f32>) -> f32 {
    let r = min(g.phone.z, min(half.x, half.y));
    let q = abs(p.xy) - half.xy + vec2<f32>(r);
    let w = vec2<f32>(length(max(q, vec2<f32>(0.0))) + min(max(q.x, q.y), 0.0) - r, abs(p.z) - half.z);
    return min(max(w.x, w.y), 0.0) + length(max(w, vec2<f32>(0.0)));
}

// How much of a light along `l` reaches `p` past the device: its edge sharp near the device and
// softer further off, wider for a bigger light (stepping along the ray, the nearest it passes).
fn phone_light(p: vec3<f32>, l: vec3<f32>, size: f32) -> f32 {
    var lit = 1.0;
    let unit = g.phone.y;
    var t = 0.006 * unit;
    for (var i = 0; i < 24; i++) {
        let h = sd_phone(p + l * t);
        // A ray grazing the edge sees half the softbox. Follow it a little way
        // inside as well, so both halves of the penumbra fall across the palm.
        lit = min(lit, 0.5 + 0.5 * h / (0.009 * unit + size * t));
        t += clamp(abs(h), 0.012 * unit + 0.14 * t, 0.45 * unit);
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

// How dark the backdrop is, 0 to 1. It counts as light if any of it is (a gradient that runs dark
// is still a light scene).
fn hand_dark() -> f32 {
    return 1.0 - smoothstep(0.03, 0.3, hand_backdrop());
}

fn hand_backdrop() -> f32 {
    return max(dot(g.bg_top.rgb, vec3<f32>(0.2126, 0.7152, 0.0722)), dot(g.bg_bottom.rgb, vec3<f32>(0.2126, 0.7152, 0.0722)));
}

// The hand's skin. What the fingers keep from each other is worked out here, not for each pixel:
// it goes through every bone, it is soft, and the mesh's points are half a millimetre apart. It
// goes in `color`, which skin has no other use for: x how much of the key light passes the other
// fingers, y how closed in by them it is.
@vertex
fn vs_hand(in: VIn) -> VOut {
    let world = g.model * vec4<f32>(in.pos, 1.0);
    let n_own = normalize(in.normal);
    let key = normalize((g.inv_model * vec4<f32>(normalize(view_axes() * hand_light_dir(0, hand_dark())), 0.0)).xyz);
    var o: VOut;
    o.pos = g.view_proj * world;
    o.world = world.xyz;
    o.normal = (g.model * vec4<f32>(in.normal, 0.0)).xyz;
    o.uv = in.uv;
    o.material = in.material;
    o.color = vec3<f32>(limb_light_on_skin(in.pos + n_own * 0.012, key), limb_cover(in.pos + n_own * 0.015, n_own), 0.0);
    o.pbr = in.pbr;
    return o;
}

@fragment
fn fs_hand(in: VOut) -> @location(0) vec4<f32> { return hand_color(in); }

fn hand_color(in: VOut) -> vec4<f32> {
    let ng = normalize(in.normal);
    let v = normalize(g.cam_pos.xyz - in.world);
    // Skin over a bent knuckle is pulled taut (the vertex says how far, see `hand::Taut`): the
    // folds it lay in open out, and with them their dark lines, their relief and their shade.
    let taut = clamp(in.pbr.x, 0.0, 1.0) * 0.9;
    var base = textureSample(hand_tex, hand_samp, in.uv).rgb;
    var det = textureSample(hand_detail, hand_samp, in.uv);
    if (taut > 0.0) {
        base = max(base + taut * (textureSampleLevel(hand_tex, hand_samp, in.uv, TAUT_LOD).rgb - textureSampleLevel(hand_tex, hand_samp, in.uv, TAUT_FINE).rgb), vec3<f32>(0.0));
        det = vec4<f32>(clamp(det.rgb
            + taut * (textureSampleLevel(hand_detail, hand_samp, in.uv, TAUT_LOD).rgb - textureSampleLevel(hand_detail, hand_samp, in.uv, TAUT_FINE).rgb), vec3<f32>(0.0), vec3<f32>(1.0)), det.a);
    }
    let nail = det.a;

    // The relief turns the normal: the height's slope along the texture's axes, carried into the
    // world by how the texture lies on the surface here (its derivatives across the pixel).
    let dp1 = dpdx(in.world);
    let dp2 = dpdy(in.world);
    let duv1 = dpdx(in.uv);
    let duv2 = dpdy(in.uv);
    let metre = g.hand_units.x * length(g.model[1].xyz);             // world units to a metre of hand
    let footprint = max(length(duv1), length(duv2));
    let px_mm = footprint * g.hand_units.y * 1000.0;
    let fine = 1.0 - smoothstep(0.05, 0.14, px_mm);
    let e = max(0.5 / f32(textureDimensions(hand_detail).x), footprint * 0.5);
    let hu = (hand_height(in.uv + vec2<f32>(e, 0.0), fine, nail, taut) - hand_height(in.uv - vec2<f32>(e, 0.0), fine, nail, taut)) / (2.0 * e);
    let hv = (hand_height(in.uv + vec2<f32>(0.0, e), fine, nail, taut) - hand_height(in.uv - vec2<f32>(0.0, e), fine, nail, taut)) / (2.0 * e);
    let dhdx = (hu * duv1.x + hv * duv1.y) * metre;
    let dhdy = (hu * duv2.x + hv * duv2.y) * metre;
    let r1 = cross(dp2, ng);
    let r2 = cross(ng, dp1);
    let det3 = dot(dp1, r1);
    let slope = sign(det3) * (dhdx * r1 + dhdy * r2) / max(abs(det3), 1e-12);
    // Keep the ridge of a crease, but suppress sparkling normals at atlas edges.
    let n = normalize(ng - slope * inverseSqrt(1.55 + 3.0 * dot(slope, slope)));

    let ndv = max(dot(n, v), 0.0);
    let p = (g.inv_model * vec4<f32>(in.world, 1.0)).xyz;
    let n_own = normalize((g.inv_model * vec4<f32>(ng, 0.0)).xyz);
    let gap = sd_phone(p);
    let contact = (1.0 - smoothstep(0.0, 0.04, gap)) * (1.0 - nail);
    // Pressure pales the pads. Let the painted colour show through the nail plate.
    // A pressed fingertip's nail (the vertex says how pressed, see `hand::Squash`) loses its pink.
    let pressed = clamp(in.pbr.y, 0.0, 1.0);
    let grey = dot(base, vec3<f32>(0.2126, 0.7152, 0.0722));
    let blanched = mix(base, vec3<f32>(1.24, 1.0, 0.86) * grey * 1.18, nail * pressed * 0.45);
    // Skin before a white backdrop has light all round it: paler, and less red. (Light skin: dark
    // skin only goes grey by it.)
    let pallor = smoothstep(0.35, 0.8, hand_backdrop()) * smoothstep(0.06, 0.3, grey);
    let pale_skin = mix(vec3<f32>(grey), blanched, mix(1.0, 0.74, pallor)) * mix(1.0, 1.1, pallor);
    let albedo = pale_skin * (vec3<f32>(1.0) + contact * vec3<f32>(0.035, 0.12, 0.14) + pressed * (1.0 - nail) * vec3<f32>(0.01, 0.05, 0.06));
    // Light scatters under skin, red furthest: red is lit as if the surface were smooth and goes
    // on round past where it turns from the light, blue sees every furrow and stops at the edge.
    let n_red = normalize(mix(n, ng, 0.75));
    let n_green = normalize(mix(n, ng, 0.35));
    let axes = view_axes();
    let dark = hand_dark();
    let night = 1.0 - smoothstep(0.006, 0.035, hand_backdrop());
    // (With the lights down round a laptop, the hand goes nearly as dark as it.)
    let lights = max(g.env_bg.w, 0.05);
    // It follows the studio's brightness half way; turned down in a dark scene, all but all the
    // way, or a hand in daylight would hold a phone in the dark.
    let studio = g.env.x / lights;
    let exposure = mix(1.0, studio, mix(0.5, 0.96, night * step(studio, 1.0))) * mix(1.0, lights, 0.65);
    // In a dark scene the light is behind the device: seen from the back the hand is well lit, and
    // as the screen comes round to the camera it sinks into shadow. Its edges stay lit, and the
    // screen's own light is on it.
    let shown = night * smoothstep(-0.35, 0.45, dot(normalize(g.model[2].xyz), axes[2]));
    // (A hand out before the screen is between it and the camera: all but its outline is dark.)
    // (Dark skin keeps enough of the light to be seen.)
    let kept = mix(1.0, 1.7, shown * (1.0 - smoothstep(0.03, 0.25, grey)));
    let before = kept * mix(1.0, 0.22, shown * smoothstep(0.1, 0.5, p.z) * (1.0 - g.laptop_hinge.z));
    let wrap = vec3<f32>(0.28, 0.16, 0.11) * mix(1.0, 0.6, shown);
    let rough = mix(0.54 + 0.07 * (1.0 - det.g) - 0.055 * taut, 0.30, nail);
    let f0 = mix(0.023, 0.042, nail);
    var lit = vec3<f32>(0.0);
    var shine = vec3<f32>(0.0);
    var through = vec3<f32>(0.0);
    for (var i = 0; i < HAND_LIGHTS; i++) {
        var toward = hand_light_dir(i, dark);
        // (Round to the side, on the fingertips that come round the device's edge.)
        if (i == 2) { toward = normalize(mix(toward, vec3<f32>(-0.95, 0.3, -0.06), shown)); }
        let l = normalize(axes * toward);
        let col = hand_light_col(i, dark) * exposure * before * mix(vec3<f32>(1.0), hand_light_shown(i), shown);
        let size = hand_light_size(i);
        let l_own = normalize((g.inv_model * vec4<f32>(l, 0.0)).xyz);
        // The device in the way, and (for the key) a finger in the way of it.
        var s = phone_light(p + n_own * 0.01 * g.phone.y, l_own, size);
        if (i == 0) { s = min(s, in.color.x); }
        let ndl = vec3<f32>(dot(n_red, l), dot(n_green, l), dot(n, l));
        // Soft terminator, wider for red light diffusing through the dermis.
        let diffuse_lobe = 0.5 * (ndl + sqrt(ndl * ndl + wrap * wrap));
        lit += col * diffuse_lobe * skin_shadow(s);
        // Its highlight: the skin's oil, broken up by the furrows (they turn `n`), wider for a
        // bigger light.
        // Two lobes: a sharp one from the film of oil, a broad one from the skin under it.
        let h = normalize(l + v);
        let nl = max(dot(n, l), 0.0);
        let fr = f0 + (1.0 - f0) * pow(1.0 - max(dot(v, h), 0.0), 5.0);
        let lobes = mix(0.28 * ggx(n, h, ndv, nl, rough * 0.72, size) + 0.72 * ggx(n, h, ndv, nl, rough, size),
                        0.35 * ggx(n, h, ndv, nl, 0.2, size * 0.6) + 0.65 * ggx(n, h, ndv, nl, 0.36, size * 1.5), nail);
        shine += col * fr * nl * s * lobes;
        // Thin flesh (fingers, their tips, the web of the thumb) glows red with a light behind it.
        let behind = max(dot(-ng, l), 0.0) * (0.35 + 0.65 * pow(max(dot(v, -l), 0.0), 2.0));
        through += col * behind * s;
    }
    // The room's own light fills in, more on a light backdrop.
    let room = vec3<f32>(irradiance(n_red).r, irradiance(n_green).g, irradiance(n).b) * mix(0.3, 0.12, dark) * mix(vec3<f32>(1.0), vec3<f32>(0.4, 0.34, 0.31), shown);
    // The screen lights what is over it and turned towards it, in its own colours; with the studio
    // turned down in the dark it is what the hand is seen by.
    // (`q` is over a glass `glass` half wide and high, its plane at z 0)
    var q = vec3<f32>(p.xy, p.z - g.dof.z);
    var glass = g.phone.xy;
    var facing = n_own.z;
    if (g.half_box.w > 0.5) {
        q = (g.half_a * vec4<f32>(p, 1.0)).xyz + vec3<f32>(g.half_box.x, 0.0, -g.half_box.z);
        glass = vec2<f32>(2.0 * g.half_box.x, g.half_box.y);
        facing = (g.half_a * vec4<f32>(n_own, 0.0)).z;
    }
    let over = q.z;
    let beside = max(abs(q.x) - glass.x, abs(q.y) - glass.y);
    // Skin sees as wide a patch of the screen as it is far from it: from any distance the picture's
    // colours have run together, not landed on it like a slide.
    let patch_r = 0.03 + 0.9 * max(over, 0.0) + 0.5 * max(beside, 0.0);
    var screen_light = vec3<f32>(0.0);
    for (var i = 0; i < 12; i++) {
        let turn = f32(i) * 2.39996;
        let at = q.xy + patch_r * sqrt((f32(i) + 0.5) / 12.0) * vec2<f32>(cos(turn), sin(turn));
        let screen_d = (vec2<f32>(at.x / glass.x, -at.y / glass.y) * 0.5) * g.screen_uv.xy + 0.5 + g.screen_uv.zw;
        screen_light += textureSampleLevel(hand_screen, hand_samp, video_uv(clamp(screen_d, vec2<f32>(0.0), vec2<f32>(1.0))), 0.0).rgb / 12.0;
    }
    let glow = screen_light * (1.0 - clamp(g.style.y, 0.0, 1.0)) * smoothstep(-0.02, 0.03, over) * exp(-max(over, 0.0) / mix(0.42, 0.7, night))
        * (1.0 - smoothstep(-0.05, mix(0.3, 0.5, night), beside)) * pow(clamp(0.5 - 0.5 * facing, 0.0, 1.0), 1.5) * mix(0.62, 1.8 + 3.2 * (1.0 - min(studio, 1.0)), night);
    let glows = (through * mix(0.3, 0.1, shown) + irradiance(-ng) * mix(0.1, 0.04, shown)) * vec3<f32>(1.0, 0.36, 0.24) * (0.15 + 0.85 * det.b);
    // Shadow in skin is warm: where little light reaches (between fingers, in creases, against
    // the device) red is lost last.
    // Over the glass there is the screen's own light: only what all but touches it is closed in.
    let open = max(smoothstep(-0.01, 0.16, gap), smoothstep(0.0, 0.035, over) * (1.0 - smoothstep(-0.04, 0.02, beside)));
    let shade = mix(0.38, 1.0, open) * mix(1.0, det.g, 0.85);
    let occl = pow(vec3<f32>(shade), vec3<f32>(0.72, 1.0, 1.12));
    let crease = pow(vec3<f32>(mix(1.0, det.g, 0.45)), vec3<f32>(0.72, 1.0, 1.12));
    // The sides of adjacent fingers see little of the room, especially when
    // curled. The outward normal excludes bones behind this patch of skin.
    let closed = in.color.y;
    let bounce = vec3<f32>(1.0) - closed * vec3<f32>(0.36, 0.47, 0.51);
    let diffuse = albedo * (lit * crease * (1.0 - 0.16 * closed) + (room * occl + glows) * bounce + glow);
    // The room in the skin's sheen, and the lights' own highlights.
    let r = reflect(-v, n);
    // On dark skin the room's sheen is most of what is seen where skin turns away, and a plain
    // room's is a grey film: there it keeps to the lights' own highlights.
    let pale = smoothstep(0.04, 0.3, dot(base, vec3<f32>(0.2126, 0.7152, 0.0722)));
    let fe = f0 + (1.0 - f0) * pow(1.0 - ndv, 5.0) * mix(mix(0.2, 0.5, pale), 0.9, nail);
    let spec = (env_lod_at(r, env_lod(rough)) * mix(1.0, 0.35, shown) * fe * shade * mix(mix(0.35, 0.22, dark) * mix(0.5, 1.0, pale), mix(0.5, 0.85, pale), nail) + shine * mix(1.0, det.g, 0.7) * mix(1.0, 0.35, shown * nail)) * bounce;
    // Fine hairs catch light at grazing angles.
    let sheen = irradiance(ng) * mix(1.0, 0.35, shown) * pow(1.0 - max(dot(ng, v), 0.0), 3.0) * 0.028 * (1.0 - nail) * shade * mix(0.3, 1.0, pale);
    // Skin that is closed in and seen edge on would mirror a room that the hand itself is in the way
    // of: under a palm held over a laptop it shone as a grey patch.
    let hidden = 1.0 - min(closed * 2.2, 1.0) * (1.0 - smoothstep(0.05, 0.55, ndv)) * (1.0 - nail);
    return vec4<f32>(shoulder(diffuse + (spec + sheen) * hidden), 1.0);
}

// How much of the room a hand hides from a point `p` of the device it holds, facing `n` (the
// device's own space): 0 none, towards 1 under it. Each bone is a round bar, which hides as
// much of an evenly lit room as its width is to its distance (that is exact for a long bar
// straight overhead), and nothing when it lies behind the surface. A finger's bones run end to
// end and count once, by the one that hides most; fingers and the palm's bars lie side by
// side, each in its own part of the sky, and add up.
fn limb_cover(p: vec3<f32>, n: vec3<f32>) -> f32 {
    var cover = 0.0;
    var part = -1.0;
    var most = 0.0;
    let count = i32(g.limb_n.x + 0.5);
    for (var i = 0; i < 48; i++) {
        if (i >= count) { break; }
        let a = g.limb_a[i].xyz;
        let ab = g.limb_b[i].xyz - a;
        let s = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-8), 0.0, 1.0);
        let to = a + ab * s - p;
        let far = max(length(to), 1e-5);
        // The limbs are drawn a little thinner than the fingers they stand for.
        let wide = g.limb_a[i].w * 1.16;
        // Finite segments cover less of the sky than an infinite cylinder.
        // In particular, a distant palm must not turn the entire back grey.
        let span = length(ab);
        let hides = min(wide / far, 1.0) * max(dot(n, to / far), 0.0)
            * min((0.55 * span + wide) / far, 1.0);
        if (g.limb_b[i].w != part) {
            cover += (1.0 - cover) * most;
            most = 0.0;
            part = g.limb_b[i].w;
        }
        most = max(most, hides);
    }
    return cover + (1.0 - cover) * most;
}

// The light a hand's shadow is from, in the device's space. An arm over a laptop's keys is a hand's
// breadth off them: by the scene's own light, which comes from the front, its shadow would fall
// behind it, out of the camera's sight, and the arm would float. There it comes from overhead.
fn hand_shadow_dir() -> vec3<f32> {
    let l = normalize((g.inv_model * vec4<f32>(g.light_dir.xyz, 0.0)).xyz);
    if (g.laptop_hinge.z < 0.5) { return l; }
    return normalize(l * 0.35 + vec3<f32>(0.0, g.laptop.y, g.laptop.x));
}

// The light a hand's fingers leave the body of the device they hold (the glass has its own, see
// `screen_color`). A finger lying on the back or wrapped round the frame keeps the room's light
// from the body beside it: a soft dark that deepens to where they touch. Without it the hand
// reads as laid over a picture of a phone. And a finger in the key light's way casts its shadow.
fn hand_on_body(in: VOut) -> f32 {
    if (g.limb_n.x < 0.5) { return 1.0; }
    let p = (g.inv_model * vec4<f32>(in.world, 1.0)).xyz;
    let n = normalize((g.inv_model * vec4<f32>(in.normal, 0.0)).xyz);
    let l = hand_shadow_dir();
    let facing = smoothstep(0.0, 0.2, dot(n, l));
    var key = 1.0;
    if (g.laptop_hinge.z > 0.5) { key = mix(1.0, limb_shade(p + n * 0.012, l), facing * 0.9); } else { key = mix(1.0, limb_light(p + n * 0.012, l), facing * 0.7); }
    // Light still comes in under and between the fingers, off the skin itself: never black.
    return (1.0 - 0.72 * limb_cover(p, n)) * key;
}

@fragment
fn fs_phone(in: VOut) -> @location(0) vec4<f32> {
    let lit = textureLoad(occl_tex, vec2<i32>(in.pos.xy), 0).r * hand_on_body(in);
    return vec4<f32>(shoulder(phone_color(in) * lit + lid_spill(in) * (0.35 + 0.65 * lit) + key_glow(in)), 1.0);
}

// The light under a laptop's keys (`laptop::KEY_LEGEND`, `key_leak`), as a real one looks in the
// dark: white through the legends, as bright in a thin line under each key's foot, and spilling
// faintly up its side and over the plate between them.
fn key_glow(in: VOut) -> vec3<f32> {
    let local = (g.inv_model * vec4<f32>(in.world, 1.0)).xyz;
    let footprint = length(fwidth(local)) * 620.0;
    let leak = clamp(-1.0 - in.pbr.x, 0.0, 1.0);
    let px = max(fwidth(in.pbr.x), 1e-4);
    let level = g.lid_slide.w;
    let past = in.material - 3.0;
    if (level <= 0.0 || g.laptop_hinge.z < 0.5 || g.clay.w > 0.5 || g.refl.z > 0.5 || past < -0.01 || past > 0.21) { return vec3<f32>(0.0); }
    let white = vec3<f32>(0.90, 0.96, 1.0);
    // Where on the deck, in millimetres: no two keys are lit quite alike.
    let mm = g.phone.x / 151.0;
    let at = vec2<f32>(local.x, dot(local.yz, vec2<f32>(-g.laptop.x, g.laptop.y))) / mm;
    let uneven = 0.93 + 0.07 * sin(at.x * 0.19 + at.y * 0.31) * sin(at.y * 0.23 - at.x * 0.11);
    if (past > 0.19) {
        // Strokes finer than a pixel give up some of it, as their ink does (`phone_color`).
        return white * level * uneven * mix(0.98, 0.85, smoothstep(2.0, 9.0, footprint));
    }
    // The line, averaged over the pixel, and fading as the whole side comes down to a few
    // pixels: finer than that it crawled as the laptop moved. The key's mounts break it up.
    let foot = clamp((leak + 0.5 * px - 0.80) / px, 0.0, 1.0) * mix(1.0, 0.12, smoothstep(0.12, 0.5, px));
    let mounts = 0.70 + 0.30 * sin(at.x * 1.1) * sin(at.y * 1.1 + 0.6);
    return white * level * uneven * (0.75 * foot * mounts + 0.05 * leak * leak);
}

// A laptop's screen lighting its own base: the deck, the keys and the trackpad take the picture's
// colour, faintly with the lid open and strongly as it comes down over them (the room's light is
// shut out as the screen nears). The screen is six patches of the picture's average, each lighting
// the surface by how squarely they face each other and how near they are.
fn lid_spill(in: VOut) -> vec3<f32> {
    if (g.laptop_hinge.z < 0.5 || abs(in.material - 3.0) > 0.5) { return vec3<f32>(0.0); }
    let local = (g.inv_model * vec4<f32>(in.world, 1.0)).xyz;
    // The base alone: what's at or under the deck (the lid's face, shut, lies just over it).
    let up = vec3<f32>(0.0, g.laptop.y, g.laptop.x);
    if (dot(local - vec3<f32>(0.0, g.laptop_hinge.x, g.laptop_hinge.y), up) > 0.004) { return vec3<f32>(0.0); }
    let n = normalize((g.inv_model * vec4<f32>(normalize(in.normal), 0.0)).xyz);
    let c = g.lid.x;
    let s = g.lid.y;
    let facing = vec3<f32>(0.0, -s, c);
    // How much of what the surface sees is screen: fifteen patches, each softened to its own
    // size (nearer than that it's no longer a point, and showed as a blob of its own).
    var seen = 0.0;
    let tile = 4.0 * g.phone.x * g.phone.y / 15.0;
    for (var i = 0; i < 5; i++) {
        for (var j = 0; j < 3; j++) {
            let at = vec3<f32>((f32(i) - 2.0) * 0.4 * g.phone.x, (f32(j) - 1.0) * 0.62 * g.phone.y, 0.022);
            let q = at.yz - g.lid.zw;
            let p = vec3<f32>(at.x, q.x * c - q.y * s + g.lid.z, q.x * s + q.y * c + g.lid.w) + vec3<f32>(0.0, g.lid_slide.xy);
            let d = local - p;
            let dd = dot(d, d);
            let dir = d / sqrt(max(dd, 1e-8));
            seen += max(dot(facing, dir), 0.0) * max(dot(n, -dir), 0.0) * tile / (3.14159 * (dd + tile * 0.6));
        }
    }
    // (Never more than all of it.)
    let gain = 0.9 + 1.2 * g.bloom.w;
    let metal = max(in.pbr.x, 0.0);
    let matte = screen_average() * seen / (1.0 + seen) * gain * in.color * (1.0 - metal);
    // And the screen mirrored in it: where the view, bounced off the surface, meets the screen,
    // softened by the surface's roughness and stronger seen edge-on. This is what lights a
    // black keyboard from a low camera as the lid comes down.
    let v = normalize((g.inv_model * vec4<f32>(g.cam_pos.xyz - in.world, 0.0)).xyz);
    let ndv = max(dot(n, v), 0.0);
    let r = reflect(-v, n);
    let centre = vec3<f32>(0.0, 0.0, 0.022);
    let cq = centre.yz - g.lid.zw;
    let p0 = vec3<f32>(0.0, cq.x * c - cq.y * s + g.lid.z, cq.x * s + cq.y * c + g.lid.w) + vec3<f32>(0.0, g.lid_slide.xy);
    let along = dot(r, facing);
    var mirrored = 0.0;
    if (along < -1e-3) {
        let t = dot(p0 - local, facing) / along;
        if (t > 0.0) {
            let h = local + r * t - vec3<f32>(0.0, g.lid_slide.xy);
            let hq = h.yz - g.lid.zw;
            let on_lid = vec2<f32>(h.x, hq.x * c + hq.y * s + g.lid.z);
            let outside = length(max(abs(on_lid) - (g.phone.xy - vec2<f32>(0.047)), vec2<f32>(0.0)));
            let soft = 0.02 + in.pbr.y * (t * 0.9 + 0.05);
            mirrored = (1.0 - smoothstep(0.0, soft, outside)) * (1.0 - 0.6 * in.pbr.y);
        }
    }
    let f0 = mix(vec3<f32>(0.04), in.color, metal);
    let fres = f0 + (vec3<f32>(1.0) - f0) * pow(1.0 - ndv, 5.0);
    // (Least with the lid at rest, where the keys already mirror the studio over them: in full
    // there, it greyed a black keyboard that should stay black.)
    let down = 0.18 + 0.82 * smoothstep(0.0, 0.45, 1.0 - g.lid_slide.z);
    return matte + screen_average() * mirrored * fres * gain * down;
}

// Measured Pro lens centres relative to the bounds of the three covers, in mm.
// Resolve the closest barrel per fragment, including across the large plateau triangles.
fn barrel_offset(xy: vec2<f32>) -> vec2<f32> {
    let side = xy - vec2<f32>(-9.08, 0.09);
    let pair = xy - select(vec2<f32>(8.98, -9.62), vec2<f32>(9.08, 9.62), xy.y > 0.0);
    return select(pair, side, dot(side, side) < dot(pair, pair));
}

// Flat AR-coated sapphire. The display and its surround share the same
// reflection so a black app joins the mask without a visible screen rectangle.
fn sapphire(near: vec3<f32>, ndv: f32, rough: f32) -> vec3<f32> {
    let edge = pow(1.0 - saturate(ndv), 4.0);
    let env = env_lod_tinted(near, env_lod(rough), 0.04);
    let reflected = env * (0.005 + 0.32 * edge) * vec3<f32>(0.90, 0.97, 1.0);
    return reflected / (vec3<f32>(1.0) + reflected / (0.014 + 0.22 * edge));
}

// The Duo's glossy cover and its black surround share a single sheet of
// glass. Roll bright studio strips off smoothly as the leaf swings past.
fn duo_cover_glass(near: vec3<f32>, ndv: f32) -> vec3<f32> {
    let edge = pow(1.0 - saturate(ndv), 4.0);
    let room = env_lod_tinted(near, env_lod(0.055), 0.14);
    let spec = room * vec3<f32>(0.94, 0.98, 1.0) * (0.006 + 0.19 * edge);
    return spec / (vec3<f32>(1.0) + spec / (0.028 + 0.14 * edge));
}

// What an anti-reflective cover glass adds over a camera: a small clear mirror of the studio,
// rising at a glancing angle, rolled off so that a softbox square on leaves the glass black.
fn camera_cover(near: vec3<f32>, ndv: f32) -> vec3<f32> {
    let edge = pow(1.0 - saturate(ndv), 5.0);
    let mirror = env_lod_tinted(near, env_lod(0.04), 0.15) * (0.0045 + 0.5 * edge) * vec3<f32>(0.94, 0.97, 1.0);
    return mirror / (vec3<f32>(1.0) + mirror / (0.0055 + 0.3 * edge));
}

// A camera looked down into, `p` across its opening (a unit disc) and `ray` how far the view,
// bent by the cover, moves over that disc for each unit of depth. In from the rim: the module's
// face, a black gap, a ribbed cone running down to the front element, the element (`glass` its
// radius), and the iris behind it. `tx`, `ty` and `n` are the disc's axes.
fn camera_stack(p: vec2<f32>, ray: vec2<f32>, glass: f32, coat: vec3<f32>, tx: vec3<f32>, ty: vec3<f32>, n: vec3<f32>, v: vec3<f32>, aa: f32) -> vec3<f32> {
    let mouth = mix(glass, 1.0, 0.62);
    let gap = mix(glass, 1.0, 0.72);
    let face = length(p - ray * 0.03);
    var c = vec3<f32>(0.0042) * env_lod_tinted(n, ENV_LEVELS, 0.1);
    c *= smoothstep(gap - aa, gap + aa, face) * (1.0 - smoothstep(0.97 - aa, 0.97 + aa, face));
    // The cone: where the view meets it, found by stepping to the depth at that radius.
    let foot = 0.30;
    var q = p - ray * 0.12;
    for (var i = 0; i < 4; i++) {
        let down = clamp((mouth - length(q)) / max(mouth - glass, 1e-3), 0.0, 1.0);
        q = p - ray * mix(0.05, foot, down);
    }
    let rad = length(q);
    let out = (tx * q.x + ty * q.y) / max(rad, 1e-4);
    let down = clamp((mouth - rad) / max(mouth - glass, 1e-3), 0.0, 1.0);
    let ribs = 1.0 - smoothstep(0.012, 0.045, aa);
    let turn = cos(rad * 150.0) * ribs;
    let wall = normalize(n * 0.80 - out * (0.60 + 0.22 * turn));
    let lit = env_lod_tinted(wall, ENV_LEVELS, 0.1) * 0.0055
        + env_lod_tinted(reflect(-v, wall), env_lod(0.42), 0.0) * vec3<f32>(0.011, 0.011, 0.014);
    let cone = lit / (vec3<f32>(1.0) + lit / 0.05) * mix(1.0, 0.5, down) * (1.0 + 0.14 * turn);
    let on_cone = smoothstep(glass + 0.012 - aa, glass + 0.012 + aa, rad) * (1.0 - smoothstep(mouth - aa, mouth + aa, rad));
    c += cone * on_cone;
    // The front element, a dome at the cone's foot, and the elements behind it. Each mirrors the
    // studio in its own curve and its own coating's colour, so they slide apart as it turns.
    let e = (p - ray * foot) / glass;
    let er = length(e);
    let ea = aa / glass;
    let slope = tx * e.x + ty * e.y;
    let first = env_lod_tinted(reflect(-v, normalize(n + slope * 0.62)), env_lod(0.05), 0.0);
    let e2 = (p - ray * (foot + 0.16)) / glass;
    let second = env_lod_tinted(reflect(-v, normalize(n - (tx * e2.x + ty * e2.y) * 0.85)), env_lod(0.075), 0.0);
    let e3 = (p - ray * (foot + 0.34)) / glass;
    let third = env_lod_tinted(reflect(-v, normalize(n + (tx * e3.x + ty * e3.y) * 1.7)), env_lod(0.05), 0.0);
    // Light held in the coating: deepest toward the edge, where it's looked through at a slant.
    let held = coat * env_lod_tinted(n, ENV_LEVELS, 0.1) * (0.006 + 0.050 * er * er);
    let warm = vec3<f32>(coat.r * 1.5 + 0.12, coat.g * 0.8, coat.b * 0.75);
    let cool = vec3<f32>(coat.r * 0.35, coat.g * 1.2 + 0.10, coat.b * 1.1);
    var glassy = held + first * coat * 0.030 + second * cool * 0.016;
    // The iris, well down, and the last element's small bright return inside it.
    let iris = 1.0 - smoothstep(0.40 - ea, 0.40 + ea, length(e3));
    let blades = smoothstep(0.40, 0.44, length(e3)) * (1.0 - smoothstep(0.50, 0.56, length(e3)));
    glassy *= 1.0 - 0.82 * iris;
    glassy *= 1.0 - 0.45 * blades;
    glassy += third * warm * 0.030 * iris;
    glassy = glassy / (vec3<f32>(1.0) + glassy / 0.22);
    // A fine bright line where the dome's edge is held.
    let held_edge = smoothstep(0.90, 0.965, er) * (1.0 - smoothstep(0.985 - ea, 0.985 + ea, er));
    glassy += lit * 1.8 * held_edge;
    let on_glass = 1.0 - smoothstep(1.0 - ea, 1.0 + ea, er);
    return mix(c, glassy, on_glass);
}

fn phone_color(in: VOut) -> vec3<f32> {
    let n = normalize(in.normal);
    var pro_display = false;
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
    // A perforated strip (a display's vent): `uv.x` below -1.5 is minus (2 + the hole column),
    // `uv.y` the place across the row, both in hole pitches. How finely the pixel resolves them:
    let fwidth_uv = fwidth(in.uv);
    let perf_step = length(fwidth_uv);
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
    } else if (in.material > 5.25 && in.material < 5.5) {
        // An Android phone's camera glass and what's under it: 5.3 a camera, 5.35 a periscope's
        // window, 5.4 the plain black glass round them, 5.45 the flash. All but the flash share
        // one unbroken reflection.
        let determinant = uv_dx.x * uv_dy.y - uv_dx.y * uv_dy.x;
        let handedness = select(-1.0, 1.0, determinant >= 0.0);
        let tx = normalize((world_dx * uv_dy.y - world_dy * uv_dx.y) * handedness);
        let ty = normalize((world_dy * uv_dx.x - world_dx * uv_dy.x) * handedness);
        // Bent toward straight down on its way through the cover.
        let bent = vec2<f32>(dot(v, tx), dot(v, ty)) / 1.5;
        let ray = bent / sqrt(max(1.0 - dot(bent, bent), 0.2));
        let size = max(length(g.model[1].xyz) * max(g.phone.x, g.phone.y), 1e-4);
        let at = (in.world - g.model[3].xyz) / size;
        let b = dot(at, r);
        let near = normalize(at + r * (sqrt(max(b * b - dot(at, at) + 4.0, 0.0)) - b));
        if (in.material > 5.425) {
            // The flash: a ribbed diffuser over an emitter in four parts, seen as soft petals.
            let rad = length(in.uv);
            let deep = in.uv - ray * 0.25;
            let petals = deep.x * deep.y / max(dot(deep, deep), 0.02);
            let ribs = cos(rad * 88.0) * (1.0 - smoothstep(0.02, 0.07, optic_aa));
            let well = exp(-dot(deep, deep) * 5.0);
            let tone = (0.80 + 0.12 * petals * exp(-dot(deep, deep) * 1.6) + 0.035 * ribs - 0.10 * smoothstep(0.80, 1.0, rad));
            let body = mix(vec3<f32>(0.95, 0.95, 0.93), in.color, 0.35 + 0.65 * well) * tone;
            let f_flash = fresnel(ndv, 0.04);
            c = body * (env_lod_tinted(n, ENV_LEVELS, 0.6) * 1.0 + vec3<f32>(0.08)) * (1.0 - f_flash) + env_lod_tinted(near, env_lod(0.10), 0.3) * f_flash;
        } else {
            c = vec3<f32>(0.0012, 0.0012, 0.0014);
            if (in.material < 5.325) {
                c += camera_stack(in.uv, ray, in.pbr.x, in.color, tx, ty, n, v, optic_aa);
            } else if (in.material < 5.375) {
                // The periscope's window: a rounded frame, then the dark box behind it with the
                // telephoto's own element down in it, more of it seen from one side.
                let k = vec2<f32>(0.76, 1.0);
                let box_at = abs(in.uv - ray * 0.05) - k + vec2<f32>(0.19);
                let frame = length(max(box_at, vec2<f32>(0.0))) + min(max(box_at.x, box_at.y), 0.0) - 0.19;
                let in_at = abs(in.uv - ray * 0.16) - k * 0.76 + vec2<f32>(0.10);
                let hole = length(max(in_at, vec2<f32>(0.0))) + min(max(in_at.x, in_at.y), 0.0) - 0.10;
                let room_light = env_lod_tinted(n, ENV_LEVELS, 0.1);
                let on_frame = 1.0 - smoothstep(-0.03 - optic_aa, -0.03 + optic_aa, frame);
                let in_hole = 1.0 - smoothstep(-optic_aa, optic_aa, hole);
                c += vec3<f32>(0.0050) * room_light * on_frame * (1.0 - in_hole);
                // A chamfer round the opening catches the light on the side facing it.
                let lip = (1.0 - smoothstep(0.0, 0.03 + optic_aa, abs(hole)));
                let toward = normalize(n - (tx * in.uv.x + ty * in.uv.y) * 0.9);
                c += env_lod_tinted(reflect(-v, toward), env_lod(0.3), 0.0) * vec3<f32>(0.010) * lip;
                let inside = camera_stack((in.uv - ray * 0.16) / 0.86, ray, 0.60, in.color, tx, ty, n, v, optic_aa);
                c += inside * in_hole * 0.5;
            }
            c += camera_cover(near, ndv);
        }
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
        // (A lens whose coating tint sums under 1 reflects that much less in its cover: the
        // Duo's black glass, which a pale backdrop otherwise lifts to grey.)
        // (The full amount keeps its own line: folded into one expression, the other phones'
        // lenses changed by a rounding step.)
        let cover_share = in.color.r + in.color.g + in.color.b;
        if (cover_share >= 1.0) {
            c = interior * (1.0 - cover_f) + cover / (vec3<f32>(1.0) + cover / 0.035);
        } else {
            c = interior * (1.0 - cover_f) + cover / (vec3<f32>(1.0) + cover / (0.035 * cover_share));
        }
    } else if (in.material > 2.5) {
        // A loaded model's part: its own colour, metalness and roughness. Metals tint their
        // reflections and have no diffuse; rough surfaces get a wider, dimmer highlight.
        let metal = clamp(in.pbr.x, 0.0, 1.0);
        let base_rough = clamp(in.pbr.y, 0.04, 1.0);
        let rough = sqrt(clamp(base_rough * base_rough + spec_aa, 0.0016, 1.0));
        let f0 = mix(vec3<f32>(0.04), in.color, metal);
        // Rough surfaces see less of the grazing-angle boost (split-sum approximation).
        let f = f0 + (max(vec3<f32>(1.0 - rough), f0) - f0) * pow(1.0 - ndv, 5.0);
        // (A laptop's or a display's aluminium keeps a quarter of the backdrop's wash: all of it
        // turned the big flat back of a display near-white on a light backdrop.)
        // (A phone from Apple's own model keeps hardly any: with it, Space Black went grey on a
        // light backdrop, where Matte's stays near black.)
        let measured_phone = g.laptop_hinge.w < -0.5;
        let tint_k = select(select(select(1.0, PHONE_WASH, measured_phone), 0.25, g.laptop_hinge.z > 0.5 || g.laptop_hinge.w > 0.5), 0.02, g.stage.x > 0.5);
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
        // Ultra 4 bead-blasted titanium. The broad lobe softens the strip
        // reflection while a finer, filtered grain stays fixed to the metal.
        if (abs(in.material - 3.15) < 0.005) {
            let satin = env_lod_tinted(normalize(near + n * 0.47), env_lod(max(0.54, rough)), 0.16);
            // Rotate the noise lattice off the case axes so the broad flat
            // surfaces don't resolve rows of grains in a macro shot.
            let cells = grain_cell - dot(grain_cell, vec3<f32>(2.0 / 3.0));
            let fleck = grain_noise(cells * 1.18) - 0.5;
            let amount = 1.0 - smoothstep(0.6, 1.8, grain_step);
            let key = env_lod_tinted(near, env_lod(rough), 0.20) * f;
            let base = env_lod_tinted(n, ENV_LEVELS, 0.20) * in.color * (1.0 - metal);
            c = ((base + key) * 0.86 + satin * in.color * 0.29) * (1.0 + 0.25 * fleck * amount);
        }
        // Light scattered through the moulded walls of the Ocean Band. UV.y
        // carries the local transmission weight, high at the thin tube rims.
        if (abs(in.material - 3.4) < 0.005) {
            let rim = pow(1.0 - min(ndv, 1.0), 2.0);
            let thin = in.uv.y;
            let wrap = env_lod_tinted(-n, ENV_LEVELS, 0.18);
            let scatter = mix(irradiance(n), wrap, 0.38) * sqrt(in.color);
            let sheen = env_lod_tinted(near, env_lod(rough), 0.10);
            // The satin skin reflects a narrow light along the rolls. Keep
            // the transmitted lobe broad and strongest at the bore mouths.
            let key = 0.62 + 0.44 * ndl;
            let body = env_lod_tinted(n, ENV_LEVELS, 0.18) * in.color;
            c = body * key + scatter * (0.14 + 0.43 * thin) + sheen * (0.055 + 0.17 * rim);
        }
        // A material a third past its kind is an iPhone Pro finish: blasted, anodised aluminium
        // or etched glass, whose colour is its reflectance. These read off fits to Apple's own
        // model under a studio set, in place of the lighting above: how bright the silver
        // finish is by where a face points and what it mirrors, a darker finish that much of it
        // through the set's film curve, plus the faint clear sheen the black finish shows.
        let backlit = abs(fract(in.material) - 0.3) < 0.05;
        if (backlit) {
            let q_light = normalize(mix(r, n, 0.35));
            let q_dark = normalize(mix(r, n, 0.2));
            var light = pro_metal_light(q_light, r);
            var dark = pro_metal_dark(q_dark, r);
            var floor_k = 0.0022;
            // (The glass is lighter toward the top of the device, whichever way it's held.)
            var lift = vec2<f32>(1.0);
            if (in.material > 5.5) {
                let axis = g.model[1].xyz;
                let up = dot(in.world - g.model[3].xyz, axis) / max(dot(axis, axis), 1e-6);
                let u = clamp(0.675 + 1.875 * up, -1.3, 1.3);
                light = pro_glass_light(q_light, r);
                dark = pro_glass_dark(q_dark, r);
                lift = vec2<f32>(1.0 + 0.14 * u, 1.0 + 0.1 * u);
                floor_k = 0.00153;
            }
            if (metal > 0.5) {
                // Black glass (the LiDAR window): only what it mirrors. A rough one (a camera's
                // cover on Apple's model) mirrors the studio blurred, and less of it.
                let blur = select(0.0, in.pbr.y, in.pbr.y > 0.01);
                c = pro_tone(vec3<f32>(select(1.0, 0.66, blur > 0.0) * fresnel(ndv, 0.04) * (pro_studio_blur(r, blur) + select(pro_room(r), 0.0, blur > 0.0)))) * env_lod_tinted(l, ENV_LEVELS, 0.0) / PRO_KEY;
            } else {
                // A finish between the two takes its place between them by the set's film curve:
                // where its reflectance puts it between black's and silver's under this light.
                let x = pro_untone(min(light, 0.8));
                let low = pro_tone(vec3<f32>(floor_k * x)).x;
                var place = (pro_tone(in.color * x) - vec3<f32>(low)) / (pro_tone(vec3<f32>(x)).x - low);
                if (in.material > 5.5 && metal > 0.2) {
                    // The logo is polished into the glass: on a pale finish it holds a little
                    // more light than the etched glass round it, most facing the front light;
                    // on black a little less. A coloured finish's swings further: well above
                    // its glass facing that light, well below turned away. The darker, the more.
                    let pale = clamp(dot(place, vec3<f32>(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
                    let facing = smoothstep(0.7, 0.98, r.z);
                    place *= mix(0.3 + 0.7 * pow(pale, 1.2), 1.0 + 0.25 * (1.0 - pale) + 1.7 * pow(1.0 - pale, 3.0), facing);
                    light = min(light + 0.045 + 0.085 * facing, 1.0);
                    dark = 0.8 * dark;
                }
                c = (vec3<f32>(dark * lift.y) + place * (light * lift.x - dark * lift.y)) * env_lod_tinted(l, ENV_LEVELS, 0.0) / PRO_KEY;
            }
            // (Measured as it shows on screen: the shoulders below would take its whites, which
            // Apple's model shows at 255 facing the key, down to ~240.)
            pro_display = true;
            c = pro_unshoulder(c);
        }
        // A broad directional reflection lobe gives brushed titanium a satin sweep.
        // Other materials keep the existing isotropic shading path.
        // The measured housing and optics use UV for their local coordinates.
        let housing = measured_phone && abs(in.material - 3.1) < 0.01;
        let optics = measured_phone && abs(in.material - 4.1) < 0.15;
        let watch_grille = abs(in.material - 3.45) < 0.005;
        let grille = (measured_phone && abs(in.material - 3.2) < 0.01) || watch_grille;
        let finish_uv = select(in.uv, vec2<f32>(0.0, 1.32), housing);
        // Fabric and chain links use millimetres along and across the band.
        // Filter each repeat before it falls below the pixel footprint.
        let fabric = abs(in.material - 3.47) < 0.005;
        let chain = abs(in.material - 3.49) < 0.005;
        let surface = select(finish_uv, vec2<f32>(0.0), optics || grille || fabric || chain);
        if (fabric) {
            let thread = in.uv * vec2<f32>(10.0, 13.0);
            let over = sin(thread.x + 0.75 * sin(thread.y)) * cos(thread.y);
            let yarn = 0.36 * over + 0.18 * cos(thread.x * 2.0);
            let visible = 1.0 - smoothstep(0.10, 0.38, perf_step);
            let fuzz = grain_noise(grain_cell * 0.58) - 0.5;
            let sheen = 0.08 * pow(1.0 - min(ndv, 1.0), 2.0);
            c = (diffuse * 1.14 + irradiance(n) * (0.012 + sheen)) *
                (1.0 + yarn * visible + fuzz * 0.27 * grain_wide);
        }
        if (chain) {
            // Opposite sides of a loop catch the strip light in alternation.
            let q = in.uv * vec2<f32>(6.4, 8.5);
            let wave = q.y + 1.65 * sin(q.x);
            let link = 0.5 + 0.5 * cos(wave);
            let light = 0.5 + 0.5 * sin(wave + q.x);
            let visible = 1.0 - smoothstep(0.14, 0.48, perf_step);
            let wire = (0.27 + 0.85 * link + 1.15 * pow(light, 5.0));
            c *= mix(0.86, wire, visible);
        }
        if (surface.y < 0.0) {
            let axis = normalize(g.model[1].xyz);
            let tangent_raw = axis - n * dot(axis, n);
            let fallback = cross(n, normalize(g.model[0].xyz));
            let tangent = normalize(select(fallback, tangent_raw, dot(tangent_raw, tangent_raw) > 0.01));
            let spread = 0.18 * abs(surface.y);
            let streak = (env_lod_tinted(normalize(near + tangent * spread), env_lod(rough), spec_k)
                        + env_lod_tinted(normalize(near - tangent * spread), env_lod(rough), spec_k)) * 0.5;
            c = diffuse + mix(env_lod_tinted(near, env_lod(rough), spec_k), streak, 0.65) * f;
            let brush = sin(brush_coord * 6.2831853) * sin(brush_coord * 2.3999632);
            c *= 1.0 + brush * 0.025 * brush_filter * abs(surface.y);
        }
        // Light also falls off from the lit end of the device to the far one.
        let along = dot(in.world - g.model[3].xyz, l) / size;
        c *= 1.0 + 0.11 * clamp(along, -1.0, 1.0);
        // Blasted metal: a fine grain fixed to the surface. It fades out before its cells get
        // smaller than a pixel, so it shows in a close-up and never shimmers at a distance.
        let perforated = surface.x < -1.5;
        let grain = select(surface.y, 0.5, perforated);
        if (grain > 0.0 && grain_fine > 0.0) {
            let id = floor(grain_cell);
            let speck = hash(id.xy + id.z * vec2<f32>(37.0, 17.0)) - 0.5;
            c *= 1.0 + speck * 0.09 * grain_fine * grain;
        }
        // Grain above 1 is a coarser blast as well (the Duo's spine): soft mottling a few
        // cells wide, which still reads when the whole device is in frame.
        if (surface.y > 1.0 && !perforated && grain_wide > 0.0) {
            c *= 1.0 + (grain_noise(grain_cell / 3.5) + grain_noise(grain_cell / 1.6) - 1.0) * 0.36 * grain_wide * (surface.y - 1.0);
        }
        // Contact shadows baked into the mesh where parts meet.
        c *= 1.0 - clamp(surface.x, 0.0, 1.0);
        if (grille) {
            // Diagonal acoustic weave. Average the wires to a dark tone once
            // their pitch is smaller than a pixel, including at grazing angles.
            let weave = cos((in.uv.x + in.uv.y) * 46.0) + cos((in.uv.x - in.uv.y) * 46.0);
            let resolved = 1.0 - smoothstep(0.025, 0.085, perf_step);
            if (watch_grille) {
                let wires = cos(in.uv.x * 41.0) * cos(in.uv.y * 41.0);
                let visible = 1.0 - smoothstep(0.05, 0.105, perf_step);
                c = (vec3<f32>(0.008) + c * 0.65) * (1.0 + 0.76 * wires * visible);
            } else {
                c *= 0.32 + 0.15 * weave * resolved;
            }
        }
        if (housing) {
            // Contact shadow under the camera collars. Only the raised rear deck sees it.
            let rear = -dot(n, normalize(g.model[2].xyz));
            let gap = max(length(barrel_offset(in.uv)) - 7.25, 0.0);
            c *= 1.0 - smoothstep(0.55, 0.95, rear) * (0.39 * exp(-gap * 2.7) + 0.16 * exp(-gap * 0.55));
        }
        // Printed laptop key legends: soften peak white once strokes drop below a pixel so small
        // glyphs stay smooth at full-frame distance while remaining crisp bright white up close.
        if (g.laptop_hinge.z > 0.5 && metal < 0.05 && min(in.color.r, min(in.color.g, in.color.b)) > 0.5) {
            let far = smoothstep(2.0, 9.0, grain_step);
            c *= mix(1.0, 0.52, far);
        }
        // Round holes through the sheet, one per pitch, dark inside. Finer than a pixel they
        // become the tone they average to, so a far-off vent is an even grey and never shimmers.
        if (perforated) {
            let speaker = g.laptop_hinge.z > 0.5;
            let q = vec2<f32>(fract(-in.uv.x) - 0.5, select(in.uv.y, fract(in.uv.y), speaker) - 0.5);
            let radius = select(0.30, 0.255, speaker);
            let step_size = select(perf_step, max(fwidth_uv.x, fwidth_uv.y), speaker);
            let aa = max(0.001, step_size * select(0.6, 0.44, speaker));
            let drawn = 1.0 - smoothstep(radius - aa, radius + aa, length(q));
            var average = 0.297;
            if (speaker) {
                // At a shallow angle the rows merge before their columns do.
                // Integrate a circular bore along the compressed axis so some
                // texture survives without sparkling on the moving deck.
                let x = select(q.y, q.x, fwidth_uv.x < fwidth_uv.y);
                let chord = 2.0 * sqrt(max(radius * radius - x * x, 0.0));
                let fine = 1.0 - smoothstep(0.14, 0.63, min(fwidth_uv.x, fwidth_uv.y));
                average = mix(0.204, chord, fine);
                if (abs(in.material - 3.1) < 0.01) {
                    c *= 0.72 + 0.16 * in.uv.y / 138.0;
                }
            }
            let hole = mix(average, drawn, 1.0 - smoothstep(0.3, select(0.75, 0.82, speaker), step_size));
            c = mix(c, vec3<f32>(0.0015), hole);
        }
        // Behind glass: the flat sapphire pane over a camera reflects the studio sharply, in one
        // unbroken sweep across the ring of cover glass and the opening inside it.
        if (in.material > 5.5 && !backlit) {
            // Frosted glass: a soft substrate beneath a separate dielectric coat.
            // (An Android phone's, a fifth past its kind, is etched finer: a full coat turned its
            // black finishes mid grey.)
            let etched = abs(in.material - 6.2) < 0.05;
            let coat_f = fresnel(ndv, 0.04) * select(select(1.0, 0.34, etched), PHONE_COAT, g.laptop_hinge.w < -0.5);
            // (Etched, the coat blurs the studio to a sheen. Smoother, it showed a softbox's
            // edge as a line across the back when the device faced the light.)
            let coat_rough = sqrt(0.36 * 0.36 + spec_aa);
            c = c * (1.0 - coat_f) + env_lod_tinted(near, env_lod(coat_rough), tint_k) * coat_f;
        }
        if (in.material > 3.5 && in.material < 4.5) {
            var pane = normalize(g.model[2].xyz);
            if (dot(pane, v) < 0.0) { pane = -pane; }
            let ndp = max(dot(pane, v), 0.0);
            let fp0 = select(0.018, 0.008, measured_phone);
            let fp = fp0 + (0.96 - fp0) * pow(1.0 - ndp, 5.0);
            // The inside is lit only through the glass, so it sits darker than the open metal.
            // Taken in the same near room as the cover glass beside it, so the two join up.
            let rp = reflect(-v, pane);
            let bp = dot(at, rp);
            let near_p = normalize(at + rp * (sqrt(max(bp * bp - dot(at, at) + room * room, 0.0)) - bp));
            let cover_wash = select(1.0, 0.12, measured_phone);
            c = c * 0.54 * (1.0 - fp) + env_lod_tinted(near_p, env_lod(0.032), cover_wash) * fp;
            // Dual-stage optical AR coating reflections: a cool violet outer element sheen and a
            // deeper curved emerald-cyan caustic from the internal glass group. On measured phones
            // restrict this to the glossy curved optical elements so matte dark baffles stay jet black.
            let ar_k = select(1.0, 1.0 - smoothstep(0.08, 0.30, in.pbr.y), measured_phone);
            let inner1 = normalize(pane * 0.92 + n * 0.40);
            let inner2 = normalize(pane * 0.78 - n * 0.35);
            c += env_lod_tinted(reflect(-v, inner1), env_lod(0.09), cover_wash) * vec3<f32>(0.38, 0.48, 0.95) * (0.008 * ar_k);
            c += env_lod_tinted(reflect(-v, inner2), env_lod(0.14), cover_wash) * vec3<f32>(0.30, 0.85, 0.65) * (0.007 * ar_k);
            if (optics && in.material < 4.1) {
                // Two curved elements beneath the planar sapphire. Their opposing
                // curvatures move the coloured reflections apart as the device turns.
                let q = barrel_offset(in.uv) / 6.43;
                let rad = length(q);
                let aa = max(optic_aa / 6.43, 0.002);
                let axis_x = normalize(g.model[0].xyz);
                let axis_y = normalize(g.model[1].xyz);
                let xy = select(q, vec2<f32>(-q.y, q.x), g.phone.x > g.phone.y);
                let slope = axis_x * xy.x + axis_y * xy.y;
                let outer = reflect(-v, normalize(pane + slope * 0.84));
                let inner = reflect(-v, normalize(pane - slope * 1.35));
                let blue = env_lod_tinted(outer, env_lod(0.055), 0.0) * vec3<f32>(0.009, 0.017, 0.044);
                let green = env_lod_tinted(inner, env_lod(0.085), 0.0) * vec3<f32>(0.006, 0.028, 0.023);
                let opening = 1.0 - smoothstep(0.41 - aa, 0.49 + aa, rad);
                let sheen = blue + green;
                c += opening * sheen / (vec3<f32>(1.0) + sheen / 0.115);
                // The fine annular ridges of the black baffle fade to their mean at distance.
                let detail = 1.0 - smoothstep(0.018, 0.065, aa);
                let baffle = smoothstep(0.48, 0.56, rad) * (1.0 - smoothstep(0.86, 0.94, rad));
                c += vec3<f32>(baffle * (0.0025 + 0.002 * cos(94.25 * rad) * detail));
            } else if (optics) {
                // Fresnel diffuser above the warm flash emitter.
                let rad = length(in.uv);
                let grooves = cos(rad * 75.4) * (1.0 - smoothstep(0.03, 0.095, optic_aa));
                let emitter = 1.0 - smoothstep(0.26, 0.42, rad);
                c += vec3<f32>(1.0, 0.87, 0.61) * (0.14 + 0.22 * emitter + 0.07 * grooves)
                   * (1.0 - smoothstep(0.83, 0.98, rad)) * (0.35 + 0.65 * ndp);
            }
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
        let sapphire_pane = abs(in.material - 1.25) < 0.005;
        let watch_crystal = abs(in.material - 1.2) < 0.01 || sapphire_pane;
        let lidar = abs(in.material - 1.1) < 0.01;
        let phone_edge = g.laptop_hinge.w < -0.5 && !lidar;
        // The Duo body is drawn with the inner panel's globals. Its outer
        // glass can face the opposite way from the whole-device axis.
        let duo = g.style.z > 0.5;
        let glass_n = normalize(mix(face_n, n, select(0.35, 1.0, watch_crystal || phone_edge || duo)));
        let glass_r = reflect(-v, glass_n);
        let glass_ndv = max(dot(glass_n, v), 0.0);
        let size = max(length(g.model[1].xyz) * max(g.phone.x, g.phone.y), 1e-4);
        let at = (in.world - g.model[3].xyz) / size;
        let room = 2.0;
        let b = dot(at, glass_r);
        let near = normalize(at + glass_r * (sqrt(max(b * b - dot(at, at) + room * room, 0.0)) - b));
        let f = fresnel(glass_ndv, 0.036);
        let glass_rough = sqrt(clamp(0.035 * 0.035 + spec_aa, 0.0012, 1.0));
        // (A display's wide border sees the studio, hardly the backdrop: with all of the
        // backdrop's even wash a light backdrop pinned the whole border at one grey.)
        let display = g.laptop_hinge.w > 0.5;
        let glass_refl = env_lod_tinted(near, env_lod(glass_rough), select(1.0, 0.12, display)) * f * 0.48;
        // Rolled off softly, never clipped: a hard ceiling flattened every bright reflection
        // into one even grey band, which read as painted plastic rather than black glass.
        // Ceiling measured off Apple's own Duo model in Matte: its border sits at ~25/255 and
        // only lifts toward ~50 where the glass rolls over at the edge.
        // A phone's border (its colour's red says so) is deeper: it sits against the app, and
        // has to stay darker than a dark app's background, as Matte's iPhone border does (5-14).
        let deep = step(0.5, in.color.r);
        // A display's border measured the same way (the reference Studio Display XDR): 10 where
        // the glass sees the dim room, 50 under a light, past 100 where it turns edge-on.
        let ceiling = select(mix(0.016, 0.0042, deep), 0.2, display);
        c = vec3<f32>(select(mix(0.0035, 0.0012, deep), 0.0022, display)) + glass_refl / (vec3<f32>(1.0) + glass_refl / ceiling);
        if (duo) {
            c = vec3<f32>(0.004, 0.0045, 0.0055) + duo_cover_glass(near, glass_ndv);
        } else if (sapphire_pane) {
            c = vec3<f32>(0.0009) + sapphire(near, glass_ndv, glass_rough);
        } else if (watch_crystal || phone_edge) {
            // Keep face-on black ink deep, let the rolled edge mirror a studio strip.
            let roll = 1.0 - max(dot(face_n, n), 0.0);
            let edge = smoothstep(0.005, 0.16, roll);
            let reflected = env_lod_tinted(near, env_lod(glass_rough), 0.06) * f;
            let strength = select(0.55, 0.94, watch_crystal);
            c += strength * edge * reflected / (vec3<f32>(1.0) + reflected / 0.40);
        } else if (lidar) {
            let rad = length(in.uv);
            let window = 1.0 - smoothstep(0.78, 0.94, rad);
            let pupil = 1.0 - smoothstep(0.35 - optic_aa, 0.35 + optic_aa, rad);
            let rim = 1.0 - smoothstep(0.015, 0.045 + optic_aa, abs(rad - 0.89));
            c = vec3<f32>(0.003, 0.003, 0.005) + window * vec3<f32>(0.007, 0.006, 0.012) * (1.0 - pupil)
              + vec3<f32>(0.021 * rim) + glass_refl / (vec3<f32>(1.0) + glass_refl / 0.075);
        }
    } else {
        // Back: dark satin glass.
        let albedo = vec3<f32>(0.03, 0.032, 0.036);
        c = albedo * irradiance(n) + env_lod_at(r, env_lod(0.4)) * fresnel(ndv, 0.04) * 0.8;
    }
    // A shoulder on the brightest tones: a pale device turned square to the key light went to
    // flat white over its whole back, the camera plateau lost in it. Below 0.6 nothing changes.
    let lum = dot(c, vec3<f32>(0.2126, 0.7152, 0.0722));
    if (lum > 0.6 && !pro_display) {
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

// Intersect the reflected view ray with the opposite OLED. Work in units
// of one leaf width, with +x pointing out from the hinge on either side.
// Return reflected light and the fraction of the studio hidden by the leaf.
fn duo_bounce(in: VOut, ray: vec3<f32>, ndv: f32, d: vec2<f32>, dx: vec2<f32>, dy: vec2<f32>) -> vec4<f32> {
    let pos = vec2<f32>(in.pbr.y, in.color.x);
    let px = dpdx(pos);
    let py = dpdy(pos);
    let wx = dpdx(in.world);
    let wy = dpdy(in.world);
    let det = px.x * py.y - px.y * py.x;
    let side = sign(pos.x);
    let half_bend = g.style.w;
    // Avoid reintroducing masked content through the downsampled video.
    if (g.censor_params.x > 0.0 || abs(det) < 1e-12 || abs(in.pbr.x) < 1.0 || half_bend < 0.02) {
        return vec4<f32>(0.0);
    }
    // This same basis also works in portrait and in the mirrored floor pass.
    let across = normalize((wx * py.y - wy * px.y) * sign(det));
    let up = normalize((wy * px.x - wx * py.x) * sign(det));
    let outward = side * dot(ray, across);
    let co = 2.0 * half_bend * half_bend - 1.0; // cosine of the opening angle
    let si = sqrt(max(0.0, 1.0 - co * co));
    let facing = ndv * co - outward * si;
    if (facing <= 0.0) { return vec4<f32>(0.0); }
    let gap = in.color.z;
    let t = (abs(pos.x) * si + gap * (1.0 + co)) / facing;
    let along = (abs(pos.x) + t * outward) * co + (t * ndv - gap) * si;
    let hit = vec2<f32>(-side * along, pos.y + t * dot(ray, up) * in.color.y);
    let border = min(min(along, 1.0 - along), 1.0 - abs(hit.y));
    if (border <= 0.0) { return vec4<f32>(0.0); }

    // Extrapolate the recording's affine UV map across the unfolded sheet.
    // This includes the current crop, scroll and any in-progress rotation.
    let delta = hit - pos;
    let uv = d + (dx * dot(delta, vec2<f32>(py.y, -py.x)) + dy * dot(delta, vec2<f32>(-px.y, px.x))) / det;
    var asleep = saturate(g.style.y + g.bg_params.w * smoothstep(-0.88, 0.06, hit.x));
    if (g.bg_params.w > 1.5) {
        let dark = select(0.0, hinge_shade(-hit.x, g.bg_params.w - 2.0).y, hit.x < 0.0);
        asleep = 1.0 - (1.0 - saturate(g.style.y)) * (1.0 - dark);
    }
    let coverage = smoothstep(0.0, 0.07, border) * smoothstep(1.0, 1.6, abs(in.pbr.x))
        * smoothstep(0.02, 0.35, facing) * smoothstep(0.02, 0.28, half_bend);
    if (asleep >= 1.0) { return vec4<f32>(0.0, 0.0, 0.0, coverage); }
    // small_tex is already in display orientation. Spread the reflection
    // with travel distance so tiny moving text doesn't sparkle in the glass.
    let radius = 0.004 + 0.008 * min(t, 1.0);
    let offset = radius * vec2<f32>(1.0 / max(g.bg_params.z, 0.1), 1.0);
    var light = textureSampleLevel(small_tex, video_samp, uv, 0.0).rgb * 0.36;
    for (var i = 0; i < 4; i++) {
        let corner = vec2<f32>(f32(i & 1), f32(i >> 1)) * 2.0 - 1.0;
        light += textureSampleLevel(small_tex, video_samp, uv + offset * corner, 0.0).rgb * 0.16;
    }
    return vec4<f32>(light * (1.0 - asleep) * coverage, coverage);
}

// The hinge's shade on a foldable's screen, `x` of the way from the hinge (0) to the free edge
// (1), with `reach` of it come in: how soft the picture is there, and how dark.
fn hinge_shade(x: f32, reach: f32) -> vec2<f32> {
    // The black is an edge shadow, as in Apple's film: it comes in late and lets go early,
    // leaving most of the half lit and blurred.
    let edge = reach * reach * sqrt(reach);
    return vec2<f32>(smoothstep(1.0 - 1.55 * reach, 1.5 - 1.2 * reach, x), smoothstep(1.0 - 0.55 * edge, 1.35 - 0.35 * edge, x));
}

fn screen_color(in: VOut) -> vec3<f32> {
    // Remap through optional screen chrome content viewport (default 0,0,1,1 = identity).
    let content_uv = (in.uv - g.chrome_rect.xy) / max(g.chrome_rect.zw, vec2<f32>(1e-4));
    let inside_content = content_uv.x >= 0.0 && content_uv.x <= 1.0 && content_uv.y >= 0.0 && content_uv.y <= 1.0;
    let d = (content_uv - 0.5) * g.screen_uv.xy + 0.5 + g.screen_uv.zw;
    // Derivatives must stay in uniform control flow for WGSL.
    let dx = dpdx(d);
    let dy = dpdy(d);
    let v_uv = video_uv(d);
    let v_dx = dpdx(v_uv);
    let v_dy = dpdy(v_uv);
    let aa_screen = length(fwidth(d * vec2<f32>(g.bg_params.z, 1.0)));
    let tex_size = vec2<f32>(textureDimensions(video_tex));
    let footprint = max(length(v_dx * tex_size), length(v_dy * tex_size));
    var c = vec3<f32>(0.0);
    if (footprint < 1.0 && g.screen_fx.x > 0.001) {
        // Close-up magnification: smooth edge-tightening reconstruction + 5-tap output-scale
        // perceptual Contrast-Adaptive Sharpening (CAS), strictly clamped to [mn, mx] so UI text
        // and icons stay crisp on tap-zooms and macro shots with zero haloing or pixelation.
        let sharpen = clamp(g.screen_fx.x, 0.0, 1.0);
        let mag = smoothstep(1.0, 0.55, footprint);
        let strength = sharpen * mag;
        let inv_tex = 1.0 / max(tex_size, vec2<f32>(1.0));
        // Gentle sub-texel ramp tightening keeps diagonal 3D edges smooth while removing soft
        // bilinear haze on magnified UI typography.
        let tp = v_uv * tex_size - 0.5;
        let ti = floor(tp);
        let tf = fract(tp);
        let band = mix(1.0, max(footprint * 1.55, 0.44), strength);
        let tf_lin = clamp((tf - 0.5) / band + 0.5, vec2<f32>(0.0), vec2<f32>(1.0));
        let tf_s = mix(tf_lin, tf_lin * tf_lin * (3.0 - 2.0 * tf_lin), 0.35 * strength);
        let uv_c = clamp((ti + tf_s + 0.5) * inv_tex, vec2<f32>(0.0), vec2<f32>(1.0));
        // Sample the 5-tap CAS cross at output-pixel scale (capped within one source texel).
        let px_step = clamp(vec2<f32>(length(v_dx), length(v_dy)) * 1.15, inv_tex * 0.35, inv_tex * 0.85);
        let e = textureSampleLevel(video_tex, video_samp, uv_c, 0.0).rgb;
        let b = textureSampleLevel(video_tex, video_samp, clamp(uv_c + vec2<f32>(0.0, -px_step.y), vec2<f32>(0.0), vec2<f32>(1.0)), 0.0).rgb;
        let d_t = textureSampleLevel(video_tex, video_samp, clamp(uv_c + vec2<f32>(-px_step.x, 0.0), vec2<f32>(0.0), vec2<f32>(1.0)), 0.0).rgb;
        let f = textureSampleLevel(video_tex, video_samp, clamp(uv_c + vec2<f32>(px_step.x, 0.0), vec2<f32>(0.0), vec2<f32>(1.0)), 0.0).rgb;
        let h = textureSampleLevel(video_tex, video_samp, clamp(uv_c + vec2<f32>(0.0, px_step.y), vec2<f32>(0.0), vec2<f32>(1.0)), 0.0).rgb;
        let eg = to_srgb(max(e, vec3<f32>(0.0)));
        let bg = to_srgb(max(b, vec3<f32>(0.0)));
        let dg = to_srgb(max(d_t, vec3<f32>(0.0)));
        let fg = to_srgb(max(f, vec3<f32>(0.0)));
        let hg = to_srgb(max(h, vec3<f32>(0.0)));
        let mn = min(eg, min(min(bg, hg), min(dg, fg)));
        let mx = max(eg, max(max(bg, hg), max(dg, fg)));
        let amp = sqrt(clamp(min(mn, 1.0 - mx) / max(mx, vec3<f32>(1e-5)), vec3<f32>(0.0), vec3<f32>(1.0)));
        let peak = -0.21 * strength;
        let w = amp * peak;
        let sharp_s = clamp((eg + w * (bg + dg + fg + hg)) / max(1.0 + 4.0 * w, vec3<f32>(1e-4)), mn, mx);
        c = to_linear(sharp_s);
    } else {
        // The video has no mipmaps, so when the screen is drawn smaller than the video (most
        // exports) plain bilinear sampling skips texels and fine text shimmers. Average a 3x3 grid
        // across this pixel's footprint instead (a box filter).
        for (var j = 0; j < 3; j++) {
            for (var i = 0; i < 3; i++) {
                let o = vec2<f32>(f32(i), f32(j)) / 3.0 - 1.0 / 3.0;
                c += textureSampleLevel(video_tex, video_samp, video_uv(d + dx * o.x + dy * o.y), 0.0).rgb;
            }
        }
        c /= 9.0;
    }
    // Duo inner glass carries physical distance in bend and leaf half-widths.
    // The soft edge stays on the swinging leaf even as the recording rotates.
    let second = smoothstep(-0.88, 0.06, in.pbr.y);
    var sleep = clamp(g.style.y + g.bg_params.w * second, 0.0, 1.0);
    var reach = select(0.0, 0.028 * smoothstep(0.04, 0.72, sleep), sleep > 0.004 && sleep < 0.996);
    if (g.bg_params.w > 1.5) {
        // The shade follows the hinge: sharp and lit beside it, soft and then black further out.
        // On the inner display it's the turning half's; the other half only softens at the fold.
        let shade_in = g.bg_params.w - 2.0;
        let x = select(in.pbr.y, -in.pbr.y, g.style.z > 0.5);
        var shade = hinge_shade(max(x, 0.0), shade_in);
        if (x < 0.0) { shade = vec2<f32>(0.0); }
        sleep = 1.0 - (1.0 - saturate(g.style.y)) * (1.0 - shade.y);
        reach = select(0.0, 0.09 * shade.x, sleep < 0.996);
    }
    // Going to sleep, and waking, the picture goes soft before it goes dark: a disc of samples,
    // most of the weight at its middle. Spread wide, samples of the picture itself show as so
    // many faint copies of it (a weave, over a grid of small things), so as the disc widens
    // they're taken from the picture averaged small instead (`small_tex`, for these screens),
    // where each is already an area of it.
    if (reach > 0.0 || (g.bg_params.w < 1.5 && sleep > 0.004 && sleep < 0.996)) {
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
    if (inside_content) {
        c = censor_layer(d, c);
        c = touch_layer(d, c, aa_screen);
        c = pointer_layer(d, c, aa_screen);
        c = highlight_layer(d, c, aa_screen);
    } else {
        c = vec3<f32>(0.0);
    }
    if (g.screen_fx.y > 0.5) {
        let ch = textureSampleLevel(chrome_tex, video_samp, in.uv, 0.0);
        if (ch.a > 1e-4) {
            let ch_lin = to_linear(clamp(ch.rgb / ch.a, vec3<f32>(0.0), vec3<f32>(1.0)));
            c = mix(c, ch_lin, ch.a);
        }
    }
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
    let inner_pane = g.style.z > 0.5;
    let crease = g.style.w;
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
    // A folding display seen from well off its face (a leaf mid-swing) gives less light the
    // further round it turns: the leaf darkens as it goes, as it would in a room.
    if (abs(g.style.z) > 0.5) {
        c *= mix(0.22, 1.0, smoothstep(0.05, 0.8, max(dot(n, v), 0.0)));
    }
    // Only the flexible strip turns sharply. Occlusion spreads out from
    // the valley as the leaves approach one another. Use the actual surface
    // normals for the moving highlight, softened in the crease.
    let distance_to_hinge = abs(in.pbr.x);
    let bend = (1.0 - smoothstep(0.45, 1.15, distance_to_hinge)) * crease;
    if (crease > 0.0) {
        let width = 0.70 + 1.35 * crease;
        let valley = exp(-distance_to_hinge * distance_to_hinge / (width * width));
        let grazing = 1.0 - clamp(dot(n, v), 0.0, 1.0);
        c *= 1.0 - valley * crease * (0.19 + 0.16 * grazing);
    }
    let rough = 0.035;
    let f0 = select(0.018, 0.013, inner_pane);
    let refl_gain = select(0.42, 0.30, inner_pane);
    let sapphire_pane = abs(in.material - 1.25) < 0.005;
    let ndv = saturate(dot(n, v));
    var spec_env: vec3<f32>;
    if (g.style.z < -0.5) {
        spec_env = duo_cover_glass(near, ndv) * mix(0.65, 1.0, sleep);
    } else if (inner_pane) {
        let bounce = duo_bounce(in, r, ndv, d, dx, dy);
        // As the leaf swings past the camera, its glass catches a narrow
        // studio highlight. Ease back to a soft finish as the phone opens.
        let swing = smoothstep(0.0, 0.65, crease) * (0.38 + 0.62 * smoothstep(0.05, 0.7, 1.0 - ndv));
        let rim = pow(1.0 - ndv, 3.0);
        let gloss = mix(0.24, 0.066, swing);
        let room_light = env_lod_tinted(near, env_lod(mix(gloss, 0.42, bend)), 0.12);
        let scatter = room_light * (0.003 + 0.09 * rim + 0.008 * bend + swing * (0.015 + 0.34 * rim));
        let limit = 0.012 + 0.065 * rim + 0.015 * bend + swing * (0.085 + 0.24 * rim);
        let studio = scatter / (vec3<f32>(1.0) + scatter / limit);
        let reflectance = 0.09 + 0.66 * (1.0 - ndv) * (1.0 - ndv);
        spec_env = studio * (1.0 - bounce.a) + bounce.rgb * reflectance;
    } else if (sapphire_pane) {
        spec_env = sapphire(near, dot(n, v), 0.035);
    } else {
        spec_env = min(env_lod_at(near, env_lod(rough)) * fresnel(max(dot(n, v), 0.0), f0) * refl_gain, vec3<f32>(glass_most)) * glass;
    }
    if (g.limb_n.x > 0.5) {
        let p_own = (g.inv_model * vec4<f32>(in.world, 1.0)).xyz;
        // A fingertip close to the glass shades it: tight and dark where it touches.
        let n_own = normalize((g.inv_model * vec4<f32>(n, 0.0)).xyz);
        let close = limb_near(p_own, n_own, 0.16);
        c *= 1.0 - 0.36 * close * close;
        // And the glass mirrors the finger in place of the room behind it.
        var seen = 0.0;
        let r_own = normalize((g.inv_model * vec4<f32>(r, 0.0)).xyz);
        let count = i32(g.limb_n.x + 0.5);
        for (var i = 0; i < 48; i++) {
            if (i >= count) { break; }
            if (g.limb_b[i].w > 99.5) { continue; }       // the palm shades the device, not these
            let h = limb_ray(p_own, r_own, i);
            seen = max(seen, (1.0 - smoothstep(-0.006, 0.006 + 0.08 * h.y + select(0.0, 0.1, inner_pane), h.x)) * limb_before(p_own, n_own, i));
        }
        spec_env = mix(spec_env, irradiance(-n) * vec3<f32>(0.62, 0.42, 0.34) * fresnel(max(dot(n, v), 0.0), f0) * refl_gain * glass, seen);
    }
    c += spec_env;
    // The foldable's sheen comes from the room reflected in its curved
    // surface. A sweep painted into video UVs would spin with the content.
    let sheen = smoothstep(0.32, 0.0, abs(in.uv.x * 0.62 - in.uv.y + 0.24)) * select(0.018, 0.0, abs(g.style.z) > 0.5);
    if (!sapphire_pane) { c += vec3<f32>(sheen * glass); }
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

// ---------- 3D desk stage & 2048x2048 directional shadow map ----------

@group(2) @binding(0) var shadow_map: texture_depth_2d;
@group(2) @binding(1) var shadow_samp: sampler_comparison;

@vertex
fn vs_shadow_device(in: VIn) -> @builtin(position) vec4<f32> {
    let lid = turn_lid(in);
    let world = g.model * vec4<f32>(lid.pos, 1.0);
    return g.light_vp * world;
}

@vertex
fn vs_shadow_stage(in: VIn) -> @builtin(position) vec4<f32> {
    // Never let the enclosing 360° room walls or emissive lamp diffuser cast shadows into the room.
    if ((in.material > 0.5 && in.material < 1.5) || (in.material > 13.5 && in.material < 14.5)) {
        return vec4<f32>(0.0, 0.0, 2.0, 1.0);
    }
    let world = g.stage_model * vec4<f32>(in.pos, 1.0);
    return g.light_vp * world;
}

// 24-tap rotated Vogel-disk hardware PCF shadow lookup (returns 0 in shadow .. 1 fully lit).
fn stage_shadow(world_pos: vec3<f32>, n: vec3<f32>, l: vec3<f32>, frag: vec2<f32>) -> f32 {
    let ndl = max(dot(n, l), 0.0);
    let biased = world_pos + n * (0.004 + 0.009 * (1.0 - ndl)) + l * 0.004;
    let lp = g.light_vp * vec4<f32>(biased, 1.0);
    let ndc = lp.xyz / max(lp.w, 1e-5);
    let uv = vec2<f32>(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5);
    let depth = ndc.z;
    // Softly fade outside the orthographic shadow frustum so distant walls stay cleanly lit.
    let edge = min(uv, vec2<f32>(1.0) - uv);
    let in_bounds = smoothstep(0.008, 0.065, min(edge.x, edge.y)) * step(0.0, depth) * step(depth, 0.999);
    let rot = fract(52.9829189 * fract(dot(frag, vec2<f32>(0.06711056, 0.00583715)))) * 6.2831853;
    // Penumbra radius in shadow-map UV (~10.5 texels on 2048 -> silky architectural softbox/window penumbra).
    let radius = 0.0050;
    // Compare each tap at the receiver's own depth. A single reference depth casts a
    // shadow from the tabletop onto itself, especially in the low golden-hour light.
    let axes = transpose(mat3x3<f32>(g.light_vp[0].xyz, g.light_vp[1].xyz, g.light_vp[2].xyz));
    let normal = vec3<f32>(dot(n, axes[0]), dot(n, axes[1]), dot(n, axes[2]));
    let scale = vec2<f32>(dot(axes[0], axes[0]), dot(axes[1], axes[1]));
    let gradient = normal.xy * dot(axes[2], axes[2]) / (scale * max(-normal.z, 0.012));
    let depth_gradient = gradient * vec2<f32>(2.0, -2.0);
    var acc = 0.0;
    for (var i = 0; i < 24; i++) {
        let r = sqrt((f32(i) + 0.5) / 24.0) * radius;
        let a = f32(i) * 2.3999632 + rot;
        let off = vec2<f32>(cos(a), sin(a)) * r;
        let suv = clamp(uv + off, vec2<f32>(0.001), vec2<f32>(0.999));
        acc += textureSampleCompareLevel(shadow_map, shadow_samp, suv, depth + dot(depth_gradient, off));
    }
    return mix(1.0, acc / 24.0, in_bounds);
}

// Filmic ACES-inspired tone curve + subtle bespoke split-tone cinema grade per 3D desk stage & mood.
fn filmic_grade(c_in: vec3<f32>, kind: u32, mood: u32) -> vec3<f32> {
    var c = max(c_in, vec3<f32>(0.0));
    let luma = dot(c, vec3<f32>(0.2126, 0.7152, 0.0722));
    let sh = 1.0 - smoothstep(0.02, 0.32, luma);
    let hi = smoothstep(0.22, 0.85, luma);
    if (mood == 1u) {
        // Daylight override: clean, airy Scandinavian daylight highlights.
        c *= mix(vec3<f32>(1.0), vec3<f32>(1.02, 1.01, 0.99), hi * 0.35);
    } else if (mood == 2u) {
        // Golden Hour override: warm Kodak Portra sunset highlights & amber midtones.
        c *= mix(vec3<f32>(1.0), vec3<f32>(1.12, 0.97, 0.83), hi * 0.60);
        c *= mix(vec3<f32>(1.0), vec3<f32>(0.98, 0.93, 0.96), sh * 0.40);
    } else if (mood == 3u) {
        // Night override: deep indigo-navy shadows + warm tungsten highlight rolloff.
        c *= mix(vec3<f32>(1.0), vec3<f32>(0.90, 0.94, 1.12), sh * 0.60);
        c *= mix(vec3<f32>(1.0), vec3<f32>(1.08, 0.98, 0.88), hi * 0.45);
    } else if (kind == 1u) {
        // Concrete: warm golden sunlit highlights, crisp cool architectural slate shadows.
        c *= mix(vec3<f32>(1.0), vec3<f32>(0.95, 0.98, 1.04), sh * 0.55);
        c *= mix(vec3<f32>(1.0), vec3<f32>(1.05, 1.01, 0.94), hi * 0.45);
    } else if (kind == 2u) {
        // Walnut: cozy cinema tungsten warmth with deep rich espresso shadow floor.
        c *= mix(vec3<f32>(1.0), vec3<f32>(1.06, 0.98, 0.90), hi * 0.45);
        c *= mix(vec3<f32>(1.0), vec3<f32>(0.96, 0.94, 0.98), sh * 0.35);
    } else if (kind == 3u) {
        // Oak: airy Scandinavian film look (creamy lifted highlights, gentle warmth).
        c *= mix(vec3<f32>(1.0), vec3<f32>(1.03, 1.01, 0.98), hi * 0.35);
    } else if (kind == 4u) {
        // Obsidian: Apple Keynote dark stage (cool crisp speculars, velvety obsidian lows).
        c *= mix(vec3<f32>(1.0), vec3<f32>(0.94, 0.97, 1.06), sh * 0.50);
        c *= mix(vec3<f32>(1.0), vec3<f32>(0.98, 1.00, 1.03), hi * 0.30);
    } else if (kind == 5u) {
        // Golden Loft: Kodak Portra-inspired warm sunset highlights & soft amber midtones.
        c *= mix(vec3<f32>(1.0), vec3<f32>(1.09, 0.98, 0.86), hi * 0.55);
        c *= mix(vec3<f32>(1.0), vec3<f32>(0.98, 0.94, 0.96), sh * 0.35);
    } else {
        // Midnight Studio: dual-tone editorial dark (deep indigo shadows, warm tungsten highlights).
        c *= mix(vec3<f32>(1.0), vec3<f32>(0.92, 0.94, 1.08), sh * 0.55);
        c *= mix(vec3<f32>(1.0), vec3<f32>(1.06, 0.99, 0.92), hi * 0.42);
    }
    // Gentle filmic shoulder curve preserving rich midtone contrast without harsh clipping.
    let a = 2.51;
    let b = 0.03;
    let d = 2.43;
    let e = 0.59;
    let f = 0.14;
    let aces = clamp((c * (a * c + b)) / (c * (d * c + e) + f), vec3<f32>(0.0), vec3<f32>(1.0));
    return mix(shoulder(c), aces, 0.52);
}

struct StageOut {
    @builtin(position) pos: vec4<f32>,
    @location(0) world: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) local: vec3<f32>,
    @location(3) uv: vec2<f32>,
    @location(4) material: f32,
};

@vertex
fn vs_stage(in: VIn) -> StageOut {
    let world = g.stage_model * vec4<f32>(in.pos, 1.0);
    var o: StageOut;
    o.pos = g.view_proj * world;
    o.world = world.xyz;
    o.normal = (g.stage_model * vec4<f32>(in.normal, 0.0)).xyz;
    o.local = in.pos;
    o.uv = in.uv;
    o.material = in.material;
    return o;
}

// Smooth 2D value noise (0..1) for procedural concrete, wood and plaster.
fn noise2(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = p - i;
    let u = f * f * (3.0 - 2.0 * f);
    let a = hash(i);
    let b = hash(i + vec2<f32>(1.0, 0.0));
    let c = hash(i + vec2<f32>(0.0, 1.0));
    let d = hash(i + vec2<f32>(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// 4-octave fractal Brownian motion (0..1).
fn fbm2(p_in: vec2<f32>) -> f32 {
    var p = p_in;
    var acc = 0.0;
    var amp = 0.5;
    let rot = mat2x2<f32>(0.80, -0.60, 0.60, 0.80);
    for (var i = 0; i < 4; i++) {
        acc += noise2(p) * amp;
        p = rot * p * 2.03 + vec2<f32>(17.3, 31.7);
        amp *= 0.5;
    }
    return acc;
}

// Ridged multi-fractal noise for crisp fractured calcite veins in honed dark stone.
fn ridged_fbm(p_in: vec2<f32>) -> f32 {
    var p = p_in;
    var acc = 0.0;
    var amp = 0.5;
    let rot = mat2x2<f32>(0.80, -0.60, 0.60, 0.80);
    for (var i = 0; i < 4; i++) {
        let r = 1.0 - abs(noise2(p) * 2.0 - 1.0);
        acc += r * r * amp;
        p = rot * p * 2.12 + vec2<f32>(9.7, 23.1);
        amp *= 0.5;
    }
    return acc;
}

// Architectural solid-timber plank wood grain: cathedral rings + crisp longitudinal fibers +
// open pores + medullary rays + micro-bevelled plank seams.
fn wood_grain(p: vec2<f32>, grain_scale: f32, footprint: f32) -> vec3<f32> {
    let plank_w = 0.68;
    let plank_id = floor(p.y / plank_w);
    let plank_v = fract(p.y / plank_w);
    let seam_d = min(plank_v, 1.0 - plank_v) * plank_w;
    let seam = smoothstep(0.0012, 0.0055, seam_d);
    let off = vec2<f32>(hash(vec2<f32>(plank_id, 3.1)) * 17.0, hash(vec2<f32>(plank_id, 7.9)) * 9.0);
    let q = (p + off) * vec2<f32>(0.42, 6.2) * grain_scale;
    // Domain-warped cathedral rings + tight latewood bands + fine longitudinal wood fibers.
    let warp = fbm2(q * vec2<f32>(0.68, 0.42)) * 3.4 + noise2(q * vec2<f32>(2.4, 1.8)) * 0.48;
    let phase = (q.y * 2.8 + warp * 3.6) * 3.1415927;
    let rings = 0.5 + 0.5 * sin(phase);
    let sharp = pow(rings, 2.2);
    let fine_rings = 0.5 + 0.5 * sin(phase * 3.2 + noise2(q * 7.5) * 1.4);
    let fibers = noise2(vec2<f32>(q.x * 7.5, q.y * 54.0));
    let vessels = smoothstep(0.68, 0.94, noise2(vec2<f32>(q.x * 16.0, q.y * 120.0)));
    let rays = noise2(vec2<f32>(q.x * 32.0, q.y * 6.0)) * 0.08;
    // Suppress subpixel pores first and retain long bands through a camera move.
    let pores = 1.0 - smoothstep(0.0008, 0.0042, footprint * grain_scale);
    let detail = 1.0 - smoothstep(0.003, 0.016, footprint * grain_scale);
    let grain = clamp(0.23 + sharp * 0.48 + (fine_rings - 0.5) * 0.16 * detail
        + ((fibers - 0.5) * 0.24 - vessels * 0.26) * pores + (rays - 0.04) * detail, 0.0, 1.0);
    let plank_tone = hash(vec2<f32>(plank_id, 13.7));
    let band = 1.0 - smoothstep(0.009, 0.045, footprint * grain_scale);
    let broad = noise2(q * vec2<f32>(1.4, 0.29));
    let tone = mix(0.42 + (broad - 0.5) * 0.21, grain, 0.33 + 0.44 * band);
    return vec3<f32>(tone, mix(0.95, seam, 0.30 + 0.70 * band), plank_tone);
}

// Coherent 3D architectural window sunbeam / gobo light projected along a raking sun ray onto both
// the desk and the studio back wall (returns 0 in shadow .. 1 in direct sunlit shaft).
// Gently breathes with time (`g.shadow.z`) like outdoor foliage shifting outside a studio window.
fn window_sunbeam(lp: vec3<f32>, kind: u32) -> f32 {
    let t = g.shadow.z;
    let sway = vec2<f32>(sin(t * 0.42) * 0.045, cos(t * 0.31) * 0.035);
    let u = lp.x * 0.78 + lp.y * 0.62 - lp.z * 0.36;
    let v = -lp.x * 0.38 + lp.y * 0.72 + lp.z * 0.52;
    if (kind == 1u) {
        // Concrete: architectural window frame with two warm sunlit panes & living dappled foliage edge.
        let dapple = (fbm2(vec2<f32>(u, v) * 1.15 + sway) - 0.5) * 0.44;
        let pane_x = smoothstep(-2.4, -1.65, u + dapple) * (1.0 - smoothstep(1.95, 2.95, u + dapple));
        let pane_y = smoothstep(-1.15, -0.35, v + dapple * 0.7) * (1.0 - smoothstep(2.6, 3.6, v + dapple * 0.7));
        let mullion = 1.0 - 0.68 * (1.0 - smoothstep(0.08, 0.34, abs(u - 0.15 + dapple * 0.4)));
        return clamp(pane_x * pane_y * mullion, 0.0, 1.0);
    }
    if (kind == 3u) {
        // Oak: crisp Scandinavian morning skylight louvers casting soft diagonal light ribbons.
        let louvers = smoothstep(0.18, 0.82, 0.5 + 0.5 * sin((v * 2.1 + u * 0.55 + sway.x * 0.5) * 3.1415927));
        let window_mask = smoothstep(-3.2, -1.5, u) * (1.0 - smoothstep(2.4, 4.2, u));
        return clamp(mix(0.35, 1.0, louvers) * window_mask, 0.0, 1.0);
    }
    if (kind == 5u) {
        // Golden Loft: dramatic low sunset Venetian blinds raking golden bands across plaster & oak.
        let lu = lp.x * 0.64 + lp.y * 0.72 - lp.z * 0.42;
        let lv = -lp.x * 0.46 + lp.y * 0.66 + lp.z * 0.58;
        let slats = smoothstep(0.28, 0.74, 0.5 + 0.5 * sin((lv * 3.4 + lu * 0.25 + sway.y * 0.35) * 3.1415927));
        let frame_x = smoothstep(-3.4, -2.0, lu) * (1.0 - smoothstep(2.2, 3.6, lu));
        let frame_y = smoothstep(-1.2, -0.2, lv) * (1.0 - smoothstep(2.8, 3.8, lv));
        let mullion = 1.0 - 0.75 * (1.0 - smoothstep(0.06, 0.22, abs(lu + 0.25)));
        return clamp(slats * frame_x * frame_y * mullion, 0.0, 1.0);
    }
    return 0.0;
}

@fragment
fn fs_stage(in: StageOut) -> @location(0) vec4<f32> { return stage_color(in); }

fn stage_color(in: StageOut) -> vec4<f32> {
    let kind = u32(g.stage.x + 0.5);
    let mood = u32(g.stage.z + 0.5); // 0 = Auto, 1 = Daylight, 2 = GoldenHour, 3 = Night
    var n = normalize(in.normal);
    let v = normalize(g.cam_pos.xyz - in.world);
    let l = normalize(g.light_dir.xyz);
    let h = normalize(l + v);
    let lp = in.local;
    let wall_z = g.stage.y;
    let dark_theme = (kind == 2u || kind == 4u || kind == 6u);
    let has_lamp = g.desk_lamp.w > 0.0;

    // Anti-aliasing fade for fine procedural micro-detail so distant pixels never shimmer.
    let fw = length(fwidth(lp.xz));
    let fw_xy = length(fwidth(lp.xy));
    let fine_aa = 1.0 - smoothstep(0.012, 0.055, fw);
    let micro_aa = 1.0 - smoothstep(0.002, 0.011, fw);
    let cup = g.contacts[2].bounds;
    let cup_radius = length(lp.xz - cup.xy) / max(cup.z, 0.001);
    let wall_aa = 1.0 - smoothstep(0.015, 0.065, fw_xy);

    // STAGE_LAMP_GLOW (14.0): warm HDR tungsten bulb diffuser inside the architectural desk lamp.
    // Returns HDR radiance directly so the multi-mip Bloom pipeline gives it an organic optical halo.
    if (in.material > 13.5 && in.material < 14.5) {
        var glow_gain = select(1.85, 3.40, dark_theme || kind == 5u);
        if (mood == 1u) { glow_gain = 1.25; }
        else if (mood == 2u) { glow_gain = 3.00; }
        else if (mood == 3u) { glow_gain = 4.00; }
        let warm = vec3<f32>(1.00, 0.74, 0.40) * glow_gain * (0.61 + 0.39 * abs(dot(n, v)));
        return vec4<f32>(warm, 1.0);
    }

    var albedo = vec3<f32>(0.25);
    var metal = 0.0;
    var rough = 0.55;
    var f0 = 0.04;
    var bump = vec2<f32>(0.0);
    var wall_bump_x = 0.0;
    var wall_ao_mul = 1.0;
    var sss_col = vec3<f32>(0.0);

    if (in.material > 23.5) {
        // Touch ID sensor glass.
        albedo = select(vec3<f32>(0.63, 0.64, 0.65), vec3<f32>(0.018, 0.020, 0.024), dark_theme);
        rough = 0.22;
    } else if (in.material > 22.5) {
        // Black gasket around each key and the inside of the USB-C socket.
        albedo = select(vec3<f32>(0.095), vec3<f32>(0.003), dark_theme);
        rough = 0.85;
        f0 = 0.008;
    } else if (in.material > 21.5) {
        // Silver anodised aluminium exposed between the black keys.
        albedo = select(vec3<f32>(0.49, 0.51, 0.54), vec3<f32>(0.72, 0.75, 0.80), dark_theme);
        rough = 0.43;
        metal = 0.38;
    } else if (in.material > 20.5) {
        albedo = select(vec3<f32>(0.065), vec3<f32>(0.64), dark_theme);
        rough = 0.68;
    } else if (in.material > 19.5) {
        albedo = mix(vec3<f32>(0.052, 0.026, 0.010), vec3<f32>(0.06, 0.092, 0.022), smoothstep(0.46, 1.38, lp.y));
        rough = 0.78;
    } else if (in.material > 18.5) {
        // STAGE_SHELF (19.0): floating architectural timber or honed slate wall shelf.
        let w = wood_grain(lp.xz * 1.4, 1.1, fw);
        if (kind == 3u) {
            albedo = mix(vec3<f32>(0.32, 0.23, 0.145), vec3<f32>(0.50, 0.39, 0.27), w.x);
            rough = 0.52;
        } else if (kind == 4u || kind == 6u) {
            albedo = vec3<f32>(0.018, 0.019, 0.023);
            rough = 0.44;
        } else {
            albedo = mix(vec3<f32>(0.032, 0.016, 0.008), vec3<f32>(0.095, 0.048, 0.022), w.x);
            rough = 0.46;
        }
        f0 = 0.038;
    } else if (in.material > 17.5) {
        // STAGE_ART (18.0): curated gallery Bauhaus / Kinfolk architectural print on textured cotton paper.
        let u = in.uv;
        let paper = (noise2(u * 90.0) - 0.5) * 0.03 * wall_aa;
        var bg_col = vec3<f32>(0.76, 0.73, 0.67);
        var arch_col = vec3<f32>(0.42, 0.22, 0.14);
        var orb_col = vec3<f32>(0.11, 0.115, 0.125);
        var accent_col = vec3<f32>(0.64, 0.56, 0.44);
        if (kind == 2u) {
            bg_col = vec3<f32>(0.64, 0.58, 0.50);
            arch_col = vec3<f32>(0.24, 0.12, 0.07);
            orb_col = vec3<f32>(0.06, 0.055, 0.05);
            accent_col = vec3<f32>(0.48, 0.35, 0.22);
        } else if (kind == 4u || kind == 6u) {
            bg_col = vec3<f32>(0.09, 0.095, 0.11);
            arch_col = vec3<f32>(0.22, 0.20, 0.18);
            orb_col = vec3<f32>(0.62, 0.48, 0.30);
            accent_col = vec3<f32>(0.15, 0.17, 0.22);
        } else if (kind == 5u) {
            bg_col = vec3<f32>(0.80, 0.74, 0.65);
            arch_col = vec3<f32>(0.54, 0.24, 0.13);
            orb_col = vec3<f32>(0.18, 0.13, 0.10);
            accent_col = vec3<f32>(0.72, 0.54, 0.34);
        }
        // Minimalist geometric architectural arch + offset horizon circle + line composition
        let arch_top = length(vec2<f32>(u.x - 0.48, max(0.0, u.y - 0.52) * 1.36)) - 0.24;
        let in_arch = 1.0 - smoothstep(-0.008, 0.008, max(0.14 - u.y, arch_top));
        let in_block = step(0.14, u.x) * step(u.x, 0.86) * step(0.12, u.y) * step(u.y, 0.24);
        let in_orb = 1.0 - smoothstep(0.105, 0.115, length((u - vec2<f32>(0.66, 0.73)) * vec2<f32>(1.0, 1.28)));
        var col = bg_col;
        col = mix(col, accent_col, in_block * 0.75);
        col = mix(col, arch_col, in_arch);
        col = mix(col, orb_col, in_orb);
        // Horizontal layers of ink for the oak and loft prints, a single eclipse for the dark rooms.
        if (kind == 3u || kind == 5u) {
            let sun = 1.0 - smoothstep(0.194, 0.204, length((u - vec2<f32>(0.60, 0.61)) * vec2<f32>(1.0, 1.36)));
            let far = 1.0 - smoothstep(0.0, 0.009, u.y - 0.40 - 0.14 * sin(u.x * 4.6 + 1.2));
            let near = 1.0 - smoothstep(0.0, 0.009, u.y - 0.21 - 0.12 * sin(u.x * 4.4 - 2.1));
            let hills = select(vec3<f32>(0.085, 0.14, 0.12), vec3<f32>(0.20, 0.083, 0.047), kind == 5u);
            col = mix(mix(mix(bg_col, arch_col, sun), accent_col, far), hills, near);
        } else if (kind == 4u || kind == 6u) {
            let r = length((u - vec2<f32>(0.5, 0.56)) * vec2<f32>(1.0, 1.36));
            col = mix(bg_col, vec3<f32>(0.022, 0.025, 0.03), 1.0 - smoothstep(0.31, 0.32, r));
            col = mix(col, orb_col, 1.0 - smoothstep(0.005, 0.012, abs(r - 0.32)));
            col = mix(col, accent_col, 1.0 - smoothstep(0.25, 0.26, u.y));
        }
        albedo = col + paper;
        rough = 0.88;
        f0 = 0.025;
    } else if (in.material > 16.5) {
        // STAGE_FOLIAGE (17.0): sculpted botanical leaves with midrib vein, lateral veins & backlit SSS.
        let across = abs(in.uv.x - 0.5) * 2.0; // 0 at midrib .. 1 at blade margin
        let along = in.uv.y;
        let midrib = exp(-across * across * 340.0) * (1.0 - 0.65 * along);
        let veins = pow(0.5 + 0.5 * sin((along * 11.0 - across * 4.2) * 3.1415927), 5.0) * (1.0 - across) * 0.35;
        let var_tone = noise2(lp.xz * 3.5 + lp.y * 2.7) * 0.20;
        let dark_leaf = vec3<f32>(0.008, 0.032, 0.013);
        let mid_leaf = vec3<f32>(0.038, 0.11, 0.039);
        let vein_col = vec3<f32>(0.095, 0.165, 0.062);
        var col = mix(dark_leaf, mid_leaf, clamp(along * 0.55 + (1.0 - across) * 0.35 + var_tone, 0.0, 1.0));
        col = mix(col, vein_col, clamp(midrib * 0.45 + veins, 0.0, 0.7));
        albedo = col;
        rough = 0.34 + across * 0.10;
        f0 = 0.042;
        sss_col = vec3<f32>(0.085, 0.20, 0.042);
    } else if (in.material > 15.5) {
        // STAGE_PLANTER (16.0): matte architectural ribbed stoneware planter (terracotta or volcanic charcoal).
        let speckle = smoothstep(0.82, 0.96, noise2(lp.xy * 55.0 + lp.z * 38.0)) * fine_aa;
        if (dark_theme) {
            albedo = vec3<f32>(0.036, 0.037, 0.041) * (1.0 - speckle * 0.22);
            rough = 0.62;
        } else if (kind == 5u) {
            albedo = vec3<f32>(0.36, 0.175, 0.105) * (1.0 - speckle * 0.18); // warm kiln terracotta
            rough = 0.72;
        } else {
            albedo = vec3<f32>(0.46, 0.43, 0.38) * (1.0 - speckle * 0.20); // warm travertine stoneware
            rough = 0.68;
        }
        f0 = 0.035;
    } else if (in.material > 14.5) {
        // STAGE_BRASS (15.0): brushed architectural satin brass knuckles, collar & accents.
        let brush = (noise2(lp.xy * 180.0 + lp.z * 120.0) - 0.5) * 0.06 * fine_aa;
        albedo = vec3<f32>(0.76, 0.58, 0.29) * (1.0 + brush);
        metal = 0.86;
        rough = 0.24;
        f0 = 0.06;
    } else if (in.material > 12.5) {
        // STAGE_LAMP_SHADE (13.0): spun-metal architectural lamp shade & base.
        if (kind == 3u) {
            albedo = vec3<f32>(0.68, 0.66, 0.62); // matte Scandinavian chalk-cream metal
            metal = 0.15;
            rough = 0.36;
        } else if (kind == 5u) {
            albedo = vec3<f32>(0.18, 0.11, 0.065); // deep espresso-bronze architectural metal
            metal = 0.55;
            rough = 0.30;
        } else {
            albedo = vec3<f32>(0.022, 0.023, 0.026); // satin architectural obsidian black metal
            metal = 0.38;
            rough = 0.30;
        }
        f0 = 0.05;
    } else if (in.material > 11.5) {
        // STAGE_PAGES (12.0): stacked cream architectural paper sheets / museum mat board.
        let sheet = sin(lp.y * 520.0) * 0.5 + 0.5;
        albedo = mix(vec3<f32>(0.66, 0.63, 0.57), vec3<f32>(0.78, 0.75, 0.69), sheet * fine_aa + 0.5 * (1.0 - fine_aa));
        rough = 0.84;
        f0 = 0.025;
    } else if (in.material > 10.5) {
        // STAGE_NOTEBOOK (11.0): woven linen bookcloth (light stages) or fine matte saddle leather (dark stages).
        let leather = dark_theme || kind == 5u;
        let cloth = sin(lp.x * 360.0) * sin(lp.z * 360.0) * 0.085;
        let pebble = (noise2(lp.xz * 96.0) - 0.5) * 0.21;
        let weave = select(cloth, pebble, leather) * micro_aa + (noise2(lp.xz * 43.0) - 0.5) * 0.08 * fine_aa;
        if (kind == 1u) {
            albedo = vec3<f32>(0.16, 0.175, 0.195) * (1.0 + weave); // architectural slate-navy linen
            rough = 0.82;
        } else if (kind == 2u || kind == 5u) {
            albedo = vec3<f32>(0.13, 0.062, 0.030) * (1.0 + weave); // warm saddle-brown leather
            rough = 0.62;
        } else if (kind == 3u) {
            albedo = vec3<f32>(0.42, 0.40, 0.36) * (1.0 + weave); // natural oat linen bookcloth
            rough = 0.86;
        } else {
            albedo = vec3<f32>(0.024, 0.025, 0.030) * (1.0 + weave); // obsidian charcoal leather
            rough = 0.60;
        }
        f0 = 0.035;
    } else if (in.material > 9.5) {
        // STAGE_CABLE (10.0): woven braided power cord threading through the Studio Display or MagSafe stand.
        let braid = sin((lp.y + lp.z) * 260.0 + lp.x * 160.0) * 0.14 * fine_aa;
        albedo = select(vec3<f32>(0.24, 0.245, 0.255), vec3<f32>(0.028, 0.029, 0.032), dark_theme) * (1.0 + braid);
        rough = 0.78;
        f0 = 0.03;
    } else if (in.material > 8.5) {
        // STAGE_COASTER (9.0): tactile natural cork (light/walnut/loft) or dark honed stone (obsidian/midnight).
        let cork = fbm2(lp.xz * 26.0);
        let speck = noise2(lp.xz * 72.0);
        if (kind == 4u || kind == 6u) {
            albedo = mix(vec3<f32>(0.018, 0.019, 0.022), vec3<f32>(0.034, 0.036, 0.042), cork);
            rough = 0.56;
        } else {
            albedo = mix(vec3<f32>(0.22, 0.14, 0.075), vec3<f32>(0.36, 0.24, 0.135), cork * 0.7 + speck * 0.3);
            rough = 0.86;
        }
        albedo *= mix(0.44, 1.0, smoothstep(0.61, 0.81, cup_radius));
        f0 = 0.03;
    } else if (in.material > 7.5) {
        // STAGE_COFFEE (8.0): rich glossy espresso with subtle golden crema meniscus ring.
        let swirl = fbm2(lp.xz * 24.0);
        let rim = smoothstep(0.55, 0.66, cup_radius + (swirl - 0.5) * 0.11);
        let bubbles = noise2(lp.xz * 185.0);
        let crema = clamp(rim * (0.78 + (bubbles - 0.5) * micro_aa) + smoothstep(0.48, 0.88, swirl) * 0.15, 0.0, 1.0);
        albedo = mix(vec3<f32>(0.019, 0.006, 0.002), vec3<f32>(0.235, 0.095, 0.028), crema);
        rough = mix(0.09, 0.41, crema);
        f0 = 0.028;
    } else if (in.material > 6.5) {
        // STAGE_CERAMIC (7.0): artisanal matte stoneware ceramic with subtle mineral speckle.
        let speckle = smoothstep(0.84, 0.96, noise2(lp.xy * 160.0 + lp.z * 105.0)) * fine_aa;
        if (dark_theme) {
            albedo = vec3<f32>(0.045, 0.044, 0.046) * (1.0 - speckle * 0.25);
            rough = 0.42;
        } else {
            albedo = vec3<f32>(0.68, 0.65, 0.60) * (1.0 - speckle * 0.18);
            rough = 0.46;
        }
        // The polished lip catches the key light above a satin body.
        rough -= 0.20 * max(0.0, n.y);
        albedo *= mix(0.64, 1.0, smoothstep(0.65, 0.72, cup_radius));
        f0 = 0.045;
    } else if (in.material > 5.5) {
        // STAGE_TRACKPAD (6.0): satin-frosted Apple Magic Trackpad glass surface.
        albedo = select(vec3<f32>(0.76, 0.765, 0.78), vec3<f32>(0.016, 0.017, 0.021), dark_theme);
        rough = 0.39;
        f0 = 0.035;
    } else if (in.material > 4.5) {
        // STAGE_KEYCAP (5.0): precision low-profile scissor-switch keycap with subtle laser-etched legend.
        let cap_base = select(vec3<f32>(0.78, 0.785, 0.795), vec3<f32>(0.023, 0.025, 0.030), dark_theme);
        if (in.uv.x < 0.0) {
            // Tapered side skirt
            albedo = cap_base * 0.56;
        } else {
            // Soft perimeter shading under the printed legends.
            var col = cap_base;
            if (in.uv.x <= 1.2) {
                let d_edge = min(min(in.uv.x, 1.0 - in.uv.x), min(in.uv.y, 1.0 - in.uv.y));
                let rim = smoothstep(0.0, 0.14, d_edge);
                col *= mix(0.88, 1.0, rim);
            }
            albedo = col;
        }
        rough = select(0.46, 0.58, dark_theme);
        f0 = select(0.035, 0.021, dark_theme);
    } else if (in.material > 3.5) {
        // STAGE_METAL (4.0): crisp neutral bead-blasted anodized aluminium (keyboard, trackpad, MagSafe stand).
        let grain = (noise2(lp.xz * 180.0 + lp.y * 90.0) - 0.5) * 0.05 * fine_aa;
        if (dark_theme) {
            albedo = vec3<f32>(0.115, 0.118, 0.125) * (1.0 + grain);
            metal = 0.62;
            rough = 0.34;
        } else {
            albedo = vec3<f32>(0.62, 0.625, 0.635) * (1.0 + grain);
            metal = 0.68;
            rough = 0.28;
        }
        f0 = 0.05;
    } else if (in.material > 2.5) {
        // STAGE_TRIM (3.0): under-desk apron, gallery frame rails, keywell deck & rubber pads.
        albedo = select(vec3<f32>(0.014, 0.015, 0.017), vec3<f32>(0.032, 0.030, 0.028), kind == 1u || kind == 3u || kind == 5u);
        rough = 0.86;
        f0 = 0.022;
    } else if (in.material > 1.5) {
        // STAGE_MAT (2.0): tactile bevelled desk mat (charcoal wool-felt on Walnut, black stitched leather on Obsidian/Midnight).
        let weave_a = noise2(lp.xz * 78.0);
        let weave_b = noise2(lp.xz * 195.0 + vec2<f32>(4.2, 9.1));
        let grain = (weave_a - 0.5) * 0.6 * fine_aa + (weave_b - 0.5) * 0.4 * micro_aa;
        if (kind == 4u || kind == 6u) {
            albedo = vec3<f32>(0.012, 0.0125, 0.014) * (1.0 + grain * 0.24);
            rough = 0.60 + grain * 0.08;
            f0 = 0.045;
        } else {
            albedo = vec3<f32>(0.030, 0.031, 0.034) * (1.0 + grain * 0.30);
            rough = 0.88;
            f0 = 0.025;
        }
        if (n.y > 0.7) {
            let edge_d = sd_round_rect(lp.xz - vec2<f32>(0.0, 0.16), in.uv, 0.075);
            let stitch_band = 1.0 - smoothstep(0.002, 0.006, abs(edge_d + 0.035));
            let dash = smoothstep(0.35, 0.65, sin((lp.x + lp.z) * 140.0) * 0.5 + 0.5);
            albedo = mix(albedo, albedo * 1.45 + vec3<f32>(0.009), stitch_band * dash * 0.65 * fine_aa);
            if (kind != 2u) {
                let leather = vec2<f32>(weave_a - 0.5, weave_b - 0.5);
                n = normalize(n + vec3<f32>(leather.x, 0.0, leather.y) * 0.068 * micro_aa);
            }
        }
    } else if (in.material > 0.5) {
        // STAGE_WALL (1.0): bespoke architectural studio wall per desk stage, wrapping seamlessly
        // across all 4 walls and ceiling of the 360-degree room.
        let wp = select(select(lp.xy, lp.zy, abs(n.x) > 0.5), lp.xz, abs(n.y) > 0.5);
        let plaster = (fbm2(wp * 0.85) - 0.5) * 0.11 + (noise2(wp * 6.5) - 0.5) * 0.035 * wall_aa;
        let grad_u = clamp((wp.x * 0.14 - wp.y * 0.16) * 0.5 + 0.5, 0.0, 1.0);
        let spot = exp(-dot((wp - vec2<f32>(-0.2, 1.45)) * vec2<f32>(0.18, 0.22), (wp - vec2<f32>(-0.2, 1.45)) * vec2<f32>(0.18, 0.22)));
        if (kind == 1u) {
            // Concrete stage: Tadao Ando board-formed concrete wall with subtle panel seams & tie-rod dimples.
            let c_wall = mix(vec3<f32>(0.215, 0.213, 0.208), vec3<f32>(0.135, 0.134, 0.132), grad_u);
            let panel_x = abs(fract(wp.x / 2.2 + 0.5) - 0.5) * 2.2;
            let panel_y = abs(fract((wp.y + 0.2) / 1.45) - 0.5) * 1.45;
            let seam = smoothstep(0.003, 0.012, min(panel_x, panel_y));
            let tie_p = vec2<f32>(fract(wp.x / 1.1 + 0.5) - 0.5, fract((wp.y + 0.2) / 1.45 + 0.5) - 0.5) * vec2<f32>(1.1, 1.45);
            let tie = smoothstep(0.018, 0.032, length(tie_p));
            albedo = c_wall * (0.90 + 0.22 * spot + plaster) * mix(0.76, 1.0, seam) * mix(0.68, 1.0, tie);
            rough = 0.86;
        } else if (kind == 2u) {
            // Walnut stage: vertical architectural acoustic walnut wood slats over matte black felt backing!
            let pitch = 0.145;
            let cell = fract(wp.x / pitch);
            let slat_id = floor(wp.x / pitch);
            let is_slat = smoothstep(0.24, 0.30, cell) * (1.0 - smoothstep(0.92, 0.98, cell));
            let slat_edge = (smoothstep(0.24, 0.33, cell) - smoothstep(0.89, 0.98, cell));
            let slat_grain = wood_grain(vec2<f32>(wp.y * 0.7, wp.x * 0.4 + slat_id * 1.3), 1.15, fw_xy);
            let slat_col = mix(vec3<f32>(0.034, 0.017, 0.009), vec3<f32>(0.098, 0.050, 0.023), slat_grain.x) * (0.86 + 0.24 * slat_grain.z);
            let felt_col = vec3<f32>(0.012, 0.009, 0.008);
            albedo = mix(felt_col, slat_col, is_slat);
            let lamp = exp(-dot((wp - vec2<f32>(0.0, 1.25)) * vec2<f32>(0.24, 0.26), (wp - vec2<f32>(0.0, 1.25)) * vec2<f32>(0.24, 0.26)));
            albedo *= 0.48 + 0.78 * lamp;
            albedo += vec3<f32>(0.012, 0.006, 0.003) * lamp * is_slat;
            wall_bump_x = (smoothstep(0.24, 0.34, cell) - smoothstep(0.88, 0.98, cell) - 0.5) * 0.55 * wall_aa;
            wall_ao_mul = mix(0.45, 1.0, slat_edge);
            rough = mix(0.95, 0.50, is_slat);
        } else if (kind == 3u) {
            // Oak stage: airy Scandinavian Venetian plaster wall with crisp minimalist daylight.
            albedo = mix(vec3<f32>(0.68, 0.665, 0.64), vec3<f32>(0.50, 0.49, 0.475), grad_u);
            albedo *= 0.92 + 0.14 * spot + plaster * 0.55;
            rough = 0.88;
        } else if (kind == 4u) {
            // Obsidian stage: dark architectural fluted slate wall panels with keynote spotlight cone.
            let pitch = 0.16;
            let cell = fract(wp.x / pitch);
            let flute = sin(cell * 3.1415927);
            let cone = exp(-dot((wp - vec2<f32>(0.0, 1.55)) * vec2<f32>(0.20, 0.20), (wp - vec2<f32>(0.0, 1.55)) * vec2<f32>(0.20, 0.20)));
            albedo = mix(vec3<f32>(0.011, 0.012, 0.015), vec3<f32>(0.028, 0.030, 0.037), flute * 0.65 + cone * 0.55);
            albedo += vec3<f32>(0.012, 0.015, 0.022) * cone;
            wall_bump_x = cos(cell * 3.1415927) * 0.32 * wall_aa;
            wall_ao_mul = mix(0.65, 1.0, flute);
            rough = 0.72;
        } else if (kind == 5u) {
            // Golden Loft: warm sun-baked Venetian terracotta-cream limewash plaster wall.
            let trowel = fbm2(wp * 1.35) * 0.16 + (noise2(wp * 8.5) - 0.5) * 0.04 * wall_aa;
            let base_p = mix(vec3<f32>(0.44, 0.34, 0.255), vec3<f32>(0.28, 0.205, 0.155), grad_u);
            // Subtle architectural shadow-line reveal wainscoting band at y ≈ 0.85
            let dado = smoothstep(0.008, 0.024, abs(wp.y - 0.85));
            albedo = base_p * (0.86 + trowel + 0.18 * spot) * mix(0.74, 1.0, dado);
            rough = 0.84;
        } else {
            // Midnight Studio (6u): dark charcoal-slate acoustic ribs ready for dual amber/indigo bias lighting.
            let pitch = 0.135;
            let cell = fract(wp.x / pitch);
            let is_rib = smoothstep(0.22, 0.28, cell) * (1.0 - smoothstep(0.90, 0.96, cell));
            let rib_col = vec3<f32>(0.024, 0.025, 0.032) * (0.88 + 0.20 * fbm2(wp * 2.2));
            let backing = vec3<f32>(0.006, 0.0065, 0.009);
            albedo = mix(backing, rib_col, is_rib);
            wall_bump_x = (smoothstep(0.22, 0.32, cell) - smoothstep(0.86, 0.96, cell) - 0.5) * 0.50 * wall_aa;
            wall_ao_mul = mix(0.45, 1.0, is_rib);
            rough = mix(0.95, 0.54, is_rib);
        }
        let near_back_wall = 1.0 - smoothstep(0.1, 0.6, abs(lp.z - wall_z));
        let cove = mix(1.0, smoothstep(0.0, 0.42, max(lp.y, 0.0)), near_back_wall);
        albedo *= mix(0.55, 1.0, cove) * wall_ao_mul;
        f0 = 0.028;
    } else {
        // STAGE_DESK (0.0): architectural tabletop slab.
        let p2 = lp.xz + vec2<f32>(0.0, lp.y * 0.35);
        if (kind == 1u) {
            // Raw architectural troweled concrete: multi-scale mineral mottling + quartz grain + air pits.
            let macro_n = fbm2(p2 * 0.62);
            let mid_n = fbm2(p2 * 2.7 + vec2<f32>(5.4, 2.1));
            let micro_n = noise2(p2 * 22.0);
            let sand_n = noise2(p2 * 74.0 + vec2<f32>(3.1, 8.7));
            let pits_raw = noise2(p2 * 56.0 + vec2<f32>(11.2, 7.8));
            let pits = smoothstep(0.86, 0.95, pits_raw) * fine_aa;
            let tone = macro_n * 0.46 + mid_n * 0.34 + micro_n * 0.13 + sand_n * 0.07;
            let c_dark = vec3<f32>(0.185, 0.182, 0.177);
            let c_light = vec3<f32>(0.305, 0.299, 0.290);
            albedo = mix(c_dark, c_light, clamp(tone, 0.0, 1.0));
            albedo *= 1.0 - pits * 0.26;
            rough = clamp(0.68 + (1.0 - macro_n) * 0.18 + pits * 0.14, 0.62, 0.92);
            f0 = 0.034;
            let eps = 0.014;
            let bx = fbm2((p2 + vec2<f32>(eps, 0.0)) * 2.7 + vec2<f32>(5.4, 2.1)) - mid_n;
            let bz = fbm2((p2 + vec2<f32>(0.0, eps)) * 2.7 + vec2<f32>(5.4, 2.1)) - mid_n;
            bump = vec2<f32>(bx, bz) * 0.22 * fine_aa;
        } else if (kind == 2u) {
            // Dark oiled American walnut planks with crisp plank seams & silky open-pore sheen.
            let w = wood_grain(p2, 1.12, fw);
            let dark_wood = vec3<f32>(0.022, 0.010, 0.0045);
            let mid_wood = vec3<f32>(0.086, 0.042, 0.018);
            let warm_wood = vec3<f32>(0.125, 0.062, 0.026);
            var col = mix(dark_wood, mid_wood, w.x);
            col = mix(col, warm_wood, w.z * 0.26);
            albedo = col * mix(0.46, 1.0, w.y);
            rough = clamp(0.36 + (1.0 - w.x) * 0.22 + (1.0 - w.y) * 0.28, 0.32, 0.78);
            f0 = 0.044;
            let eps = 0.007;
            let w_dx = wood_grain(p2 + vec2<f32>(eps, 0.0), 1.12, fw);
            let w_dz = wood_grain(p2 + vec2<f32>(0.0, eps), 1.12, fw);
            bump = vec2<f32>((w_dx.x - w.x) * 0.28, (w_dz.x - w.x) * 0.28 + (w_dz.y - w.y) * 0.65) * fine_aa;
        } else if (kind == 3u) {
            // Pale Scandinavian natural white oak planks with crisp grain, pores & subtle plank seams.
            let w = wood_grain(p2, 1.18, fw);
            let grain_dark = vec3<f32>(0.27, 0.192, 0.118);
            let grain_light = vec3<f32>(0.50, 0.398, 0.278);
            var col = mix(grain_dark, grain_light, w.x);
            col *= 0.91 + 0.14 * w.z;
            albedo = col * mix(0.64, 1.0, w.y);
            rough = clamp(0.48 + (1.0 - w.x) * 0.20 + (1.0 - w.y) * 0.22, 0.42, 0.80);
            f0 = 0.036;
            let eps = 0.007;
            let w_dx = wood_grain(p2 + vec2<f32>(eps, 0.0), 1.18, fw);
            let w_dz = wood_grain(p2 + vec2<f32>(0.0, eps), 1.18, fw);
            bump = vec2<f32>((w_dx.x - w.x) * 0.24, (w_dz.x - w.x) * 0.24 + (w_dz.y - w.y) * 0.55) * fine_aa;
        } else if (kind == 4u) {
            // Honed Nero Marquina / dark obsidian basalt stone with crisp fractured calcite veins!
            let warp = vec2<f32>(fbm2(p2 * 0.9 + vec2<f32>(2.1, 5.3)), fbm2(p2 * 0.9 + vec2<f32>(8.4, 1.7)));
            let r1 = ridged_fbm(p2 * 0.72 + warp * 1.15);
            let r2 = ridged_fbm(p2 * 1.95 - warp * 0.85 + vec2<f32>(4.2, 6.9));
            let vein_major = smoothstep(0.76, 0.92, r1);
            let vein_fine = smoothstep(0.82, 0.96, r2) * 0.55;
            let veins = clamp(vein_major + vein_fine, 0.0, 1.0);
            let stone_cloud = fbm2(p2 * 1.25);
            let micro = noise2(p2 * 38.0);
            let base = mix(vec3<f32>(0.010, 0.011, 0.013), vec3<f32>(0.022, 0.023, 0.028), stone_cloud);
            albedo = base + vec3<f32>(0.095, 0.092, 0.098) * veins * 0.78 + (micro - 0.5) * 0.004 * fine_aa;
            rough = clamp(0.42 + (1.0 - stone_cloud) * 0.14 - veins * 0.14, 0.26, 0.64);
            f0 = 0.042;
            let eps = 0.010;
            let bx = ridged_fbm((p2 + vec2<f32>(eps, 0.0)) * 0.72 + warp * 1.15) - r1;
            let bz = ridged_fbm((p2 + vec2<f32>(0.0, eps)) * 0.72 + warp * 1.15) - r1;
            bump = vec2<f32>(bx, bz) * 0.22 * fine_aa;
        } else if (kind == 5u) {
            // Golden Loft: warm honey-cognac smoked European oak planks with rich oil-rubbed sheen.
            let w = wood_grain(p2, 1.10, fw);
            let grain_dark = vec3<f32>(0.075, 0.036, 0.014);
            let grain_mid = vec3<f32>(0.22, 0.122, 0.052);
            let grain_hi = vec3<f32>(0.30, 0.178, 0.078);
            var col = mix(grain_dark, grain_mid, w.x);
            col = mix(col, grain_hi, w.z * 0.32);
            albedo = col * mix(0.52, 1.0, w.y);
            rough = clamp(0.38 + (1.0 - w.x) * 0.18 + (1.0 - w.y) * 0.24, 0.34, 0.74);
            f0 = 0.044;
            let eps = 0.007;
            let w_dx = wood_grain(p2 + vec2<f32>(eps, 0.0), 1.10, fw);
            let w_dz = wood_grain(p2 + vec2<f32>(0.0, eps), 1.10, fw);
            bump = vec2<f32>((w_dx.x - w.x) * 0.26, (w_dz.x - w.x) * 0.26 + (w_dz.y - w.y) * 0.60) * fine_aa;
        } else {
            // Midnight Studio (6u): dark architectural matte charcoal-linoleum / micro-textured slate desk.
            let m_broad = fbm2(p2 * 1.4);
            let m_fine = noise2(p2 * 48.0);
            let brush = sin(p2.x * 160.0 + m_broad * 3.0) * 0.0025 * fine_aa;
            albedo = mix(vec3<f32>(0.012, 0.013, 0.017), vec3<f32>(0.022, 0.024, 0.031), m_broad) + (m_fine - 0.5) * 0.004 * fine_aa + brush;
            rough = clamp(0.46 + (1.0 - m_broad) * 0.16, 0.40, 0.68);
            f0 = 0.040;
            let eps = 0.012;
            let bx = fbm2((p2 + vec2<f32>(eps, 0.0)) * 1.4) - m_broad;
            let bz = fbm2((p2 + vec2<f32>(0.0, eps)) * 1.4) - m_broad;
            bump = vec2<f32>(bx, bz) * 0.12 * fine_aa;
        }
        let wall_ao = smoothstep(0.0, 0.68, lp.z - wall_z);
        albedo *= mix(0.64, 1.0, wall_ao);
    }

    // Apply micro-surface normal perturbation on horizontal desk top & fluted/slatted walls.
    if (in.material < 0.5 && n.y > 0.7) {
        n = normalize(n + vec3<f32>(-bump.x, 0.0, -bump.y));
    } else if (in.material > 0.5 && in.material < 1.5 && abs(wall_bump_x) > 1e-4) {
        n = normalize(n + vec3<f32>(wall_bump_x, 0.0, 0.0));
    }

    let ndv = max(dot(n, v), 0.0);
    let ndl = max(dot(n, l), 0.0);
    let ndh = max(dot(n, h), 0.0);
    let r = reflect(-v, n);

    // Full PBR metallic/dielectric response + studio IBL (decoupled from hidden 2D backdrop tint!).
    var irr = env_lod_tinted(n, ENV_LEVELS, 0.02);
    if (in.material > 0.5 && in.material < 1.5) {
        // Lift studio wall ambient smoothly across all 4 walls so orbiting 180° behind the device
        // has even, natural room bounce with no dark lower-hemisphere IBL band.
        let room_fill = env_lod_tinted(normalize(vec3<f32>(n.x * 0.35, 0.85, n.z * 0.35)), ENV_LEVELS, 0.02);
        irr = mix(irr, room_fill, 0.48);
    }
    let f0_col = mix(vec3<f32>(f0), albedo, metal);
    let fres = f0_col + (max(vec3<f32>(1.0 - rough), f0_col) - f0_col) * pow(1.0 - ndv, 5.0);
    let spec_scale = mix(0.31, 0.94, metal);
    let spec_raw = env_lod_tinted(r, env_lod(rough), 0.02) * fres * spec_scale;
    let spec_cap = mix(0.22, 0.90, metal);
    let spec_env = spec_raw / (vec3<f32>(1.0) + spec_raw / spec_cap);
    let spec_pow = mix(88.0, 6.0, rough * rough);
    let spec_key = pow(ndh, spec_pow) * (spec_pow + 2.0) * 0.014 * f0_col * ndl;

    // Coherent architectural window sunbeam + real 2048x2048 PCF cast shadows, modulated by `mood`!
    let sun_kind = select(select(select(kind, 3u, mood == 1u), 5u, mood == 2u), 0u, mood == 3u);
    let sun = window_sunbeam(lp, sun_kind);
    let is_golden_sun = (mood == 2u) || (mood == 0u && kind == 5u);
    let is_day_sun = (mood == 1u) || (mood == 0u && (kind == 1u || kind == 3u));
    let sun_dir = select(normalize(vec3<f32>(-0.55, 0.62, 0.56)), normalize(vec3<f32>(-0.66, 0.48, 0.58)), is_golden_sun);
    let shadow_l = select(l, sun_dir, is_golden_sun || is_day_sun);
    let pcf = stage_shadow(in.world, n, shadow_l, in.pos.xy);
    let sun_ndl = max(dot(n, sun_dir), 0.0);
    var key_col = select(vec3<f32>(1.04, 1.00, 0.95), vec3<f32>(0.94, 0.97, 1.05), kind == 4u || kind == 6u);
    if (kind == 2u) { key_col = vec3<f32>(1.14, 0.94, 0.74); }
    if (kind == 5u) { key_col = vec3<f32>(1.18, 0.92, 0.66); }
    var irr_gain = 0.76;
    var key_gain = 0.46;
    if (mood == 1u) {
        key_col = vec3<f32>(1.06, 1.04, 1.00);
        irr_gain = 1.06;
        key_gain = 0.52;
    } else if (mood == 2u) {
        key_col = vec3<f32>(1.24, 0.90, 0.58);
        irr_gain = 0.68;
        key_gain = 0.44;
    } else if (mood == 3u) {
        key_col = vec3<f32>(0.82, 0.88, 1.08);
        irr_gain = 0.34;
        key_gain = 0.32;
    }
    // Real cast shadows modulate the directional key & window sunbeam cleanly, leaving ambient IBL soft.
    let key_vis = mix(0.14, 1.0, pcf);
    var direct = key_col * ndl * key_gain * key_vis;
    if (sun_kind == 1u) {
        // Golden-hour architectural window sunbeam across concrete wall & tabletop, shadowed by real 3D geometry!
        direct += vec3<f32>(1.32, 1.10, 0.84) * sun * (0.30 + 0.48 * sun_ndl) * mix(0.14, 1.0, pcf);
    } else if (sun_kind == 3u) {
        // Crisp sunlit Scandinavian skylight louvers, shadowed by real 3D geometry!
        direct += vec3<f32>(1.18, 1.12, 1.02) * sun * (0.22 + 0.32 * sun_ndl) * mix(0.22, 1.0, pcf);
    } else if (sun_kind == 5u) {
        // Dramatic warm sunset Venetian blinds raking golden slats across plaster & wood!
        direct += vec3<f32>(1.72, 1.04, 0.52) * sun * (0.36 + 0.58 * sun_ndl) * mix(0.12, 1.0, pcf);
    }
    var c = albedo * (1.0 - metal) * (irr * irr_gain + direct) + spec_env + key_col * spec_key * g.env.x * key_vis;

    // The window also blocks part of the ambient sky. Keep light from the desk lamp independent.
    c *= mix(0.66, 1.0, pcf);

    // Backlit subsurface translucency on sculpted botanical leaves so foliage glows warmly in sunlight.
    if (in.material > 16.5 && in.material < 17.5) {
        let back_s = pow(clamp(dot(v, -shadow_l), 0.0, 1.0), 2.2) * 0.65 + (0.28 + 0.55 * sun);
        c += sss_col * key_col * back_s * mix(0.35, 1.0, pcf) * select(0.55, 0.22, mood == 3u);
    }

    // Real practical architectural desk lamp warm spotlight casting a golden tungsten pool across
    // the left workspace, espresso cup, desk grain, and subtle specular catchlights (active when lamp on).
    if (has_lamp) {
        let lamp_local = g.desk_lamp.xyz;
        let lamp_world = (g.stage_model * vec4<f32>(lamp_local, 1.0)).xyz;
        let to_lamp = lamp_world - in.world;
        let d_lamp = length(to_lamp);
        let l_dir = to_lamp / max(d_lamp, 1e-4);
        let aim_world = normalize((g.stage_model * g.lamp_direction).xyz);
        let spot_cos = dot(-l_dir, aim_world);
        let spot_cone = smoothstep(0.56, 0.94, spot_cos);
        let lamp_range = d_lamp / g.desk_lamp.w;
        let atten = spot_cone / (0.48 + lamp_range * lamp_range * 0.34);
        let l_ndl = max(dot(n, l_dir), 0.0);
        let l_h = normalize(l_dir + v);
        let l_spec = pow(max(dot(n, l_h), 0.0), spec_pow) * (spec_pow + 2.0) * 0.015 * f0_col * l_ndl;
        var lamp_gain = select(0.65, 2.25, dark_theme || kind == 5u);
        if (mood == 1u) { lamp_gain = 0.42; }
        else if (mood == 2u) { lamp_gain = 2.40; }
        else if (mood == 3u) { lamp_gain = 3.25; }
        let lamp_col = vec3<f32>(1.00, 0.57, 0.24) * lamp_gain;
        c += (albedo * (1.0 - metal) * l_ndl * 1.05 + l_spec * 1.6) * lamp_col * atten;
    }

    // Midnight Studio or Night mood: crisp overhead monitor lightbar casting a subtle clean work-light pool on the keyboard & desk mat.
    let work_surface = in.material < 0.5 || (in.material > 1.5 && in.material < 2.5)
        || (in.material > 3.5 && in.material < 6.5) || in.material > 20.5;
    if ((kind == 6u || mood == 3u) && mood != 1u && work_surface) {
        let bar_d = length((lp.xz - vec2<f32>(g.model[3].x, 0.58)) * vec2<f32>(0.55, 0.95));
        let bar_pool = exp(-bar_d * bar_d * 1.15);
        c += albedo * (1.0 - metal) * vec3<f32>(0.78, 0.84, 1.00) * bar_pool * select(0.26, 0.20, kind != 6u);
    }

    // Subtle warm/cool architectural LED bias glow behind the display onto the back wall.
    if (in.material > 0.5 && in.material < 1.5 && ((dark_theme && mood != 1u) || mood == 3u)) {
        let dev_c = (g.model * vec4<f32>(0.0, 0.0, 0.0, 1.0)).xyz;
        let d_wall = (in.world.xy - dev_c.xy) * vec2<f32>(0.40, 0.56);
        let bias_pool = exp(-dot(d_wall, d_wall) * 1.10);
        if (kind == 6u || mood == 3u) {
            // Midnight Studio / Night mood: dual-zone pro creator wall wash (warm amber left + electric indigo center-right)
            let indigo = (in.world.xy - dev_c.xy - vec2<f32>(1.42, 0.16)) * vec2<f32>(0.44, 0.50);
            let indigo_pool = exp(-dot(indigo, indigo));
            let amber = (in.world.xy - dev_c.xy - vec2<f32>(-2.1, 0.30)) * vec2<f32>(0.55, 0.58);
            let amber_pool = exp(-dot(amber, amber));
            let boost = select(0.75, 1.65, dark_theme);
            c += vec3<f32>(0.24, 0.40, 1.00) * (albedo * 3.0 + vec3<f32>(0.085)) * indigo_pool * 0.30 * boost;
            c += vec3<f32>(1.00, 0.52, 0.16) * (albedo * 2.8 + vec3<f32>(0.080)) * amber_pool * 0.34 * boost;
        } else {
            let bias_col = select(vec3<f32>(0.95, 0.48, 0.18), vec3<f32>(0.24, 0.42, 0.88), kind == 4u);
            let bias_strength = select(0.20, 0.11, kind == 4u);
            c += bias_col * (albedo * 2.2 + vec3<f32>(0.06)) * bias_pool * bias_strength;
        }
    }

    // Physical bounce of the live device screen onto the desk, mat, keyboard, and props in front of it.
    if (work_surface) {
        let dev_c = (g.model * vec4<f32>(0.0, 0.0, 0.0, 1.0)).xyz;
        let dev_f = normalize((g.model * vec4<f32>(0.0, 0.0, 1.0, 0.0)).xyz);
        let rel = in.world - dev_c;
        let forward = dot(rel, dev_f);
        let dist2 = dot(rel, rel);
        let cone = smoothstep(-0.25, 0.95, forward) / (1.0 + dist2 * 0.42);
        let bounce_gain = select(0.18, 0.30, dark_theme || mood == 3u) + g.bloom.w * 0.28;
        c += screen_average() * (albedo * 0.80 + vec3<f32>(0.05)) * cone * bounce_gain;
    }

    // Screen-space ambient occlusion + crisp crevice contact shadows across desk, props, and device base.
    let occl = textureLoad(occl_tex, vec2<i32>(in.pos.xy), 0).r;
    c *= mix(1.0, occl, select(0.92, 0.62, in.material > 0.5 && in.material < 1.5));

    // Short-range ambient occlusion stays locked to the mesh through camera sweeps.
    // Use the nearest footprint so adjacent shadows don't double-darken a narrow gap.
    if ((in.material < 0.5 || abs(in.material - 2.0) < 0.5) && n.y > 0.7) {
        var contact = 0.0;
        for (var i = 0; i < 8; i++) {
            let f = g.contacts[i];
            if (f.shape.w > 0.0) {
                let delta = lp.xz - f.bounds.xy;
                let local = vec2<f32>(dot(delta, f.shape.xy), dot(delta, vec2<f32>(-f.shape.y, f.shape.x)));
                let d = max(0.0, sd_round_rect(local, f.bounds.zw, f.shape.z));
                // Thin accessories block less ambient light than upright props.
                let spread = select(0.16, 0.065, i == 3 || i == 4 || i == 5);
                let core = exp(-d * 94.0);
                let soft = exp(-d * 2.2 / spread);
                contact = max(contact, (0.36 * core + 0.33 * soft) * f.shape.w);
            }
        }
        c *= 1.0 - contact;
    }

    // Gentle studio lens vignette across the desk/wall.
    let uv = in.pos.xy * g.resolution.zw;
    let vig = uv - 0.5;
    c *= 1.0 - 0.26 * dot(vig, vig);

    // Subtle organic film grain matching background grain.
    if (g.bg_motion.w > 0.0) {
        let gn = hash(in.pos.xy * 0.37 + vec2<f32>(g.bg_motion.y * 977.0, g.bg_motion.y * 613.0)) - 0.5;
        c *= 1.0 + gn * 0.20 * g.bg_motion.w;
    }

    return vec4<f32>(filmic_grade(c, kind, mood), 1.0);
}

// ---------- baked stage ----------
// A room lit offline: its atlases already hold the finished, display-ready picture of every surface,
// the device's shadow included. Only what changes with the recording is added here.

@group(2) @binding(0) var baked_tex: texture_2d_array<f32>;
@group(2) @binding(1) var baked_samp: sampler;
@group(2) @binding(2) var baked_shadow: texture_depth_2d;
@group(2) @binding(3) var baked_shadow_samp: sampler_comparison;

// How much of a desk's key light the devices on it let through to a point: sharp where they touch
// it and softer the further off they are, as a light as wide as this one (`g.stage.w`) casts it.
fn baked_key_light(world: vec3<f32>, n: vec3<f32>, frag: vec2<f32>) -> f32 {
    let ndc = (g.light_vp * vec4<f32>(world + n * 0.012, 1.0)).xyz;
    let uv = vec2<f32>(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5);
    if (any(uv < vec2<f32>(0.0)) || any(uv > vec2<f32>(1.0)) || ndc.z >= 1.0) { return 1.0; }
    let axes = transpose(mat3x3<f32>(g.light_vp[0].xyz, g.light_vp[1].xyz, g.light_vp[2].xyz));
    let across = vec2<f32>(length(axes[0]), length(axes[1])) * 0.5; // uv to a unit
    let deep = 1.0 / length(axes[2]);                               // units to the depth
    let spin = fract(52.9829189 * fract(dot(frag, vec2<f32>(0.06711056, 0.00583715)))) * 6.2831853;
    // What stands in the way within reach of the light's own width, and how far off it is.
    let reach = clamp(1.7 * g.stage.w, 0.03, 0.7);
    let texels = vec2<f32>(textureDimensions(baked_shadow));
    var gap = 0.0;
    var found = 0.0;
    for (var i = 0; i < 20; i++) {
        let a = f32(i) * 2.3999632 + spin;
        let at = uv + vec2<f32>(cos(a), sin(a)) * sqrt((f32(i) + 0.5) / 20.0) * reach * across;
        let d = textureLoad(baked_shadow, vec2<i32>(clamp(at, vec2<f32>(0.0), vec2<f32>(0.9995)) * texels), 0);
        if (d < ndc.z) {
            gap += (ndc.z - d) * deep;
            found += 1.0;
        }
    }
    if (found < 0.5) { return 1.0; }
    let radius = clamp(0.5 * g.stage.w * gap / found, 0.006, 0.7);
    var lit = 0.0;
    for (var i = 0; i < 48; i++) {
        let a = f32(i) * 2.3999632 + spin;
        let at = uv + vec2<f32>(cos(a), sin(a)) * sqrt((f32(i) + 0.5) / 48.0) * radius * across;
        lit += textureSampleCompareLevel(baked_shadow, baked_shadow_samp, at, ndc.z);
    }
    return lit / 48.0;
}

@fragment
fn fs_baked(in: StageOut) -> @location(0) vec4<f32> { return baked_color(in); }

fn baked_color(in: StageOut) -> vec4<f32> {
    // The room's walls, floor and ceiling (layers 2 and 4) face into it: from outside, the camera
    // looks through them. (Leaves, among the props, are single sheets with two sides.)
    let layer = i32(in.material + 0.5);
    if (layer == 2 || layer == 4) {
        let to_cam = g.cam_pos.xyz - in.world;
        if (dot(in.normal, to_cam) < 0.0) { discard; }
        // From behind the back wall, the sides of its slats go with it.
        let ahead = normalize(g.stage_model[2].xyz);
        let sideways = abs(dot(normalize(in.normal), normalize(g.stage_model[0].xyz))) > 0.7;
        if (sideways && dot(to_cam, ahead) < 0.0 && dot(in.world - g.model[3].xyz, ahead) < 0.0) { discard; }
    }
    let spot = textureSample(baked_tex, baked_samp, in.uv, i32(in.material + 0.5));
    var c = spot.rgb;
    if (g.stage.w > 0.0) {
        // A whole desk: what stands on it takes the key light, and close under it the rest.
        let n = normalize(in.normal);
        if (spot.a < 0.985) { c *= mix(spot.a, 1.0, baked_key_light(in.world, n, in.pos.xy)); }
        if (n.y > 0.7 && in.local.y < 0.008 && in.local.y > -0.08) {
            var contact = 0.0;
            for (var i = 0; i < 8; i++) {
                let f = g.contacts[i];
                if (f.shape.w > 0.0) {
                    let delta = in.local.xz - f.bounds.xy;
                    let local = vec2<f32>(dot(delta, f.shape.xy), dot(delta, vec2<f32>(-f.shape.y, f.shape.x)));
                    let d = max(0.0, sd_round_rect(local, f.bounds.zw, f.shape.z));
                    contact = max(contact, (0.45 * exp(-d * 60.0) + 0.38 * exp(-d * 9.0)) * f.shape.w);
                }
            }
            c *= 1.0 - contact;
        }
    }

    // The live screen's glow on what lies in front of it.
    let dev_c = (g.model * vec4<f32>(0.0, 0.0, 0.0, 1.0)).xyz;
    let dev_f = normalize((g.model * vec4<f32>(0.0, 0.0, 1.0, 0.0)).xyz);
    let rel = in.world - dev_c;
    let facing = max(dot(normalize(in.normal), normalize(-rel)), 0.0);
    let cone = smoothstep(0.0, 0.9, dot(normalize(rel), dev_f)) * facing / (1.0 + dot(rel, rel) * 0.9);
    c += screen_average() * (c * 1.6 + vec3<f32>(0.012)) * cone * (0.35 + g.bloom.w * 0.5);

    let uv = in.pos.xy * g.resolution.zw;
    let vig = uv - 0.5;
    c *= 1.0 - 0.26 * dot(vig, vig);
    if (g.bg_motion.w > 0.0) {
        let gn = hash(in.pos.xy * 0.37 + vec2<f32>(g.bg_motion.y * 977.0, g.bg_motion.y * 613.0)) - 0.5;
        c *= 1.0 + gn * 0.20 * g.bg_motion.w;
    }
    return vec4<f32>(c, 1.0);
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

// ---------- pre-rendered scenes: recordings on a plate's screens (plate.rs) ----------

// One screen of a pre-rendered scene.
struct PlateParams {
    // Rows of the matrix taking a frame position (uv, y down) to the picture's uv.
    h0: vec4<f32>,
    h1: vec4<f32>,
    h2: vec4<f32>,
    // The screen's index among the scene's screens, their count, its shape (width / height) and
    // the recording's clockwise quarter turns.
    slot: vec4<f32>,
    // Screen brightness, the glow's gain, 1 when the scene has a glow picture.
    light: vec4<f32>,
    // The part of the plate the output shows: x, y, width, height as fractions of the plate.
    view: vec4<f32>,
    // The part of the upright recording shown: x, y, width, height as fractions of it.
    crop: vec4<f32>,
};
@group(2) @binding(0) var<uniform> plate: PlateParams;
// The recording's average colour, one texel.
@group(2) @binding(1) var plate_mean: texture_2d<f32>;

// The room, in its finished colours.
@fragment
fn fs_plate_base(in: BgOut) -> @location(0) vec4<f32> {
    return vec4<f32>(textureSampleLevel(video_tex, video_samp, plate.view.xy + in.uv * plate.view.zw, 0.0).rgb, 1.0);
}

// A recording's average colour: a grid of samples over all of it, into one texel.
@fragment
fn fs_plate_mean(in: BgOut) -> @location(0) vec4<f32> {
    var acc = vec3<f32>(0.0);
    for (var j = 0; j < 32; j++) {
        for (var i = 0; i < 32; i++) {
            acc += textureSampleLevel(video_tex, video_samp, (vec2<f32>(f32(i), f32(j)) + 0.5) / 32.0, 0.0).rgb;
        }
    }
    return vec4<f32>(acc / 1024.0, 1.0);
}

// A frame position to the stored recording's uv: through the screen's corners to the upright
// picture, which the kept part of the recording covers (cut about its middle where the shapes
// differ), then undoing its turns.
fn plate_stored_uv(p: vec2<f32>, stored: vec2<f32>) -> vec2<f32> {
    let q = vec3<f32>(p, 1.0);
    let uv = vec2<f32>(dot(plate.h0.xyz, q), dot(plate.h1.xyz, q)) / dot(plate.h2.xyz, q);
    let turns = u32(plate.slot.w + 0.5);
    var shape = stored.x / stored.y;
    if (turns == 1u || turns == 3u) { shape = 1.0 / shape; }
    let d = plate.crop.xy + cover(uv, plate.slot.z, shape * plate.crop.z / plate.crop.w) * plate.crop.zw;
    if (turns == 1u) { return vec2<f32>(d.y, 1.0 - d.x); }
    if (turns == 2u) { return vec2<f32>(1.0 - d.x, 1.0 - d.y); }
    if (turns == 3u) { return vec2<f32>(1.0 - d.y, d.x); }
    return d;
}

// One screen's light, added to the room: the recording where the matte says the screen shows,
// and its glow on everything else. Sources: the recording (video_tex), the stacked mattes
// (bg_tex) and the glow pictures side by side (small_tex). Mattes and glows arrive through an
// sRGB decode; `to_srgb` gives their stored values back.
@fragment
fn fs_plate_screen(in: BgOut) -> @location(0) vec4<f32> {
    let step = abs(vec2<f32>(dpdx(in.uv.x), dpdy(in.uv.y))) * plate.view.zw;
    // Where this pixel is on the plate.
    let at = plate.view.xy + in.uv * plate.view.zw;
    let count = max(plate.slot.y, 1.0);
    // The matte's band for this screen, kept half a texel inside it.
    let msize = vec2<f32>(textureDimensions(bg_tex));
    let mv = clamp((at.y + plate.slot.x) / count, plate.slot.x / count + 0.5 / msize.y, (plate.slot.x + 1.0) / count - 0.5 / msize.y);
    let covered = to_srgb(textureSampleLevel(bg_tex, video_samp, vec2<f32>(at.x, mv), 0.0).rgb).g;
    var c = vec3<f32>(0.0);
    if (covered > 0.003) {
        let dims = vec2<f32>(textureDimensions(video_tex));
        let uv = plate_stored_uv(at, dims);
        let ux = plate_stored_uv(at + vec2<f32>(step.x, 0.0), dims) - uv;
        let uy = plate_stored_uv(at + vec2<f32>(0.0, step.y), dims) - uv;
        // The recording has no mips: average a grid of samples over the pixel's footprint, as
        // many as it takes (each sample already blends 2 x 2 texels).
        let foot = max(length(ux * dims), length(uy * dims));
        let n = i32(clamp(ceil(foot * 0.5), 1.0, 6.0));
        var acc = vec3<f32>(0.0);
        for (var j = 0; j < n; j++) {
            for (var i = 0; i < n; i++) {
                let o = (vec2<f32>(f32(i), f32(j)) + 0.5) / f32(n) - 0.5;
                let s = clamp(uv + ux * o.x + uy * o.y, vec2<f32>(0.0), vec2<f32>(1.0));
                acc += textureSampleLevel(video_tex, video_samp, s, 0.0).rgb;
            }
        }
        c = acc / f32(n * n) * covered;
    }
    if (plate.light.z > 0.5) {
        let ssize = vec2<f32>(textureDimensions(small_tex));
        let su = clamp((at.x + plate.slot.x) / count, plate.slot.x / count + 0.5 / ssize.x, (plate.slot.x + 1.0) / count - 0.5 / ssize.x);
        let code = to_srgb(textureSampleLevel(small_tex, video_samp, vec2<f32>(su, at.y), 0.0).rgb);
        c += code * code * plate.light.y * textureLoad(plate_mean, vec2<i32>(0, 0), 0).rgb;
    }
    return vec4<f32>(c * plate.light.x, 0.0);
}
