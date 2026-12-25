
// ---------- lights set up by hand, with real shadows (`lights.rs`) ----------

struct SceneLight {
    vp: mat4x4<f32>,
    pos: vec4<f32>,      // xyz, the lamp's radius
    dir: vec4<f32>,      // the beam's way, how far off its aim is
    right: vec4<f32>,
    up: vec4<f32>,
    color: vec4<f32>,    // linear, times its intensity; the shadow's strength
    beam: vec4<f32>,     // tangent of half the map's angle, cosines of the inner and outer edge, 1 = the key light
    pattern: vec4<f32>,  // kind, size, turn, softness
    range: vec4<f32>,    // near, far, the pattern's time
};

struct SceneLights {
    info: vec4<f32>,     // how many; 2 a floor that curves up into a wall, 1 a floor, 0 a wall, -1 neither; the floor's y; the wall's z
    more: vec4<f32>,     // how much of the shadows shows, the backdrop's lift, the room's own light left on, the curve's radius
    tone: vec4<f32>,     // the backdrop's own colour (linear; black: its light isn't eased)
    lights: array<SceneLight, 6>,
};

struct OneLight { vp: mat4x4<f32> };

@group(1) @binding(0) var<uniform> one_light: OneLight;
@group(3) @binding(0) var<uniform> ls: SceneLights;
@group(3) @binding(1) var ls_maps: texture_depth_2d_array;
@group(3) @binding(2) var ls_samp: sampler_comparison;

@vertex
fn vs_cast_device(in: VIn) -> @builtin(position) vec4<f32> {
    return one_light.vp * g.model * vec4<f32>(turn_lid(in).pos, 1.0);
}

@vertex
fn vs_cast_hand(in: VIn) -> @builtin(position) vec4<f32> {
    return one_light.vp * g.model * vec4<f32>(in.pos, 1.0);
}

@vertex
fn vs_cast_stage(in: VIn) -> @builtin(position) vec4<f32> {
    // As `vs_shadow_stage`: not the room's walls, nor a lamp's own glow.
    if ((in.material > 0.5 && in.material < 1.5) || (in.material > 13.5 && in.material < 14.5)) {
        return vec4<f32>(0.0, 0.0, 2.0, 1.0);
    }
    return one_light.vp * g.stage_model * vec4<f32>(in.pos, 1.0);
}

fn ls_noise(frag: vec2<f32>) -> f32 {
    return fract(52.9829189 * fract(dot(frag, vec2<f32>(0.06711056, 0.00583715))));
}

