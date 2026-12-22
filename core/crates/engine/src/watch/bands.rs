//! Ultra 4 strap variants. Both render paths use the same case-independent palette.
use super::*;
use std::f32::consts::{PI, TAU};

#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) enum Family { Ocean, Alpine, Trail, Milanese }

impl WatchBand {
    pub(crate) fn resolved(self, black: bool) -> Self {
        match self {
            Self::Automatic if black => Self::OceanBlack,
            Self::Automatic => Self::OceanGrey,
            choice => choice,
        }
    }

    pub(crate) fn family(self) -> Family {
        use WatchBand::*;
        match self {
            Automatic | OceanGrey | OceanBlack | OceanKelp => Family::Ocean,
            AlpineDesert | AlpineOlive | AlpineBurgundy => Family::Alpine,
            TrailBurgundy | TrailUmber | TrailSand => Family::Trail,
            MilaneseNatural | MilaneseBlack => Family::Milanese,
        }
    }

    /// Body and selvedge in sRGB. The hardware on a textile strap matches the case.
    pub(crate) fn palette(self) -> ([f32; 3], [f32; 3]) {
        use WatchBand::*;
        match self {
            Automatic | OceanGrey => ([0.635, 0.65, 0.625], [0.0; 3]),
            OceanBlack => ([0.245, 0.263, 0.28], [0.0; 3]),
            OceanKelp => ([0.61, 0.635, 0.33], [0.0; 3]),
            AlpineDesert => ([0.73, 0.58, 0.42], [0.53, 0.37, 0.22]),
            AlpineOlive => ([0.32, 0.35, 0.23], [0.23, 0.26, 0.15]),
            AlpineBurgundy => ([0.45, 0.14, 0.19], [0.32, 0.10, 0.13]),
            TrailBurgundy => ([0.32, 0.065, 0.13], [0.86, 0.54, 0.12]),
            TrailUmber => ([0.29, 0.18, 0.15], [0.83, 0.36, 0.13]),
            TrailSand => ([0.77, 0.71, 0.60], [0.36, 0.39, 0.33]),
            MilaneseNatural => ([0.78, 0.75, 0.70], [0.55, 0.52, 0.47]),
            MilaneseBlack => ([0.28, 0.27, 0.26], [0.18, 0.18, 0.17]),
        }
    }
}

