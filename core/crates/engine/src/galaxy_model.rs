//! Samsung's Galaxy S26 Ultra as a measured model (see `phone_model`, which places it, and
//! scripts/device-model/convert_galaxy.py, which packs it). The shape is Samsung's; the finishes
//! and the optics under its lenses are the drawn Galaxy's (`hardware`), so the two agree.

use glam::Vec3;

use crate::hardware::{self, Finish, GalaxyFinish};
use crate::mesh::{MAT_CUTOUT, MAT_GLASS, MAT_PBR};

/// The first of the classes that are a Galaxy's.
pub const FIRST: u32 = 20;
const FRAME: u32 = 20;
const ANTENNA: u32 = 21;
const RECESS: u32 = 22;
const BACK: u32 = 23;
const COLLAR: u32 = 24;
const BEVEL: u32 = 25;
const LENS: u32 = 26;
const DARK: u32 = 27;
const CONTACT: u32 = 28;
const MARK: u32 = 29;
const FRONT: u32 = 30;
const HOLE: u32 = 31;
const FRONT_LENS: u32 = 32;

/// Whether a part of `class` is left out: the maker's mark, or the front camera.
pub fn hidden(class: u32, logo: bool, hide_notch: bool) -> bool {
    (class == MARK && !logo) || (hide_notch && matches!(class, HOLE | FRONT_LENS))
}

/// A part's material, colour, pbr and uv. `uv` and `given` are the file's: the place across a
/// lens, and a lens's front element (its share of the glass, its coating's strength).
pub fn material(class: u32, f: &GalaxyFinish, uv: [f32; 2], given: [f32; 2]) -> (f32, Vec3, [f32; 2], [f32; 2]) {
    let paint = |p: &Finish| (p.kind, Vec3::from(p.color), p.pbr, [0.0, p.grain]);
    match class {
        FRAME => paint(&f.body),
        ANTENNA => (MAT_PBR, Vec3::from(f.body.color) * 0.72, [0.1, 0.42], [0.0; 2]),
        // The walls of the holes in the frame, which light hardly reaches.
        RECESS => (MAT_PBR, Vec3::from(f.body.color) * 0.5, [0.7, 0.5], [0.55, 0.0]),
        BACK => paint(&f.glass),
        COLLAR => paint(&f.collar),
        BEVEL => paint(&f.bevel),
        LENS => (hardware::STACK, Vec3::from(hardware::GALAXY_COATING) * given[1], [given[0], 0.0], uv),
        CONTACT => (MAT_PBR, Vec3::new(0.80, 0.59, 0.29), [0.86, 0.3], [0.5, 0.0]),
        // Glossier than the glass it's printed on, and a shade off it.
        MARK => (MAT_PBR, Vec3::from(f.glass.color) * 0.72, [0.35, 0.22], [0.0; 2]),
        FRONT => (MAT_GLASS, Vec3::X, [0.0; 2], [0.0; 2]),
        HOLE => (MAT_CUTOUT, Vec3::new(0.001, 0.0012, 0.0015), [0.0, 0.09], [0.0; 2]),
        FRONT_LENS => (MAT_CUTOUT, Vec3::new(0.0035, 0.005, 0.014), [0.0, 0.09], [0.0; 2]),
        _ => {
            debug_assert_eq!(class, DARK);
            (MAT_PBR, Vec3::splat(0.006), [0.0, 0.7], [0.5, 0.0])
        }
    }
}