// How much of light `i` reaches `p`, a surface facing `n`: 0 none, 1 all of it. The lamp is a
// disc: first how far off the things in its way are, which says how wide the shadow's edge is
// there, then how much of the disc they cover.
fn ls_reach(i: i32, p: vec3<f32>, n: vec3<f32>, frag: vec2<f32>, taps: i32) -> f32 {
    let pos = ls.lights[i].pos.xyz;
    let fwd = ls.lights[i].dir.xyz;
    let right = ls.lights[i].right.xyz;
    let up = ls.lights[i].up.xyz;
    let tan_half = ls.lights[i].beam.x;
    let near = ls.lights[i].range.x;
    let far = ls.lights[i].range.y;
    let to = p + n * 0.006 - pos;
    let depth = dot(to, fwd);
    if (depth <= near) { return 1.0; }
    let at = vec2<f32>(dot(to, right), dot(to, up)) / (depth * tan_half);
    let edge = 1.0 - smoothstep(0.94, 1.0, max(abs(at.x), abs(at.y)));
    if (edge <= 0.0) { return 1.0; }
    let uv = vec2<f32>(at.x * 0.5 + 0.5, 0.5 - at.y * 0.5);
    let size = f32(textureDimensions(ls_maps).x);
    let texel = 1.0 / size;
    let world = 2.0 * tan_half * depth;             // the map's width where the surface is
    // The surface as a plane, so a tap beside the point is held against the surface there and
    // not against the point's own depth (a floor seen at a slant shaded itself).
    let plane = dot(to, n);
    let turn = ls_noise(frag) * 6.2831853;
    let slack = 0.004 + 1.5 * texel * world;
    let radius = ls.lights[i].pos.w;

    // No wider than an edge can be from something three units off the surface: a wider search
    // steps over small things and leaves holes in their shadows.
    let gap = min(depth - near, 3.0);
    let search = clamp(radius * gap / max(depth - gap, 0.5) / world, 2.0 * texel, 0.12);
    var blockers = 0.0;
    var found = 0.0;
    for (var k = 0; k < 24; k++) {
        let r = sqrt((f32(k) + 0.5) / 24.0) * search;
        let a = f32(k) * 2.3999632 + turn;
        let q = uv + vec2<f32>(cos(a), sin(a)) * r;
        let there = ls_plane(q, plane, n, fwd, right, up, tan_half, depth);
        let z = textureLoad(ls_maps, vec2<i32>(clamp(q, vec2<f32>(0.0), vec2<f32>(0.9999)) * size), i, 0);
        let d = near * far / (far - z * (far - near));
        if (z < 1.0 && d < there - slack) { blockers += d; found += 1.0; }
    }
    if (found < 0.5) { return 1.0; }
    let blocker = blockers / found;
    let wide = clamp(radius * (depth - blocker) / max(blocker, 0.05) / world, 1.2 * texel, 0.14);
    var open = 0.0;
    for (var k = 0; k < taps; k++) {
        let r = sqrt((f32(k) + 0.5) / f32(taps)) * wide;
        let a = f32(k) * 2.3999632 + turn;
        let q = uv + vec2<f32>(cos(a), sin(a)) * r;
        let there = ls_plane(q, plane, n, fwd, right, up, tan_half, depth) - slack;
        let z = far / (far - near) * (1.0 - near / max(there, near));
        open += textureSampleCompareLevel(ls_maps, ls_samp, q, i, z);
    }
    return mix(1.0, open / f32(taps), edge);
}

// How deep the surface's plane lies where the map's `q` looks.
fn ls_plane(q: vec2<f32>, plane: f32, n: vec3<f32>, fwd: vec3<f32>, right: vec3<f32>, up: vec3<f32>, tan_half: f32, depth: f32) -> f32 {
    let ray = fwd + right * ((q.x * 2.0 - 1.0) * tan_half) + up * ((1.0 - q.y * 2.0) * tan_half);
    let k = dot(ray, n);
    if (abs(k) < 0.02) { return depth; }
    return clamp(plane / k, depth * 0.8, depth * 1.2);
}

// ---- what a light shines through: 1 where it comes through, `p` -1..1 across the beam ----

fn ls_leaf(p: vec2<f32>, at: vec2<f32>, angle: f32, long: f32, wide: f32, soft: f32) -> f32 {
    let d = p - at;
    // Most leaves are nowhere near.
    let reach = long + soft;
    if (dot(d, d) > reach * reach) { return 0.0; }
    let c = cos(angle);
    let s = sin(angle);
    let q = vec2<f32>(d.x * c + d.y * s, -d.x * s + d.y * c);
    let u = clamp(q.x / long, 0.0, 1.0);
    // Widest a third of the way along, drawn out to a point.
    let half = wide * sqrt(u) * (1.0 - u) * 2.6;
    let out = max(abs(q.y) - half, max(-q.x, q.x - long));
    return 1.0 - smoothstep(-soft, soft, out);
}

fn ls_palm(p: vec2<f32>, time: f32, soft: f32) -> f32 {
    var dark = 0.0;
    for (var f = 0; f < 3; f++) {
        let k = f32(f);
        let root = vec2<f32>(-1.25 + 0.5 * k, -1.15 + 1.05 * fract(k * 0.618));
        let sway = 0.045 * sin(time * 1.1 + k * 2.1);
        let way = 0.35 + 0.42 * k + sway;
        for (var j = 0; j < 15; j++) {
            let u = (f32(j) + 1.0) / 15.0;
            // The stem bows over towards its tip.
            let bend = way - 0.75 * u * u;
            let stem = root + vec2<f32>(cos(bend), sin(bend)) * u * 2.1;
            let long = 0.85 * sin(3.1416 * (0.16 + 0.78 * u));
            if (dark > 0.995 || dot(p - stem, p - stem) > (long + soft) * (long + soft)) { continue; }
            let open = 0.95 - 0.55 * u;
            let stir = 0.03 * sin(time * 2.3 + f32(j) * 0.9 + k);
            dark = max(dark, ls_leaf(p, stem, bend + open + stir, long, 0.045, soft));
            dark = max(dark, ls_leaf(p, stem, bend - open - stir, long, 0.045, soft));
        }
    }
    return 1.0 - dark;
}

