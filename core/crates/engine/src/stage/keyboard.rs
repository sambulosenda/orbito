//! British ISO Magic Keyboards (MXK83B/A and MXK73B/A) and Magic Trackpad. Dimensions are in millimetres in the keyboard's own
//! frame: +X right, +Y toward the function row, +Z above the keys.
//! https://www.apple.com/uk/shop/product/mxk83b/a

use super::{Contact, PropLayout, STAGE_INK, STAGE_KEYCAP, STAGE_TRIM};
use crate::laptop::{slab, text, text_width, vertex, Part};
use crate::mesh::{outline, Mesh};
use glam::{Mat4, Vec2, Vec3};
use std::f32::consts::FRAC_PI_2;

const WIDTH: f32 = 418.7;
const PAD_WIDTH: f32 = 160.0;
const DEPTH: f32 = 114.9;
const FRONT: f32 = 4.1;
const BACK: f32 = 10.9;
const CORNER: f32 = 8.5;
const PITCH: f32 = 19.0;
const ROW: f32 = 18.5;
const RISE: f32 = 1.35;
const INK: Part = (STAGE_INK, [0.0; 3], [0.0; 2]);
const CAP: Part = (STAGE_KEYCAP, [0.0; 3], [0.0; 2]);
const ALUMINIUM: Part = (22.0, [0.0; 3], [0.0; 2]);
const WELL: Part = (23.0, [0.0; 3], [0.0; 2]);
const SENSOR: Part = (24.0, [0.0; 3], [0.0; 2]);
const RUBBER: Part = (STAGE_TRIM, [0.0; 3], [0.0; 2]);