pub(super) fn build(mesh: &mut Mesh, d: &PhoneDims, metal: Part, choice: WatchBand, black: bool) {
    let choice = choice.resolved(black);
    let (body, edge) = choice.palette();
    let linear = crate::mesh::srgb_to_linear;
    let family = choice.family();
    if family == Family::Ocean {
        let rubber = match choice {
            WatchBand::OceanKelp => (MAT_PBR, linear(body), [0.0, 0.43]),
            WatchBand::OceanBlack => finish(DeviceColor::BlackTitanium, d.model).1,
            _ => finish(DeviceColor::NaturalTitanium, d.model).1,
        };
        return ultra4::ocean(mesh, d, metal, rubber);
    }

    let start = mesh.indices.len();
    let mm = spec(d.model).mm;
    let (lug, z) = loop_lug(d);
    let chain = family == Family::Milanese;
    let half = (d.half_w / mm * 0.58).min(if chain { 11.0 } else { 11.8 });
    let hardware = if chain { (ultra4::TITANIUM, linear(body), [0.91, 0.32]) } else { metal };
    // Distances around the wrist are measured in mm to keep woven detail
    // continuous across the faces and around the rolled edges.
    let point = |a: f32| {
        let p = loop_point(a, z);
        Vec3::new(0.0, p.x * if family == Family::Alpine { 0.963 } else { 1.0 }, p.y)
    };
    let frame = |a: f32| {
        let along = (point(a + 0.002) - point(a - 0.002)).normalize();
        Mat4::from_cols(Vec3::X.extend(0.0), along.extend(0.0), Vec3::X.cross(along).extend(0.0), point(a).extend(1.0))
    };
    let part = if chain { (MAT_PBR + 0.49, linear(body), [0.93, 0.34]) }
               else { (MAT_PBR + 0.47, linear(body), [0.0, 0.82]) };
    let offset = |xf: Mat4, x, y, h| xf * Mat4::from_translation(Vec3::new(x, y, h) * mm);
    let block = |mesh: &mut Mesh, xf, w, l, t: f32, r: f32, part| {
        slab(mesh, Vec2::new(w, l) * mm, r * mm, t * mm, (t * 0.7_f32).min(r) * mm, xf, part, part, part);
    };
    // Twin shoulders around a recessed crossbar. Wrap the webbing over the
    // bar instead of running its cut end straight into the case.
    let start_angle = lug + 0.19;
    let thickness = if chain { 0.72 } else { 0.88 };
    for (a, sign) in [(start_angle, -1.0), (TAU - start_angle, 1.0)] {
        let xf = frame(a);
        block(mesh, offset(xf, 0.0, sign * 4.3, 0.0), half + 2.0, 3.0, 1.35, 2.0, hardware);
        for side in [-1.0, 1.0] {
            block(mesh, offset(xf, side * (half + 1.05), sign * 1.95, 0.0), 1.04, 3.75, 1.48, 1.02, hardware);
        }
        block(mesh, xf, half + 1.0, 0.95, 0.94, 0.94, hardware);
        let base = mesh.vertices.len() as u32;
        for i in 0..=16 {
            let (s, c) = (PI * i as f32 / 16.0).sin_cos();
            let n = Vec3::new(0.0, sign * s, c);
            for x in [-half, half] {
                let pos = (Vec3::X * x + n * (thickness + 0.48)) * mm;
                let mut v = vertex(xf.transform_point3(pos), xf.transform_vector3(n), part);
                v.uv = [x, i as f32 * 0.26];
                mesh.vertices.push(v);
            }
        }
        skin(mesh, base, 17, 2, false);
    }

    // A sweep of a rounded rectangle. Separate rows along the sides pick out
    // the bound edges. On the Trail Loop two lighter threads flank each seam.
    let mut cross = outline(half, thickness, thickness * 0.94, 6);
    for sign in [-1.0, 1.0] {
        let at = cross.iter().position(|(p, _)| p.y * sign > thickness - 0.0001).unwrap() + 1;
        let seam: &[f32] = if family == Family::Trail {
            &[0.93, 1.05, 1.17, 1.35, 1.54, 1.69, 1.85, 2.04, 2.23, 2.44]
        } else {
            &[0.93, 1.05]
        };
        let right = seam.iter().map(|x| half - x);
        let points = right.clone().chain(right.rev().map(|x| -x));
        cross.splice(at..at, points.map(|x| (Vec2::new(sign * x, sign * thickness), Vec2::Y * sign)));
    }
    let base = mesh.vertices.len() as u32;
    let mut distance = 0.0;
    let mut last = point(start_angle);
    const ROWS: u32 = 256;
    for i in 0..=ROWS {
        let a = start_angle + (TAU - 2.0 * start_angle) * i as f32 / ROWS as f32;
        let xf = frame(a);
        distance += last.distance(point(a)) / mm;
        last = point(a);
        let end = i.min(ROWS - i) as f32;
        let wrap = 0.48 * (-end * 0.36).exp();
        for &(q, n) in &cross {
            let from_edge = half - q.x.abs();
            let color = match family {
                Family::Trail if from_edge < 1.12 => edge,
                Family::Trail if (from_edge - 1.35).abs() < 0.07 || (from_edge - 2.04).abs() < 0.07 => [0.85, 0.82, 0.77],
                _ if from_edge < 1.0 => edge,
                _ => body,
            };
            let pos = Vec3::new(q.x, 0.0, q.y * (1.0 + wrap / thickness));
            let normal = xf.transform_vector3(Vec3::new(n.x, 0.0, n.y));
            let lit = (1.0 - 0.33 * (-end * 0.19).exp()) * if q.y < 0.0 { 0.63 } else { 1.0 };
            let mut v = vertex(xf.transform_point3(pos * mm), normal, part);
            v.color = linear(color).map(|c| c * lit);
            v.uv = [q.x, distance];
            mesh.vertices.push(v);
        }
    }
    skin(mesh, base, ROWS + 1, cross.len() as u32, true);

    let back = frame(PI);
    match family {
        Family::Alpine => {
            // Each raised rung is a separate arch with an open side for the
            // hook. Sink both ends just into the continuous base webbing.
            let count = (distance / 6.4).round() as u32;
            let pitch = (TAU - 2.0 * start_angle) / count as f32;
            let section = outline(half - 0.78, 0.36, 0.35, 4);
            for rung in 0..count {
                let base = mesh.vertices.len() as u32;
                for i in 0..=16 {
                    let t = i as f32 / 16.0;
                    let a = start_angle + (rung as f32 + 0.035 + 0.93 * t) * pitch;
                    let xf = frame(a);
                    let h = 0.55 + 1.56 * (PI * t).sin();
                    let tilt = (0.8 * (PI * t).cos()).atan();
                    let bent = offset(xf, 0.0, 0.0, h) * Mat4::from_rotation_x(tilt);
                    for &(p, n) in &section {
                        let pos = bent.transform_point3(Vec3::new(p.x, 0.0, p.y) * mm);
                        let mut v = vertex(pos, bent.transform_vector3(Vec3::new(n.x, 0.0, n.y)), part);
                        v.uv = [p.x, t * 6.4];
                        v.color = v.color.map(|c| c * (0.48 + 0.66 * (PI * t).sin()));
                        mesh.vertices.push(v);
                    }
                }
                skin(mesh, base, 17, section.len() as u32, true);
            }
            // Titanium G-hook on the outside of the ladder.
            let hook = offset(back, 0.0, 0.0, 3.0);
            block(mesh, offset(hook, 0.0, -4.0, 0.0), half + 0.6, 1.35, 0.68, 1.2, metal);
            block(mesh, offset(hook, -half + 0.5, 0.0, 0.0), 1.1, 5.2, 0.68, 1.05, metal);
            block(mesh, offset(hook, -1.5, 4.0, 0.0), half - 1.0, 1.24, 0.68, 1.2, metal);
            block(mesh, offset(hook, half - 2.9, 2.8, 0.0), 1.15, 2.15, 0.68, 1.1, metal);
        }
        Family::Trail => {
            let tab = (MAT_PBR, linear(edge), [0.0, 0.83]);
            let cloth = (MAT_PBR, linear(body), [0.0, 0.83]);
            block(mesh, offset(back, 0.0, 0.0, 1.35), half - 0.3, 7.4, 0.76, 2.5, cloth);
            block(mesh, offset(back, 0.0, 5.0, 2.45), half * 0.69, 4.8, 0.51, 1.55, tab);
            for y in [1.3, 2.1] {
                block(mesh, offset(back, 0.0, y, 2.95), half * 0.58, 0.11, 0.09, 0.1, cloth);
            }
        }
        Family::Milanese => {
            // Split parachute buckle with pushers at the ends.
            let dark = (MAT_PBR, [0.011; 3], [0.72, 0.41]);
            block(mesh, offset(back, 0.0, 0.0, 0.68), half + 0.28, 5.4, 0.84, 1.1, dark);
            for sign in [-1.0, 1.0] {
                block(mesh, offset(back, 0.0, sign * 2.83, 1.25), half + 0.4, 2.72, 0.84, 0.76, hardware);
                block(mesh, offset(back, sign * (half + 0.45), 0.0, 1.16), 0.56, 1.6, 0.55, 0.52, hardware);
            }
        }
        Family::Ocean => unreachable!(),
    }
    orient(mesh, start);
}