fn ls_branches(p: vec2<f32>, time: f32, soft: f32) -> f32 {
    var dark = 0.0;
    for (var layer = 0; layer < 2; layer++) {
        let k = f32(layer);
        let scale = 2.3 + 1.5 * k;
        let q = p * scale + vec2<f32>(3.7 * k, 1.3 * k) + 0.07 * vec2<f32>(sin(time * 0.9 + k), cos(time * 0.7 + p.x * 1.5));
        let cell = floor(q);
        for (var y = -1; y <= 1; y++) {
            for (var x = -1; x <= 1; x++) {
                let c = cell + vec2<f32>(f32(x), f32(y));
                let h = hash(c * 0.0131 + vec2<f32>(0.17 + k * 0.31, 0.53));
                let h2 = hash(c * 0.0173 + vec2<f32>(0.71, 0.29 + k * 0.23));
                // Leaves gather along boughs, with sky between.
                let bough = sin(c.x * 0.75 + c.y * 1.25 + k * 1.7);
                if (h2 > 0.62 + 0.36 * bough) { continue; }
                let at = c + vec2<f32>(0.2 + 0.6 * h, 0.2 + 0.6 * h2);
                let stir = 0.12 * sin(time * 1.9 + h * 6.28);
                dark = max(dark, ls_leaf(q, at, h * 2.4 - 0.3 + stir, 0.95, 0.24, soft * scale) * (1.0 - 0.3 * k));
            }
        }
    }
    // And the twigs.
    for (var j = 0; j < 3; j++) {
        let k = f32(j);
        let line = p.y - (-0.7 + 0.62 * k) - 0.32 * p.x - 0.07 * sin(p.x * 3.0 + k * 2.0) - 0.012 * sin(time * 0.9);
        dark = max(dark, 1.0 - smoothstep(0.010, 0.010 + 2.0 * soft, abs(line)));
    }
    return 1.0 - dark;
}

// Sunlight through moving water: bright threads where its ripples gather it.
fn ls_water(p: vec2<f32>, time: f32, soft: f32) -> f32 {
    let q = p * 9.0 - vec2<f32>(250.0);
    var i = q;
    var c = 1.0;
    for (var k = 0; k < 5; k++) {
        let t = (time * 0.6 + 23.0) * (1.0 - 3.5 / f32(k + 1));
        i = q + vec2<f32>(cos(t - i.x) + sin(t + i.y), sin(t - i.y) + cos(t + i.x));
        c += 1.0 / max(length(vec2<f32>(q.x * 0.005 / sin(i.x + t), q.y * 0.005 / cos(i.y + t))), 1e-4);
    }
    c = 1.17 - pow(c / 5.0, 1.4);
    return 0.28 + 1.5 * min(pow(abs(c), mix(8.0, 3.5, clamp(soft * 11.0, 0.0, 1.0))), 1.6);
}

fn ls_through(i: i32, at: vec2<f32>) -> f32 {
    let kind = i32(ls.lights[i].pattern.x + 0.5);
    if (kind == 0) { return 1.0; }
    let c = cos(ls.lights[i].pattern.z);
    let s = sin(ls.lights[i].pattern.z);
    let p = vec2<f32>(at.x * c + at.y * s, -at.x * s + at.y * c) / ls.lights[i].pattern.y;
    let time = ls.lights[i].range.z;
    let soft = 0.004 + 0.085 * ls.lights[i].pattern.w;
    if (kind == 1) {
        let slat = abs(fract(p.y * 8.0 + 0.12 * sin(time)) - 0.5);
        let gap = 1.0 - smoothstep(0.29 - soft * 3.5, 0.29 + soft * 3.5, slat);
        let cord = smoothstep(0.004, 0.012 + soft, abs(abs(p.x) - 0.42));
        return gap * mix(0.6, 1.0, cord);
    }
    if (kind == 2) {
        let bar = 0.045;
        let mullion = smoothstep(bar - soft, bar + soft, abs(p.x)) * smoothstep(bar - soft, bar + soft, abs(abs(p.y) - 0.27));
        let frame = 1.0 - smoothstep(0.62 - soft, 0.62 + soft, max(abs(p.x) * 1.2, abs(p.y) * 0.78));
        return mullion * frame;
    }
    if (kind == 3) { return ls_palm(p * 1.9 + vec2<f32>(0.1, 0.1), time, soft); }
    if (kind == 4) { return ls_branches(p * 2.4, time, soft); }
    return ls_water(p, time, soft);
}