/// Same world scale as the display. The numeric keypad ends just before the trackpad.
pub(super) fn mm(layout: PropLayout) -> f32 {
    2.0 / match layout {
        PropLayout::Laptop => 212.0,
        PropLayout::Laptop16 => 239.4,
        PropLayout::DesktopXdr => 531.0,
        PropLayout::DesktopImac => 461.0,
        _ => 478.0,
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Legend {
    Letter(char),
    Pair(char, char),
    Function(u8),
    Modifier(&'static str, char, bool),
    Symbol(&'static str),
    Touch,
    Return,
    Space,
}
use Legend::*;

#[derive(Clone, Copy)]
struct Key {
    center: Vec2,
    half: Vec2,
    legend: Legend,
}

/// The three blocks share the same vertical pitch. Their different horizontal
/// gutters, the wide zero and the two tall keys are visible even in a wide shot.
fn layout() -> Vec<Key> {
    let mut keys = Vec::with_capacity(111);
    let mut put = |x: f32, row: usize, w: f32, h: f32, legend| {
        keys.push(Key {
            center: Vec2::new(x + (w - 1.0) * PITCH * 0.5, (2.5 - row as f32 - (h - 1.0) * 0.5) * ROW),
            half: Vec2::new(w * PITCH - 2.25, h * ROW - 2.25) * 0.5,
            legend,
        });
    };
    // Centre of the first 1u key of each block, measured from the top view.
    let main = |col: f32| -198.1 + col * PITCH;
    let nav = |col: usize| 80.8 + col as f32 * PITCH;
    let pad = |col: usize| 141.15 + col as f32 * PITCH;
    put(main(0.0), 0, 1.5, 1.0, Symbol("esc"));
    for i in 1..=12 {
        put(main(i as f32 + 0.5), 0, 1.0, 1.0, Function(i));
    }
    put(main(13.5), 0, 1.0, 1.0, Touch);
    for (i, (top, bottom)) in "±!@£$%^&*()_+".chars().zip("§1234567890-=".chars()).enumerate() {
        put(main(i as f32), 1, 1.0, 1.0, Pair(top, bottom));
    }
    put(main(13.0), 1, 1.5, 1.0, Symbol("backspace"));
    put(main(0.0), 2, 1.5, 1.0, Symbol("tab"));
    put(main(0.0), 3, 1.75, 1.0, Symbol("caps"));
    put(main(0.0), 4, 1.25, 1.0, Symbol("shift"));
    put(main(1.25), 4, 1.0, 1.0, Pair('~', '`'));
    for (row, start, letters, pairs) in [
        (2, 1.5, "QWERTYUIOP", &[('{', '['), ('}', ']')][..]),
        (3, 1.75, "ASDFGHJKL", &[(':', ';'), ('"', '\''), ('|', '\\')][..]),
        (4, 2.25, "ZXCVBNM", &[('<', ','), ('>', '.'), ('?', '/')][..]),
    ] {
        let labels = letters
            .chars()
            .map(Letter)
            .chain(pairs.iter().map(|&(a, b)| Pair(a, b)));
        for (i, label) in labels.enumerate() {
            put(main(start + i as f32), row, 1.0, 1.0, label);
        }
    }
    put(main(13.5), 2, 1.0, 2.0, Return);
    put(main(12.25), 4, 2.25, 1.0, Symbol("shift"));
    for (col, w, label) in [
        (0.0, 1.0, Symbol("fn")),
        (1.0, 1.0, Modifier("control", '⌃', false)),
        (2.0, 1.0, Modifier("option", '⌥', false)),
        (3.0, 1.25, Modifier("command", '⌘', false)),
        (4.25, 6.0, Space),
        (10.25, 1.5, Modifier("command", '⌘', true)),
        (11.75, 1.25, Modifier("option", '⌥', true)),
        (13.0, 1.5, Modifier("control", '⌃', true)),
    ] {
        put(main(col), 5, w, 1.0, label);
    }

    for col in 0..3 {
        put(nav(col), 0, 1.0, 1.0, Function(13 + col as u8));
        put(nav(col), 1, 1.0, 1.0, Symbol(["calculator", "home", "page up"][col]));
        put(nav(col), 2, 1.0, 1.0, Symbol(["delete", "end", "page down"][col]));
        put(nav(col), 5, 1.0, 1.0, Symbol(["left", "down", "right"][col]));
    }
    put(nav(1), 4, 1.0, 1.0, Symbol("up"));
    for col in 0..4 {
        put(pad(col), 0, 1.0, 1.0, Function(16 + col as u8));
        put(
            pad(col),
            1,
            1.0,
            1.0,
            [Symbol("clear"), Letter('='), Letter('/'), Letter('*')][col],
        );
    }
    for (i, c) in "789456123".chars().enumerate() {
        put(pad(i % 3), 2 + i / 3, 1.0, 1.0, Letter(c));
    }
    put(pad(3), 2, 1.0, 1.0, Letter('-'));
    put(pad(3), 3, 1.0, 1.0, Letter('+'));
    put(pad(3), 4, 1.0, 2.0, Symbol("enter"));
    put(pad(0), 5, 2.0, 1.0, Letter('0'));
    put(pad(2), 5, 1.0, 1.0, Letter('.'));
    keys
}

/// One continuous, rounded ISO Return. The narrow lower leg fits beside the
/// backslash key and the inside corner turns clockwise into the wider top.
fn contour(key: Key) -> Vec<(Vec2, Vec2)> {
    let Vec2 { x, y } = key.half;
    let r = 1.95;
    if key.legend != Return {
        // The outside corners of the four end keys follow the case radius.
        let corner = match key.legend {
            Function(19) => 0,
            Symbol("esc") => 1,
            Symbol("fn") => 2,
            Symbol("enter") => 3,
            _ => return outline(x, y, r, 4),
        };
        let mut ring = outline(x, y, r, 6);
        let outer = outline(x, y, 5.4, 6);
        let arc = corner * 7..(corner + 1) * 7;
        ring[arc.clone()].copy_from_slice(&outer[arc]);
        return ring;
    }
    let leg = -x + PITCH * 0.25;
    let step = ROW - y;
    let mut points = Vec::new();
    for (cx, cy, radius, from, turn) in [
        (x - r, y - r, r, 0.0, 1.0),
        (-x + r, y - r, r, 1.0, 1.0),
        (-x + r, step + r, r, 2.0, 1.0),
        (leg - 1.3, step - 1.3, -1.3, 3.0, -1.0),
        (leg + r, -y + r, r, 2.0, 1.0),
        (x - r, -y + r, r, 3.0, 1.0),
    ] {
        for i in 0..=4 {
            let n = Vec2::from_angle((from + turn * i as f32 * 0.25) * FRAC_PI_2);
            points.push((Vec2::new(cx, cy) + n * radius, n));
        }
    }
    points
}

/// An individual black socket in the exposed aluminium, a short skirt and
/// a rolled rim. The top's normals curve gently inwards like a dished key.
fn cap(mesh: &mut Mesh, xf: Mat4, key: Key) {
    let ring = contour(key);
    let count = ring.len() as u32;
    let mut previous = None;
    for (inset, height, slope, part) in [
        (-0.15, 0.045, 0.0, WELL),
        (0.23, 0.045, 0.0, WELL),
        (0.23, 0.045, 1.0, CAP),
        (0.31, RISE - 0.27, 1.0, CAP),
        (0.40, RISE - 0.07, 0.55, CAP),
        (0.63, RISE, -0.045, CAP),
    ] {
        let base = mesh.vertices.len() as u32;
        for &(p, n) in &ring {
            let pos = xf.transform_point3((p - inset * n).extend(height));
            let normal = xf.transform_vector3((n * slope).extend(1.0 - slope.max(0.0)));
            let mut v = vertex(pos, normal, part);
            v.uv = if slope > 0.0 { [-1.0, 0.0] } else { [2.0, 0.0] };
            mesh.vertices.push(v);
        }
        if let Some((prev, _)) = previous.filter(|&(_, material)| material == part.0) {
            for i in 0..count {
                let j = (i + 1) % count;
                mesh.indices
                    .extend_from_slice(&[prev + i, prev + j, base + j, prev + i, base + j, base + i]);
            }
        }
        previous = Some((base, part.0));
    }
    let (rim, _) = previous.unwrap();
    // The fan centre must be above and to the right of the notch on Return.
    let center = if key.legend == Return {
        Vec2::new(2.0, ROW * 0.5)
    } else {
        Vec2::ZERO
    };
    let mut v = vertex(
        xf.transform_point3(center.extend(RISE)),
        xf.transform_vector3(Vec3::Z),
        CAP,
    );
    v.uv = [2.0, 0.0];
    let middle = mesh.vertices.len() as u32;
    mesh.vertices.push(v);
    for i in 0..count {
        mesh.indices
            .extend_from_slice(&[middle, rim + i, rim + (i + 1) % count]);
    }
}

/// Small line drawings for the ISO and navigation keys. Coordinates are mm,
/// relative to the centre of the printed mark.
fn stroke(mesh: &mut Mesh, at: Mat4, path: &[(f32, f32)]) {
    for edge in path.windows(2) {
        let a = Vec2::from(edge[0]);
        let b = Vec2::from(edge[1]);
        let along = (b - a).normalize() * 0.13;
        let normal = along.perp();
        let base = mesh.vertices.len() as u32;
        for p in [
            a - along - normal,
            b + along - normal,
            b + along + normal,
            a - along + normal,
        ] {
            mesh.vertices.push(vertex(
                at.transform_point3(p.extend(0.0)),
                at.transform_vector3(Vec3::Z),
                INK,
            ));
        }
        mesh.indices
            .extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
    }
}

fn print(mesh: &mut Mesh, xf: Mat4, label: &str, height: f32, x: f32, y: f32) {
    // Keep the function row's tiny F numbers at regular weight. The private
    // use glyphs are the laptop renderer's own line drawings.
    if height > 2.0 && !label.starts_with(|c| ('\u{e000}'..='\u{f8ff}').contains(&c)) {
        if let Some((points, indices, width)) = crate::keyfont::filled_light(label) {
            let base = mesh.vertices.len() as u32;
            let up = xf.transform_vector3(Vec3::Z);
            let origin = Vec2::new(x, y) - Vec2::new(width, 1.0) * (height * 0.5);
            mesh.vertices.extend(points.into_iter().map(|p| {
                let point = origin + Vec2::from(p) * height;
                vertex(xf.transform_point3(point.extend(0.0)), up, INK)
            }));
            // Lyon emits clockwise triangles. The stage culls back faces.
            for tri in indices.chunks_exact(3) {
                mesh.indices
                    .extend_from_slice(&[base + tri[0], base + tri[2], base + tri[1]]);
            }
            return;
        }
    }
    let width = text_width(label, height);
    text(
        mesh,
        label,
        height,
        Vec2::new(x - width * 0.5, y - height * 0.5),
        xf,
        INK,
    );
}

fn offset(x: f32, y: f32, z: f32) -> Mat4 {
    Mat4::from_translation(Vec3::new(x, y, z))
}

fn legend(mesh: &mut Mesh, top: Mat4, key: Key) {
    let right = key.half.x - 3.6;
    let left = -right;
    match key.legend {
        Space => {}
        Letter(c) => {
            let y = match c {
                '*' => -1.0,
                '.' => 1.55,
                _ => 0.0,
            };
            print(mesh, top, &c.to_string(), 3.70, 0.0, y);
            if matches!(c, 'F' | 'J' | '5') {
                slab(
                    mesh,
                    Vec2::new(1.65, 0.18),
                    0.17,
                    0.10,
                    0.08,
                    top * offset(0.0, -5.65, 0.0),
                    CAP,
                    CAP,
                    CAP,
                );
            }
        }
        Pair(upper, lower) => {
            let upper_y = match upper {
                '_' => 5.3,
                '*' | '^' | '"' => 2.55,
                _ => 3.30,
            };
            let lower_y = match lower {
                '.' | ',' => -1.55,
                '\'' | '`' => -4.35,
                _ => -3.05,
            };
            print(mesh, top, &upper.to_string(), 3.05, 0.0, upper_y);
            print(mesh, top, &lower.to_string(), 3.68, 0.0, lower_y);
            if matches!(lower, '2' | '3') {
                print(mesh, top, if lower == '2' { "€" } else { "#" }, 2.70, 4.65, -3.05);
            }
        }
        Function(i) => {
            if i <= 12 {
                let icon = char::from_u32(0xe000 + i as u32).unwrap();
                print(mesh, top, &icon.to_string(), 5.2, 0.0, 2.6);
            }
            print(mesh, top, &format!("F{i}"), 1.85, 0.0, -4.35);
        }
        Modifier(word, symbol, mirrored) => {
            let height = 2.94_f32.min((key.half.x * 2.0 - 5.0) / text_width(word, 1.0));
            let x = key.half.x - 2.7 - text_width(word, height) * 0.5;
            print(mesh, top, word, height, if mirrored { x } else { -x }, -3.68);
            print(
                mesh,
                top,
                &symbol.to_string(),
                3.4,
                if mirrored { right } else { left },
                3.42,
            );
        }
        Touch => {
            // A black glass sensor, fine dark gasket and a satin rim.
            for (r, z, depth, part) in [(5.28, 0.0, 0.035, WELL), (5.05, -0.05, 0.21, SENSOR)] {
                slab(
                    mesh,
                    Vec2::splat(r),
                    r,
                    depth,
                    depth * 0.90,
                    top * offset(0.0, 0.0, z),
                    part,
                    part,
                    part,
                );
            }
        }
        Return => {
            let mark = top * offset(right, ROW * 0.5 - 3.25, 0.0);
            stroke(mesh, mark, &[(-1.9, 0.0), (1.65, 0.0), (1.65, 1.55)]);
            stroke(mesh, mark, &[(-0.68, 1.2), (-1.9, 0.0), (-0.68, -1.2)]);
        }
        Symbol("esc") => print(mesh, top, "esc", 2.85, left + 1.9, -3.94),
        Symbol("fn") => {
            print(mesh, top, "fn", 2.85, right - 0.64, -3.8);
            print(mesh, top, "\u{E00D}", 5.45, left + 0.95, -3.15);
        }
        Symbol("caps" | "shift") => {
            let x = if key.center.x > 0.0 { right - 1.2 } else { left + 1.2 };
            let mark = top * offset(x, -3.35, 0.0);
            stroke(
                mesh,
                mark,
                &[
                    (-1.85, 0.0),
                    (0.0, 1.8),
                    (1.85, 0.0),
                    (1.0, 0.0),
                    (1.0, -1.3),
                    (-1.0, -1.3),
                    (-1.0, 0.0),
                    (-1.85, 0.0),
                ],
            );
            if key.legend == Symbol("caps") {
                stroke(mesh, mark, &[(-1.0, -2.1), (1.0, -2.1)]);
                slab(
                    mesh,
                    Vec2::splat(0.63),
                    0.63,
                    0.045,
                    0.02,
                    top * offset(left, 4.32, 0.0),
                    RUBBER,
                    RUBBER,
                    RUBBER,
                );
            }
        }
        Symbol("tab") => {
            let mark = top * offset(left + 1.30, -3.7, 0.0);
            stroke(mesh, mark, &[(-1.9, 0.0), (1.2, 0.0)]);
            stroke(mesh, mark, &[(0.1, 1.2), (1.3, 0.0), (0.1, -1.2)]);
            stroke(mesh, mark, &[(1.8, -1.4), (1.8, 1.4)]);
        }
        Symbol("backspace" | "delete" | "clear") => {
            let mark = match key.legend {
                Symbol("backspace") => top * offset(right - 1.2, -3.35, 0.0),
                Symbol("delete") => top * Mat4::from_rotation_z(std::f32::consts::PI),
                _ => top,
            };
            let tip = if key.legend == Symbol("clear") { -1.55 } else { -2.6 };
            let corner = if key.legend == Symbol("clear") { -1.55 } else { -1.22 };
            stroke(
                mesh,
                mark,
                &[
                    (tip, 0.0),
                    (corner, 1.55),
                    (1.65, 1.55),
                    (1.65, -1.55),
                    (corner, -1.55),
                    (tip, 0.0),
                ],
            );
            stroke(mesh, mark, &[(-0.64, 0.68), (0.70, -0.68)]);
            stroke(mesh, mark, &[(-0.64, -0.68), (0.70, 0.68)]);
        }
        Symbol("calculator") => {
            stroke(
                mesh,
                top,
                &[(-1.4, -1.95), (1.4, -1.95), (1.4, 1.95), (-1.4, 1.95), (-1.4, -1.95)],
            );
            stroke(mesh, top, &[(-1.4, 0.48), (1.4, 0.48)]);
            for y in [-0.25, -1.18] {
                for x in [-0.82, 0.0, 0.82] {
                    stroke(mesh, top, &[(x - 0.1, y), (x + 0.1, y)]);
                }
            }
        }
        Symbol("home" | "end" | "page up" | "page down" | "enter") => {
            let mark = match key.legend {
                Symbol("enter") => top * offset(0.0, -ROW * 0.5 - 4.0, 0.0),
                Symbol("end" | "page down") => top * Mat4::from_rotation_z(std::f32::consts::PI),
                _ => top,
            };
            let enter = key.legend == Symbol("enter");
            let h = if enter { 0.35 } else { 1.35 };
            if !enter {
                stroke(mesh, mark, &[(0.0, -1.75), (0.0, h)]);
            }
            stroke(mesh, mark, &[(-1.2, h - 1.2), (0.0, h), (1.2, h - 1.2)]);
            if !matches!(key.legend, Symbol("page up" | "page down")) {
                stroke(mesh, mark, &[(-1.65, h + 0.54), (1.65, h + 0.54)]);
            }
        }
        Symbol(direction) => {
            let angle = match direction {
                "left" => 1.0,
                "down" => 2.0,
                "right" => 3.0,
                _ => 0.0,
            };
            let xf = top * Mat4::from_rotation_z(angle * FRAC_PI_2);
            let base = mesh.vertices.len() as u32;
            for p in [
                Vec3::new(0.0, 1.0, 0.0),
                Vec3::new(-0.86, -0.86, 0.0),
                Vec3::new(0.86, -0.86, 0.0),
            ] {
                mesh.vertices
                    .push(vertex(xf.transform_point3(p), xf.transform_vector3(Vec3::Z), INK));
            }
            mesh.indices.extend_from_slice(&[base, base + 1, base + 2]);
        }
    }
}

/// Level underside, four non-slip feet and a USB-C socket. Return the
/// inclined deck transform so the glass or key tops finish at the right height.
fn enclosure(mesh: &mut Mesh, origin: Vec3, unit: f32, half: Vec2, front: f32, rise: f32) -> Mat4 {
    let world =
        Mat4::from_translation(origin) * Mat4::from_rotation_x(-FRAC_PI_2) * Mat4::from_scale(Vec3::splat(unit));
    let slope = (BACK - front) / DEPTH;
    let deck_height = (BACK + front) * 0.5 - rise;
    let start = mesh.vertices.len();
    slab(
        mesh,
        half,
        CORNER,
        0.75,
        0.36,
        offset(0.0, 0.0, 1.65),
        ALUMINIUM,
        ALUMINIUM,
        ALUMINIUM,
    );
    // Stretch only the upper half of the shell so the underside stays flat.
    for v in &mut mesh.vertices[start..] {
        let mut p = Vec3::from(v.pos);
        let mut n = Vec3::from(v.normal);
        if p.z > 1.65 {
            p.z += deck_height - 2.4 + slope * p.y;
            n.y -= n.z * slope;
        }
        v.pos = world.transform_point3(p).to_array();
        v.normal = world.transform_vector3(n).normalize().to_array();
    }
    slab(
        mesh,
        half - Vec2::splat(0.65),
        CORNER - 0.65,
        0.24,
        0.2,
        world * offset(0.0, 0.0, 0.68),
        RUBBER,
        RUBBER,
        RUBBER,
    );
    for sx in [-1.0, 1.0] {
        for sy in [-1.0, 1.0] {
            let foot = world * offset(sx * (half.x - 10.0), sy * (half.y - 10.0), 0.23);
            slab(mesh, Vec2::splat(5.0), 5.0, 0.23, 0.18, foot, RUBBER, RUBBER, RUBBER);
        }
    }
    let rear = world * offset(0.0, half.y, 5.05) * Mat4::from_rotation_x(-FRAC_PI_2);
    slab(mesh, Vec2::new(4.57, 1.68), 1.65, 0.06, 0.04, rear, WELL, WELL, WELL);
    slab(
        mesh,
        Vec2::new(3.3, 0.36),
        0.33,
        0.05,
        0.035,
        rear * offset(0.0, 0.0, 0.1),
        RUBBER,
        RUBBER,
        RUBBER,
    );
    let switch = rear * offset(half.x - 10.5, 0.0, 0.0);
    slab(mesh, Vec2::new(3.3, 1.35), 1.35, 0.10, 0.08, switch, WELL, WELL, WELL);
    slab(
        mesh,
        Vec2::new(2.1, 1.17),
        1.16,
        0.39,
        0.22,
        switch * offset(1.0, 0.0, 0.35),
        ALUMINIUM,
        ALUMINIUM,
        ALUMINIUM,
    );

    world * offset(0.0, 0.0, deck_height) * Mat4::from_rotation_x(slope.atan())
}

pub(super) fn trackpad_half_width(layout: PropLayout) -> f32 {
    PAD_WIDTH * 0.5 * mm(layout)
}

/// MXKA3Z/A and MXK93Z/A. The frosted glass floats a hair above a
/// black gasket inside the narrow machined aluminium lip.
pub(super) fn add_trackpad(mesh: &mut Mesh, origin: Vec3, layout: PropLayout) -> Contact {
    let unit = mm(layout);
    let half = Vec2::new(PAD_WIDTH, DEPTH) * 0.5;
    let glass: Part = (super::STAGE_TRACKPAD, [0.0; 3], [0.0; 2]);
    let deck = enclosure(mesh, origin, unit, half, 4.9, 0.88);
    slab(
        mesh,
        half - Vec2::splat(0.63),
        CORNER - 0.63,
        0.09,
        0.06,
        deck * offset(0.0, 0.0, 0.08),
        WELL,
        WELL,
        WELL,
    );
    slab(
        mesh,
        half - Vec2::splat(0.88),
        CORNER - 0.88,
        0.37,
        0.28,
        deck * offset(0.0, 0.0, 0.51),
        glass,
        glass,
        glass,
    );
    Contact::new(origin, half * unit, 0.0, CORNER * unit, 0.93)
}

pub(super) fn add(mesh: &mut Mesh, origin: Vec3, layout_kind: PropLayout) -> Contact {
    let unit = mm(layout_kind);
    let half = Vec2::new(WIDTH, DEPTH) * 0.5;
    let deck = enclosure(mesh, origin, unit, half, FRONT, RISE);
    for key in layout() {
        let xf = deck * offset(key.center.x, key.center.y, 0.0);
        cap(mesh, xf, key);
        legend(mesh, xf * offset(0.0, 0.0, RISE + 0.07), key);
    }
    Contact::new(origin, half * unit, 0.0, CORNER * unit, 0.95)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn british_layout_has_separate_key_groups_and_iso_return() {
        let keys = layout();
        // 76 typing/function keys, 13 navigation keys, 22 in the numeric block including F16–F19.
        assert_eq!(keys.len(), 76 + 13 + 22);
        for label in [Touch, Return, Pair('£', '3'), Symbol("enter"), Function(19)] {
            assert_eq!(keys.iter().filter(|k| k.legend == label).count(), 1);
        }
        for (i, key) in keys.iter().enumerate() {
            let edge = key.center.abs() + key.half;
            assert!(edge.x < WIDTH * 0.5 && edge.y < DEPTH * 0.5);
            for other in &keys[..i] {
                let mut gap = (key.center - other.center).abs() - key.half - other.half;
                // Measure the actual narrow leg where the backslash sits in the notch.
                if key.legend == Return && other.legend == Pair('|', '\\') {
                    let edge = contour(*key)
                        .into_iter()
                        .filter(|(p, _)| p.y < 0.0)
                        .map(|(p, _)| p.x)
                        .fold(f32::INFINITY, f32::min);
                    gap.x = key.center.x + edge - (other.center.x + other.half.x);
                }
                assert!(gap.max_element() > 1.9, "{:?} overlaps {:?}", key.legend, other.legend);
            }
        }
    }

    #[test]
    fn printed_digits_face_the_camera() {
        let mut mesh = Mesh {
            vertices: vec![],
            indices: vec![],
        };
        print(&mut mesh, Mat4::IDENTITY, "5", 3.70, 0.0, 0.0);
        assert!(mesh.indices.chunks_exact(3).any(|tri| {
            let p = |i: usize| Vec3::from(mesh.vertices[tri[i] as usize].pos);
            (p(1) - p(0)).cross(p(2) - p(0)).z > 0.0
        }));
    }

    #[test]
    fn keyboard_is_seated_and_clear_of_trackpad() {
        for kind in [PropLayout::Desktop, PropLayout::DesktopXdr, PropLayout::DesktopImac] {
            let (mesh, lighting) = super::super::build_lit(true, kind, super::super::PROP_PERIPHERALS, 0.0, None);
            let [x, _, w, d] = lighting.contacts[3].bounds;
            let [pad, z, r, depth] = lighting.contacts[4].bounds;
            assert!((r * 2.0 / mm(kind) - 160.0).abs() < 0.01);
            assert_eq!(depth, d);
            assert_eq!(z, lighting.contacts[3].bounds[1]);
            assert!((w * 2.0 / mm(kind) - 418.7).abs() < 0.01);
            assert!((d * 2.0 / mm(kind) - 114.9).abs() < 0.01);
            assert!(x + w + 0.06 < pad - r);
            assert!(mesh.vertices.iter().any(|v| v.material == SENSOR.0));
            let mut isolated = Mesh {
                vertices: vec![],
                indices: vec![],
            };
            add(&mut isolated, Vec3::ZERO, kind);
            let heights = isolated.vertices.iter().map(|v| v.pos[1] / mm(kind));
            assert!(heights.clone().fold(f32::INFINITY, f32::min).abs() < 0.001);
            assert!((heights.fold(f32::NEG_INFINITY, f32::max) - BACK).abs() < 0.3);
        }
    }
}