struct Lit {
    diffuse: vec3<f32>,
    shine: vec3<f32>,
    // What is left of the scene's own light, in the key light's shadow.
    kept: f32,
};

// The lights on a point `p` facing `n`, seen from `v`. `wrap` lets light round past the edge
// (skin); `rough` below 0 asks for no highlight.
fn ls_light(p: vec3<f32>, n: vec3<f32>, ng: vec3<f32>, v: vec3<f32>, rough: f32, f0: vec3<f32>, wrap: f32, frag: vec2<f32>, taps: i32) -> Lit {
    var o = Lit(vec3<f32>(0.0), vec3<f32>(0.0), 1.0);
    let count = i32(ls.info.x + 0.5);
    for (var i = 0; i < 6; i++) {
        if (i >= count) { break; }
        let to = ls.lights[i].pos.xyz - p;
        let far = length(to);
        let l = to / far;
        let facing = dot(ng, l);
        if (ls.lights[i].beam.w > 0.5) {
            let turned = smoothstep(0.0, 0.25, facing);
            if (turned > 0.0) {
                o.kept *= 1.0 - ls.lights[i].color.w * turned * (1.0 - ls_reach(i, p, ng, frag, taps));
            }
            continue;
        }
        let beam = smoothstep(ls.lights[i].beam.z, ls.lights[i].beam.y, dot(-l, ls.lights[i].dir.xyz));
        if (beam <= 0.0 || facing < -wrap - 0.02) { continue; }
        let depth = max(dot(-to, ls.lights[i].dir.xyz), 1e-3);
        let at = vec2<f32>(dot(-to, ls.lights[i].right.xyz), dot(-to, ls.lights[i].up.xyz)) / (depth * ls.lights[i].beam.x);
        let near = ls.lights[i].dir.w / far;
        var power = beam * near * near * ls_through(i, at);
        if (ls.lights[i].color.w > 0.0 && facing > -0.02) {
            power *= mix(1.0, ls_reach(i, p, ng, frag, taps), ls.lights[i].color.w);
        }
        let col = ls.lights[i].color.rgb * power;
        let ndl = clamp((dot(n, l) + wrap) / (1.0 + wrap), 0.0, 1.0);
        o.diffuse += col * ndl;
        if (rough >= 0.0) {
            // The lamp's size: the highlight is from the point of its disc nearest the mirror's
            // way, and no sharper than the disc is wide.
            let r = reflect(-v, n);
            let off = dot(to, r) * r - to;
            let spot = normalize(to + off * clamp(ls.lights[i].pos.w / max(length(off), 1e-4), 0.0, 1.0));
            let h = normalize(spot + v);
            let a = max(rough * rough, 0.0016);
            let wide = clamp(a + ls.lights[i].pos.w / (2.0 * far), 0.0, 1.0);
            let ndh = max(dot(n, h), 0.0);
            let dd = ndh * ndh * (a * a - 1.0) + 1.0;
            let lobe = a * a / (3.14159 * dd * dd) * (a / wide) * (a / wide);
            let ndv = max(dot(n, v), 0.02);
            let nl = max(dot(n, spot), 0.0);
            let k = (rough + 1.0) * (rough + 1.0) / 8.0;
            let seen = 1.0 / (4.0 * (ndv * (1.0 - k) + k) * (nl * (1.0 - k) + k));
            let f = f0 + (vec3<f32>(1.0) - f0) * pow(1.0 - max(dot(h, v), 0.0), 5.0);
            o.shine += col * nl * min(lobe * seen, 24.0) * f * smoothstep(-0.02, 0.08, facing);
        }
    }
    return o;
}

// Light off the backdrop, in its colour, on what is turned to it.
fn ls_bounce(p: vec3<f32>, n: vec3<f32>) -> vec3<f32> {
    if (ls.info.y < -0.5) { return vec3<f32>(0.0); }
    let floor = ls.info.y > 0.5;
    let toward = select(vec3<f32>(0.0, 0.0, -1.0), vec3<f32>(0.0, -1.0, 0.0), floor);
    let away = select(p.z - ls.info.w, p.y - ls.info.z, floor);
    let there = p + toward * max(away, 0.0);
    var sum = vec3<f32>(0.0);
    let count = i32(ls.info.x + 0.5);
    for (var i = 0; i < 6; i++) {
        if (i >= count) { break; }
        if (ls.lights[i].beam.w > 0.5) { continue; }
        let to = ls.lights[i].pos.xyz - there;
        let far = length(to);
        let near = ls.lights[i].dir.w / far;
        sum += ls.lights[i].color.rgb * smoothstep(ls.lights[i].beam.z - 0.1, ls.lights[i].beam.y, dot(-to / far, ls.lights[i].dir.xyz)) * near * near * max(dot(-toward, to / far), 0.0);
    }
    let backdrop = mix(g.bg_bottom.rgb, g.bg_top.rgb, 0.4) + vec3<f32>(ls.more.y);
    return sum * backdrop * 0.35 * (0.5 + 0.5 * dot(n, toward)) / (1.0 + 0.6 * max(away, 0.0));
}

// ---- the backdrop ----

struct Caught {
    light: vec3<f32>,
    kept: f32,
    // 1 where there is a wall or a floor to light, or neither anywhere.
    there: f32,
};

// Where a ray meets a studio's sweep: a floor that curves up into the wall behind it. The way
// the surface faces there, and how far off it is (0 for nowhere).
fn ls_cove(eye: vec3<f32>, way: vec3<f32>) -> vec4<f32> {
    let r = ls.more.w;
    let mid = vec2<f32>(ls.info.z + r, ls.info.w + r);  // the curve's axis: y, z
    if (way.y < -1e-4) {
        let t = (ls.info.z - eye.y) / way.y;
        if (t > 0.0 && eye.z + way.z * t >= mid.y) { return vec4<f32>(0.0, 1.0, 0.0, t); }
    }
    if (way.z > -1e-4) { return vec4<f32>(0.0); }
    let t = (ls.info.w - eye.z) / way.z;
    if (t <= 0.0) { return vec4<f32>(0.0); }
    if (eye.y + way.y * t >= mid.x) { return vec4<f32>(0.0, 0.0, 1.0, t); }
    let o = eye.yz - mid;
    let a = dot(way.yz, way.yz);
    let b = dot(o, way.yz);
    let c = dot(o, o) - r * r;
    let s = (-b + sqrt(max(b * b - a * c, 0.0))) / a;
    let q = -(o + way.yz * s) / r;
    return vec4<f32>(0.0, q.x, q.y, s);
}

fn ls_caught(frag: vec2<f32>) -> Caught {
    var o = Caught(vec3<f32>(0.0), 1.0, 1.0);
    if (ls.info.y < -0.5 || ls.more.x <= 0.0) { return o; }
    let ray = pixel_ray(frag);
    var p: vec3<f32>;
    var n: vec3<f32>;
    var fade = 1.0;
    if (ls.info.y > 1.5) {
        let hit = ls_cove(ray[0], ray[1]);
        if (hit.w <= 0.0) { return o; }
        p = ray[0] + ray[1] * hit.w;
        n = hit.xyz;
        fade = 1.0 - smoothstep(22.0, 40.0, hit.w);
    } else if (ls.info.y > 0.5) {
        if (ray[1].y > -1e-3) { return o; }
        let t = (ls.info.z - ray[0].y) / ray[1].y;
        if (t <= 0.0) { return o; }
        p = ray[0] + ray[1] * t;
        n = vec3<f32>(0.0, 1.0, 0.0);
        // The floor runs out before its horizon does.
        fade = smoothstep(0.0, 0.10, -ray[1].y) * (1.0 - smoothstep(9.0, 16.0, t));
    } else {
        if (ray[1].z > -1e-3) { return o; }
        let t = (ls.info.w - ray[0].z) / ray[1].z;
        if (t <= 0.0) { return o; }
        p = ray[0] + ray[1] * t;
        n = vec3<f32>(0.0, 0.0, 1.0);
    }
    let lit = ls_light(p, n, n, -ray[1], -1.0, vec3<f32>(0.0), 0.0, frag, 40);
    let k = fade * ls.more.x;
    return Caught(lit.diffuse * k, mix(1.0, lit.kept, k), 1.0);
}

/// Coloured lamps on a pale backdrop would drive every channel past white where they meet: the
/// light eases off as the backdrop nears white under it, in its own colour.
fn ls_eased(light: vec3<f32>) -> vec3<f32> {
    let seen = light * ls.tone.rgb;
    let m = max(max(seen.r, seen.g), seen.b);
    let start = 0.9;
    let rest = 0.45;
    if (m <= start) { return light; }
    return light * (start + rest * (1.0 - exp(-(m - start) / rest))) / m;
}

@fragment
fn fs_catcher(in: BgOut) -> @location(0) vec4<f32> {
    let c = ls_caught(in.pos.xy);
    // The key light's shadow in its own colour, when it has one.
    let tint = select(vec3<f32>(0.0), g.shadow_tint.rgb, g.shadow_tint.w > 0.5);
    // Blended as backdrop x this + this x alpha: the lift shows light on black, and is taken
    // back where there is none (a shade under 1 there is a shade darker by nothing seen).
    let room = mix(1.0, ls.more.z, c.there);
    let light = ls_eased((vec3<f32>(c.kept) + (1.0 - c.kept) * tint) * room + c.light);
    let extra = max(max(c.light.r, c.light.g), c.light.b);
    return vec4<f32>(light, ls.more.y * extra / (1.0 + extra));
}

@fragment
fn fs_catcher_clear(in: BgOut) -> @location(0) vec4<f32> {
    let count = i32(ls.info.x + 0.5);
    let c = ls_caught(in.pos.xy);
    var dark = 1.0 - c.kept;
    // With nothing behind to light, a light shows by its shadow alone.
    if (count > 0 && dark <= 0.0 && ls.lights[0].beam.w < 0.5) {
        let ray = pixel_ray(in.pos.xy);
        let floor = ls.info.y > 0.5;
        let t = select((ls.info.w - ray[0].z) / ray[1].z, (ls.info.z - ray[0].y) / ray[1].y, floor);
        if (t > 0.0 && ls.info.y > -0.5) {
            let n = select(vec3<f32>(0.0, 0.0, 1.0), vec3<f32>(0.0, 1.0, 0.0), floor);
            dark = ls.lights[0].color.w * (1.0 - ls_reach(0, ray[0] + ray[1] * t, n, in.pos.xy, 40)) * ls.more.x * 0.7;
        }
    }
    return vec4<f32>(0.0, 0.0, 0.0, dark);
}

// ---- the devices, hands and desk ----

@fragment
fn fs_phone_lit(in: VOut) -> @location(0) vec4<f32> {
    let occl = textureLoad(occl_tex, vec2<i32>(in.pos.xy), 0).r;
    let base = phone_color(in) * occl * hand_on_body(in) * mix(1.0, ls.more.z, 0.8) + lid_spill(in) * (0.35 + 0.65 * occl) + key_glow(in);
    let v = normalize(g.cam_pos.xyz - in.world);
    var n = normalize(in.normal);
    if (dot(n, v) < 0.0) { n = -n; }
    // Its own metal, glass or plastic: the parts drawn by `phone_color`'s last branches are all
    // near-black glass.
    var albedo = vec3<f32>(0.012);
    var metal = 0.0;
    var rough = 0.10;
    if (g.clay.w > 0.5) {
        albedo = g.clay.rgb;
        rough = 0.7;
    } else if (in.material > 2.5 && in.material < 4.0) {
        albedo = in.color;
        metal = clamp(in.pbr.x, 0.0, 1.0);
        rough = clamp(abs(in.pbr.y), 0.16, 1.0);
    }
    let f0 = mix(vec3<f32>(0.04), albedo, metal);
    let lit = ls_light(in.world, n, n, v, rough, f0, 0.0, in.pos.xy, 20);
    let own = albedo * (1.0 - metal) * (lit.diffuse + ls_bounce(in.world, n)) + lit.shine + f0 * metal * ls_bounce(in.world, reflect(-v, n));
    return vec4<f32>(shoulder(base * mix(1.0, lit.kept, 0.6) + own * mix(0.5, 1.0, occl)), 1.0);
}

@fragment
fn fs_screen_lit(in: VOut) -> @location(0) vec4<f32> {
    let base = screen_color(in);
    let v = normalize(g.cam_pos.xyz - in.world);
    let n = normalize(in.normal);
    let lit = ls_light(in.world, n, n, v, 0.09, vec3<f32>(0.03), 0.0, in.pos.xy, 16);
    // A screen gives its own light: the room's lays only its reflection and a faint veil on it.
    let veil = lit.diffuse * 0.006 + min(lit.shine, vec3<f32>(0.5)) * 0.35;
    return vec4<f32>(base + veil, 1.0);
}

@fragment
fn fs_hand_lit(in: VOut) -> @location(0) vec4<f32> {
    let base = hand_color(in).rgb;
    let skin = textureSample(hand_tex, hand_samp, in.uv).rgb;
    let det = textureSample(hand_detail, hand_samp, in.uv);
    let v = normalize(g.cam_pos.xyz - in.world);
    let n = normalize(in.normal);
    let rough = mix(0.52, 0.30, det.a);
    let lit = ls_light(in.world, n, n, v, rough, vec3<f32>(0.028), 0.22, in.pos.xy, 20);
    // Light that has come round an edge has come through skin: redder.
    let thick = clamp(dot(lit.diffuse, vec3<f32>(0.333)), 0.0, 1.0);
    let tint = mix(vec3<f32>(1.12, 0.94, 0.88), vec3<f32>(1.0), thick);
    let own = skin * tint * (lit.diffuse + ls_bounce(in.world, n)) * mix(0.55, 1.0, det.g) + lit.shine * 0.8;
    return vec4<f32>(shoulder(base * mix(1.0, lit.kept, 0.45) * mix(1.0, ls.more.z, 0.85) + own), 1.0);
}

// What the lamps add to a desk, rolled off towards white. The desk itself is as it is without them.
fn ls_add(own: vec3<f32>, added: vec3<f32>) -> vec3<f32> {
    return own + shoulder(own + added) - shoulder(own);
}

// The desk has its key light's shadows (from its own window or lamp) in `stage_color`, so real
// shadows (`kept`), cast from the studio's light, are not laid over them.
@fragment
fn fs_stage_lit(in: StageOut) -> @location(0) vec4<f32> {
    let base = stage_color(in).rgb;
    let v = normalize(g.cam_pos.xyz - in.world);
    let n = normalize(in.normal);
    let lit = ls_light(in.world, n, n, v, 0.5, vec3<f32>(0.03), 0.0, in.pos.xy, 28);
    let extra = max(max(lit.diffuse.r, lit.diffuse.g), lit.diffuse.b);
    return vec4<f32>(ls_add(base * ls.more.z, base * lit.diffuse + lit.diffuse * ls.more.y / (1.0 + extra) + lit.shine * 0.5), 1.0);
}

// A baked room has its own key light's shadows in it (or draws them), so real shadows (`kept`)
// take nothing more from it: the lamps are added.
@fragment
fn fs_baked_lit(in: StageOut) -> @location(0) vec4<f32> {
    let base = baked_color(in).rgb;
    let v = normalize(g.cam_pos.xyz - in.world);
    let n = normalize(in.normal);
    let lit = ls_light(in.world, n, n, v, 0.5, vec3<f32>(0.03), 0.0, in.pos.xy, 28);
    let extra = max(max(lit.diffuse.r, lit.diffuse.g), lit.diffuse.b);
    return vec4<f32>(ls_add(base * ls.more.z, base * lit.diffuse + lit.diffuse * ls.more.y / (1.0 + extra) + lit.shine * 0.5), 1.0);
}
