//! Procedural 3D architectural desk stages and curated designer-studio workspace props:
//! a thick chamfered tabletop, an optional bevelled desk mat directly beneath the device, a full
//! 360° enclosed architectural studio room, practical architectural desk lamp with warm glowing
//! diffuser, ribbed stoneware planter with sculptural multi-stem botanical foliage, gallery-framed
//! minimalist wall art, floating back-wall shelf with hardcover design books, and adaptive center
//! peripherals (wireless aluminium keyboard + glass trackpad + braided cable for desktop
//! setups, side trackpad for laptops, and a machined MagSafe stand with power cord for phones).
//!
//! Stage-local coordinates have `y = 0` as the exact resting surface the device (or stand base)
//! sits on, `x` right, `z` toward the camera. The shader (`fs_stage`) shades each part
//! procedurally in stage-local space so concrete pores, solid timber grain, acoustic wall slats,
//! botanical leaves, and metallic finishes stay razor-sharp at any zoom without UV stretching.

mod keyboard;

use crate::laptop::{slab, vertex, Part};
use crate::mesh::{Mesh, Vertex};
use glam::{Mat4, Vec2, Vec3};
use std::f32::consts::{FRAC_PI_2, PI, TAU};

/// Which 3D desk stage surrounds the device (`None` keeps the plain studio backdrop).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum Stage {
    #[default]
    None,
    /// Raw architectural cast concrete desk + board-formed concrete wall + warm window sunbeam.
    Concrete,
    /// Oiled dark American walnut desk + charcoal felt mat + vertical acoustic walnut slat wall.
    Walnut,
    /// Pale Scandinavian natural oak desk + airy daylight plaster wall + soft louver sunlight.
    Oak,
    /// Dark honed obsidian slate desk + matte black leather mat + fluted dark architectural wall.
    Obsidian,
    /// Sun-drenched golden-hour creative loft: warm smoked oak, plaster walls, brass lamp & blinds.
    Loft,
    /// Pro creator dark studio: matte charcoal desk, dual amber/indigo bias wash & warm desk lamp.
    Midnight,
}

impl Stage {
    pub fn code(self) -> f32 {
        match self {
            Stage::None => 0.0,
            Stage::Concrete => 1.0,
            Stage::Walnut => 2.0,
            Stage::Oak => 3.0,
            Stage::Obsidian => 4.0,
            Stage::Loft => 5.0,
            Stage::Midnight => 6.0,
        }
    }

    pub fn has_mat(self) -> bool {
        matches!(self, Stage::Walnut | Stage::Obsidian | Stage::Midnight)
    }

    pub fn is_active(self) -> bool {
        self != Stage::None
    }
}

/// Which lighting mood overrides the desk stage's time-of-day lighting (`Auto` uses each stage's signature look).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum StageMood {
    #[default]
    Auto,
    /// Crisp bright Scandinavian morning daylight + soft skylight louvers across any desk.
    Daylight,
    /// Warm amber golden-hour sunset blinds + warm filmic grade across any desk.
    GoldenHour,
    /// Cozy late-night creator studio: practical tungsten lamp spotlight + subtle wall bias wash.
    Night,
}

impl StageMood {
    pub fn code(self) -> f32 {
        match self {
            StageMood::Auto => 0.0,
            StageMood::Daylight => 1.0,
            StageMood::GoldenHour => 2.0,
            StageMood::Night => 3.0,
        }
    }
}

/// Bitmask controlling which individual studio prop groups are built on the 3D desk.
pub const PROP_PERIPHERALS: u32 = 1 << 0;
pub const PROP_LAMP: u32 = 1 << 1;
pub const PROP_PLANT: u32 = 1 << 2;
pub const PROP_WALL_ART: u32 = 1 << 3;
pub const PROP_ALL: u32 = PROP_PERIPHERALS | PROP_LAMP | PROP_PLANT | PROP_WALL_ART;

/// Quantized placement of a companion portrait phone docked on its own MagSafe stand beside the
/// primary desktop/laptop device (for paired "Ecosystem Desk" multi-device scenes).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct CompanionStand {
    pub x_milli: i32,
    pub z_milli: i32,
    pub puck_y_milli: i32,
    pub yaw_tenth_deg: i32,
    pub scale_milli: i32,
}

impl CompanionStand {
    pub fn new(x: f32, z: f32, puck_y: f32, yaw_deg: f32, scale: f32) -> Self {
        Self {
            x_milli: (x * 1000.0).round() as i32,
            z_milli: (z * 1000.0).round() as i32,
            puck_y_milli: (puck_y * 1000.0).round() as i32,
            yaw_tenth_deg: (yaw_deg * 10.0).round() as i32,
            scale_milli: (scale * 1000.0).round() as i32,
        }
    }

    /// Its round base on the desk.
    pub(crate) fn contact(&self) -> Contact {
        let (turn, scale) = ((self.yaw_tenth_deg as f32 / 10.0).to_radians(), self.scale_milli as f32 / 1000.0);
        let back = -0.18 * scale;
        let at = Vec3::new(self.x_milli as f32 / 1000.0 + back * turn.sin(), 0.0, self.z_milli as f32 / 1000.0 + back * turn.cos());
        Contact::disc(at, 0.42 * scale)
    }
}

/// Which workspace prop arrangement fits the active device.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum PropLayout {
    /// Clean architectural desk with no accessories.
    None,
    /// Room accents without a dedicated peripheral setup (watches, foldables, flat screens).
    Decor,
    /// Wireless aluminium keyboard + glass trackpad in front, studio lamp, botanical plant, cup, notebook, wall art/shelf.
    Desktop,
    /// The same desk for the Studio Display XDR, whose power cord runs back through the opening
    /// in its upright stand.
    DesktopXdr,
    /// The same desk for the iMac, whose power cord runs back through the opening in its stand.
    DesktopImac,
    /// Side glass trackpad + studio lamp, botanical plant, cup, wall art/shelf (leaves room for laptop base).
    Laptop,
    /// Same arrangement at the scale of the taller 16-inch lid.
    Laptop16,
    /// Machined aluminium MagSafe desk stand with braided USB-C cord + studio lamp, plant, cup, notebook, wall art/shelf.
    PhoneStand,
}

/// Height a portrait phone is lifted above the desk when resting on the MagSafe desk stand.
pub const MAGSAFE_LIFT: f32 = 0.28;

/// Stage material tags packed into `Vertex.material` for `fs_stage`.
pub const STAGE_DESK: f32 = 0.0;
pub const STAGE_WALL: f32 = 1.0;
pub const STAGE_MAT: f32 = 2.0;
pub const STAGE_TRIM: f32 = 3.0;
pub const STAGE_METAL: f32 = 4.0;
pub const STAGE_KEYCAP: f32 = 5.0;
pub const STAGE_TRACKPAD: f32 = 6.0;
pub const STAGE_CERAMIC: f32 = 7.0;
pub const STAGE_COFFEE: f32 = 8.0;
pub const STAGE_COASTER: f32 = 9.0;
pub const STAGE_CABLE: f32 = 10.0;
pub const STAGE_NOTEBOOK: f32 = 11.0;
pub const STAGE_PAGES: f32 = 12.0;
pub const STAGE_LAMP_SHADE: f32 = 13.0;
pub const STAGE_LAMP_GLOW: f32 = 14.0;
pub const STAGE_BRASS: f32 = 15.0;
pub const STAGE_PLANTER: f32 = 16.0;
pub const STAGE_FOLIAGE: f32 = 17.0;
pub const STAGE_ART: f32 = 18.0;
pub const STAGE_SHELF: f32 = 19.0;
pub const STAGE_STEM: f32 = 20.0;
pub const STAGE_INK: f32 = 21.0;

/// Thickness of the bevelled desk mat when present.
pub const MAT_HEIGHT: f32 = 0.014;
/// Distance from device origin back to the architectural studio wall.
pub const WALL_Z: f32 = -3.8;
/// Front edge of the desk slab (+z toward camera).
pub const DESK_FRONT_Z: f32 = 2.35;
/// Back edge of the desk slab (stops just in front of the wall to form an architectural shadow gap).
pub const DESK_BACK_Z: f32 = WALL_Z + 0.05;

/// Resting `y` surface at stage-local `(x, z)` so props on the mat sit at `0.0` while props outside
/// the mat sit cleanly on `desk_top_y` (`-MAT_HEIGHT`) with zero floating or z-fighting.
fn surface_y(x: f32, z: f32, with_mat: bool, mat_half_w: f32) -> f32 {
    if with_mat && x.abs() < mat_half_w - 0.05 && z > -0.94 && z < 1.26 {
        0.0
    } else if with_mat {
        -MAT_HEIGHT
    } else {
        0.0
    }
}

/// Keep the lamp and the narrow contact shadows tied to the cached mesh. The directional
/// shadow map supplies the longer shadows but can't resolve the gap under a thin object.
#[repr(C)]
#[derive(Clone, Copy, Default, bytemuck::Pod, bytemuck::Zeroable)]
pub(crate) struct Lighting {
    pub lamp: [f32; 4],
    pub lamp_direction: [f32; 4],
    pub contacts: [Contact; 8],
}

#[repr(C)]
#[derive(Clone, Copy, Default, bytemuck::Pod, bytemuck::Zeroable)]
pub(crate) struct Contact {
    bounds: [f32; 4], // centre x,z and half extents
    shape: [f32; 4],  // local x axis, corner radius and opacity
}

impl Contact {
    pub fn new(p: Vec3, half: Vec2, angle: f32, radius: f32, opacity: f32) -> Self {
        Self {
            bounds: [p.x, p.z, half.x, half.y],
            shape: [angle.cos(), -angle.sin(), radius, opacity],
        }
    }

    fn disc(p: Vec3, radius: f32) -> Self {
        Self::new(p, Vec2::splat(radius), 0.0, radius, 1.0)
    }
}

/// Follow the actual foot through placement, yaw and cuts. Fade out as soon as the
/// device lifts away from the desk. The dimensions match the plates in the device meshes.
pub(crate) fn device_contact(d: &crate::mesh::PhoneDims, model: Mat4, opacity: f32) -> Contact {
    use crate::mesh::DeviceSize;
    let (center, half) = if let Some(b) = d.base {
        (b.point(0.0, b.depth * 0.5, 1.0), Vec2::new(d.half_w, b.depth * 0.5))
    } else {
        let (z, w, depth) = match d.model {
            DeviceSize::Monitor => (-0.167, (d.half_w * 0.42).min(0.444), 0.351),
            DeviceSize::MonitorXdr => (d.half_depth - 0.271, (d.half_w * 0.6).min(0.282), 0.403),
            DeviceSize::Imac => (-0.180, 0.278, 0.319),
            size if size.watch() => (crate::watch::loop_lug(d).1, d.half_w * 0.60, 0.16),
            _ => return Contact::default(),
        };
        (Vec3::new(0.0, d.centre_y - d.half_h, z), Vec2::new(w, depth))
    };
    let p = model.transform_point3(center);
    let x = model.x_axis.truncate();
    let weight = opacity * (1.0 - p.y.abs() / 0.075).clamp(0.0, 1.0);
    Contact::new(p, half * x.length(), (-x.z).atan2(x.x), 0.035, weight)
}

const BOOK_ANGLE: f32 = -0.14;
const LAMP_HEAD: Vec3 = Vec3::new(0.36, 1.56, 0.34);
const LAMP_AIM: Vec3 = Vec3::new(0.95, 0.0, 0.90);

/// Builds the 3D stage geometry (`with_mat`: drops the tabletop by `MAT_HEIGHT` and lays the
/// bevelled desk mat on top so `y = 0` is always the exact surface the device rests on).
/// `prop_mask` selects individual studio prop groups (`PROP_ALL` for everything); `primary_x`
/// shifts center desktop peripherals/cable horizontally in multi-device setups; `companions`
/// docks an extra portrait phone on its own machined MagSafe stand on the same desk.
pub fn build(with_mat: bool, props: PropLayout, prop_mask: u32, primary_x: f32, companions: &[CompanionStand]) -> Mesh {
    build_lit(with_mat, props, prop_mask, primary_x, companions).0
}

pub(crate) fn build_lit(
    with_mat: bool, props: PropLayout, prop_mask: u32, primary_x: f32, companions: &[CompanionStand],
) -> (Mesh, Lighting) {
    let mut lighting = Lighting::default();
    let mut mesh = Mesh { vertices: Vec::new(), indices: Vec::new() };
    let desk_top_y = if with_mat { -MAT_HEIGHT } else { 0.0 };
    let desk_thick = 0.26;
    let desk_half_w = 13.0;
    let desk_depth = DESK_FRONT_Z - DESK_BACK_Z;
    let desk_center_z = (DESK_FRONT_Z + DESK_BACK_Z) * 0.5;

    let desk_part: Part = (STAGE_DESK, [0.0; 3], [0.0; 2]);
    let wall_part: Part = (STAGE_WALL, [0.0; 3], [0.0; 2]);
    let mat_part: Part = (STAGE_MAT, [0.0; 3], [0.0; 2]);
    let trim_part: Part = (STAGE_TRIM, [0.0; 3], [0.0; 2]);

    // 1. Architectural desk tabletop slab with a clean bevelled perimeter.
    let desk_xf = Mat4::from_translation(Vec3::new(0.0, desk_top_y - desk_thick * 0.5, desk_center_z))
        * Mat4::from_rotation_x(-FRAC_PI_2);
    slab(
        &mut mesh,
        Vec2::new(desk_half_w, desk_depth * 0.5),
        0.04,
        desk_thick * 0.5,
        0.022,
        desk_xf,
        desk_part,
        desk_part,
        desk_part,
    );

    // 2. Under-desk architectural apron so low camera angles never see bright void beneath the slab.
    let apron_h = 3.2;
    let apron_xf = Mat4::from_translation(Vec3::new(0.0, desk_top_y - desk_thick - apron_h * 0.5, desk_center_z - 0.55));
    push_box(&mut mesh, Vec3::new(desk_half_w - 0.6, apron_h * 0.5, desk_depth * 0.5 - 0.45), apron_xf, trim_part);

    // 3. Full 360-degree architectural studio enclosure (back, front, left & right walls + ceiling)
    //    so orbiting completely behind the device never exposes an open edge or flat backdrop.
    let room_half_w = 14.0;
    let front_wall_z = 11.5;
    let wall_lo_y = -6.0;
    let wall_hi_y = 12.0;
    // Back wall (-Z, facing +Z)
    push_quad(
        &mut mesh,
        Vec3::new(-room_half_w, wall_lo_y, WALL_Z),
        Vec3::new(room_half_w, wall_lo_y, WALL_Z),
        Vec3::new(room_half_w, wall_hi_y, WALL_Z),
        Vec3::new(-room_half_w, wall_hi_y, WALL_Z),
        Vec3::Z,
        wall_part,
    );
    // Front wall (+Z behind the camera, facing -Z, visible when orbiting 180° around the back)
    push_quad(
        &mut mesh,
        Vec3::new(room_half_w, wall_lo_y, front_wall_z),
        Vec3::new(-room_half_w, wall_lo_y, front_wall_z),
        Vec3::new(-room_half_w, wall_hi_y, front_wall_z),
        Vec3::new(room_half_w, wall_hi_y, front_wall_z),
        -Vec3::Z,
        wall_part,
    );
    // Left wall (-X, facing +X)
    push_quad(
        &mut mesh,
        Vec3::new(-room_half_w, wall_lo_y, front_wall_z),
        Vec3::new(-room_half_w, wall_lo_y, WALL_Z),
        Vec3::new(-room_half_w, wall_hi_y, WALL_Z),
        Vec3::new(-room_half_w, wall_hi_y, front_wall_z),
        Vec3::X,
        wall_part,
    );
    // Right wall (+X, facing -X)
    push_quad(
        &mut mesh,
        Vec3::new(room_half_w, wall_lo_y, WALL_Z),
        Vec3::new(room_half_w, wall_lo_y, front_wall_z),
        Vec3::new(room_half_w, wall_hi_y, front_wall_z),
        Vec3::new(room_half_w, wall_hi_y, WALL_Z),
        -Vec3::X,
        wall_part,
    );
    // Studio ceiling (+Y, facing -Y)
    push_quad(
        &mut mesh,
        Vec3::new(-room_half_w, wall_hi_y, WALL_Z),
        Vec3::new(room_half_w, wall_hi_y, WALL_Z),
        Vec3::new(room_half_w, wall_hi_y, front_wall_z),
        Vec3::new(-room_half_w, wall_hi_y, front_wall_z),
        -Vec3::Y,
        wall_part,
    );

    // 4. Optional sleek bevelled desk mat directly beneath the device (`y = -MAT_HEIGHT .. 0`).
    let laptop = matches!(props, PropLayout::Laptop | PropLayout::Laptop16);
    let mat_half_w = if laptop { 3.58 } else { 2.65 };
    if with_mat {
        let mat_half_d = 1.15;
        let mat_center_z = 0.16;
        let mat_xf = Mat4::from_translation(Vec3::new(0.0, -MAT_HEIGHT * 0.5, mat_center_z))
            * Mat4::from_rotation_x(-FRAC_PI_2);
        slab(
            &mut mesh,
            Vec2::new(mat_half_w, mat_half_d),
            0.075,
            MAT_HEIGHT * 0.5,
            0.0055,
            mat_xf,
            mat_part,
            mat_part,
            mat_part,
        );
    }

    // 5. Curated designer-studio props & architectural background accents tailored to the device.
    let show_periph = (prop_mask & PROP_PERIPHERALS) != 0;
    let show_lamp = (prop_mask & PROP_LAMP) != 0;
    let show_plant = (prop_mask & PROP_PLANT) != 0;
    let show_art = (prop_mask & PROP_WALL_ART) != 0;

    let at = |x, z| Vec3::new(x, surface_y(x, z, with_mat, mat_half_w), z);
    if props != PropLayout::None {
        // Both rear bases clear the back seam of the mat, including the wider laptop set.
        let (mut lamp, mut pot, scale, mut cup, cup_scale) = match props {
            PropLayout::Laptop | PropLayout::Laptop16 => (at(-2.46, -1.35), at(2.50, -1.39), 1.06, at(-2.26, -0.18), 1.18),
            PropLayout::PhoneStand => (at(-2.02, -1.32), at(2.08, -1.32), 0.96, at(-1.46, -0.04), 1.12),
            _ => (at(-2.22, -1.32), at(2.52, -1.36), 1.0, at(-1.76, 0.04), 1.0),
        };
        // Keep foliage clear of the companion's silhouette on the phone close-up,
        // and make room for the left-shifted main display under the lamp.
        for c in companions {
            pot.x = pot.x.max(c.x_milli as f32 / 1000.0 + 1.85);
        }
        // A phone moved left for a laptop beside it takes the lamp and cup along: they'd stand
        // between the two. (So does a laptop, whose base the cup stands right by.)
        let phone = props == PropLayout::PhoneStand;
        if !companions.is_empty() || phone {
            lamp.x += primary_x.min(0.0);
        }
        if phone || (!companions.is_empty() && laptop) {
            // (Onto the bare desk, once it's past the mat.)
            cup = at(cup.x + primary_x.min(0.0), cup.z);
        }
        if show_lamp {
            add_architectural_lamp(&mut mesh, lamp, scale);
            let axis = (LAMP_AIM - LAMP_HEAD).normalize();
            lighting.lamp_direction = axis.extend(0.0).to_array();
            lighting.lamp = (lamp + (LAMP_HEAD + axis * 0.27) * scale).extend(scale).to_array();
            lighting.contacts[0] = Contact::disc(lamp, 0.226 * scale);
        }
        if show_plant {
            add_botanical_planter(&mut mesh, pot, scale);
            lighting.contacts[1] = Contact::disc(pot, 0.19 * scale);
        }
        if show_art {
            add_studio_wall_accents(&mut mesh);
        }
        if show_periph && props != PropLayout::Decor {
            add_ceramic_cup(&mut mesh, cup, cup_scale);
            lighting.contacts[2] = Contact::disc(cup, 0.215 * cup_scale);
            if phone {
                let base = at(primary_x, 0.0);
                add_magsafe_stand_at(&mut mesh, base, MAGSAFE_LIFT + 1.0, 0.0, 1.0);
                lighting.contacts[3] = Contact::disc(base - Vec3::Z * 0.18, 0.42);
            } else if !laptop {
                let keyboard = at(primary_x - 0.18, 0.72);
                lighting.contacts[3] = keyboard::add(&mut mesh, keyboard, props);
                add_display_cable(&mut mesh, primary_x, props);
            }
            if !phone && (!laptop || companions.is_empty()) {
                let half = keyboard::trackpad_half_width(props);
                let pad = if laptop {
                    at(1.89 + half, 0.22)
                } else {
                    let [x, z, half_w, _] = lighting.contacts[3].bounds;
                    at(x + half_w + 0.11 + half, z)
                };
                lighting.contacts[4] = keyboard::add_trackpad(&mut mesh, pad, props);
            }
            if !laptop && companions.is_empty() {
                let (book, size) = if phone { (at(1.48, -0.04), 1.02) } else { (at(1.76, 0.02), 1.0) };
                add_notebook_and_pen(&mut mesh, book, size);
                lighting.contacts[5] = Contact::new(book, Vec2::new(0.28, 0.38) * size, BOOK_ANGLE, 0.012, 1.0);
            }
        }
    }

    // A MagSafe stand under each companion phone on multi-device desks (e.g. Ecosystem Desk).
    if show_periph {
        for (n, c) in companions.iter().enumerate() {
            let cx = c.x_milli as f32 / 1000.0;
            let cz = c.z_milli as f32 / 1000.0;
            let sy = surface_y(cx, cz, with_mat, mat_half_w);
            let puck_y = (c.puck_y_milli as f32 / 1000.0 - sy).max(0.35);
            let yaw = (c.yaw_tenth_deg as f32 / 10.0).to_radians();
            let scale = (c.scale_milli as f32 / 1000.0).clamp(0.35, 1.4);
            let base = Vec3::new(cx, sy, cz);
            add_magsafe_stand_at(&mut mesh, base, puck_y, yaw, scale);
            let offset = Mat4::from_rotation_y(yaw).transform_vector3(-Vec3::Z * 0.18 * scale);
            if n == 0 {
                lighting.contacts[6] = Contact::disc(base + offset, 0.42 * scale);
            }
        }
    }

    // Populate clean UVs while preserving custom UVs on keycaps, foliage blades, and gallery art.
    for v in &mut mesh.vertices {
        if (v.material - STAGE_MAT).abs() < 0.1 {
            v.uv = [mat_half_w, 1.15];
        } else if (v.material - STAGE_KEYCAP).abs() > 0.1
            && (v.material - STAGE_FOLIAGE).abs() > 0.1
            && (v.material - STAGE_ART).abs() > 0.1
        {
            v.uv = [v.pos[0], v.pos[2]];
        }
    }

    (mesh, lighting)
}

/// Sculptural cantilevered architectural desk lamp (weighted base, brass knuckle joint, matte
/// spun-metal conical shade, and recessed warm emissive bulb diffuser). Positioned on the rear
/// left of the desk so its practical warm light pools naturally across the workspace and edge of
/// the display.
fn add_architectural_lamp(mesh: &mut Mesh, origin: Vec3, scale: f32) {
    let shade: Part = (STAGE_LAMP_SHADE, [0.0; 3], [0.0; 2]);
    let glow: Part = (STAGE_LAMP_GLOW, [0.0; 3], [0.0; 2]);
    let brass: Part = (STAGE_BRASS, [0.0; 3], [0.0; 2]);
    let pad: Part = (STAGE_TRIM, [0.0; 3], [0.0; 2]);

    // 1. Weighted architectural cylinder base with subtle stepped brass collar.
    let base_r = 0.23 * scale;
    let base_h = 0.042 * scale;
    push_cylinder(mesh, origin + Vec3::new(0.0, 0.004 * scale, 0.0), base_r - 0.01 * scale, 0.008 * scale, 32, pad);
    let foot = Mat4::from_translation(origin + Vec3::Y * (0.008 * scale + base_h * 0.5))
        * Mat4::from_rotation_x(-FRAC_PI_2);
    slab(mesh, Vec2::splat(base_r), base_r, base_h * 0.5, 0.009 * scale, foot, shade, shade, shade);
    // Recessed brass dimmer with an inset cap.
    let dial = origin + Vec3::new(0.105, 0.054, 0.10) * scale;
    push_cylinder(mesh, dial, 0.031 * scale, 0.012 * scale, 28, brass);
    push_cylinder(mesh, dial + Vec3::Y * 0.006 * scale, 0.026 * scale, 0.005 * scale, 28, shade);
    let collar_y = origin.y + 0.008 * scale + base_h;
    push_cylinder(mesh, Vec3::new(origin.x, collar_y + 0.014 * scale, origin.z), 0.044 * scale, 0.028 * scale, 24, brass);

    // 2. Lower inclined stem rising slightly back-left to a machined brass elbow knuckle.
    let p_base = Vec3::new(origin.x, collar_y + 0.02 * scale, origin.z);
    let p_elbow = origin + Vec3::new(-0.14 * scale, 1.16 * scale, -0.12 * scale);
    let p_head = origin + LAMP_HEAD * scale;
    push_strut(mesh, p_base, p_elbow, 0.016 * scale, 16, shade);
    // Brass knuckle cylinder at elbow joint
    let knuckle_xf = Mat4::from_translation(p_elbow) * Mat4::from_rotation_x(FRAC_PI_2);
    push_cylinder_xf(mesh, knuckle_xf, 0.032 * scale, 0.062 * scale, 28, brass);
    push_cylinder_xf(mesh, knuckle_xf, 0.018 * scale, 0.067 * scale, 24, shade);
    // Upper cantilevered arm extending forward-right toward the desk workspace
    push_strut(mesh, p_elbow, p_head, 0.014 * scale, 16, shade);
    // Brass swivel joint right atop the shade
    push_cylinder(mesh, p_head, 0.028 * scale, 0.044 * scale, 20, brass);

    // 3. Conical spun-metal architectural shade aimed gently down and inward toward the desk.
    let aim_target = origin + LAMP_AIM * scale;
    let shade_axis = (p_head - aim_target).normalize(); // points UP along shade axis (toward swivel)
    let up_ref = if shade_axis.y.abs() > 0.98 { Vec3::Z } else { Vec3::Y };
    let right = up_ref.cross(shade_axis).normalize();
    let fwd = shade_axis.cross(right).normalize();
    let shade_rot = Mat4::from_cols(
        right.extend(0.0),
        shade_axis.extend(0.0),
        fwd.extend(0.0),
        Vec3::ZERO.extend(1.0),
    );
    let shade_top = p_head - shade_axis * (0.03 * scale);
    push_strut(mesh, p_head, shade_top, 0.019 * scale, 16, brass);
    let shade_xf = Mat4::from_translation(shade_top) * shade_rot;

    let shade_h = 0.25 * scale;
    let r_top = 0.055 * scale;
    let r_bot = 0.205 * scale;
    let wall_t = 0.009 * scale;
    let segs = 64u32;
    // Profile in shade-local space (y = 0 at top cap, y = -shade_h at open rim)
    let profile: [(f32, f32, f32, f32); 7] = [
        (0.002 * scale, 0.004 * scale, 0.0, 1.0),
        (r_top, 0.0, 0.45, 0.89),
        (r_top + 0.035 * scale, -0.04 * scale, 0.80, 0.60),
        (r_bot, -shade_h, 0.85, 0.52),
        (r_bot - wall_t * 0.5, -shade_h - 0.004 * scale, 0.0, -1.0),
        (r_bot - wall_t, -shade_h + 0.006 * scale, -0.85, -0.52),
        (r_top * 0.85, -0.04 * scale, -0.82, -0.57),
    ];
    let base_v = mesh.vertices.len() as u32;
    for &(rad, y, nr, ny) in &profile {
        for i in 0..segs {
            let a = i as f32 / segs as f32 * TAU;
            let (ca, sa) = (a.cos(), a.sin());
            let p_loc = Vec3::new(ca * rad, y, sa * rad);
            let n_loc = Vec3::new(ca * nr, ny, sa * nr).normalize();
            mesh.vertices.push(vertex(
                shade_xf.transform_point3(p_loc),
                shade_xf.transform_vector3(n_loc).normalize(),
                shade,
            ));
        }
    }
    for j in 0..(profile.len() as u32 - 1) {
        for i in 0..segs {
            let i1 = (i + 1) % segs;
            let a = base_v + j * segs + i;
            let b = base_v + j * segs + i1;
            let c = a + segs;
            let d = b + segs;
            mesh.indices.extend_from_slice(&[a, b, d, a, d, c]);
        }
    }

    // 4. Warm glowing frosted-glass bulb dome seated cleanly inside the shade mouth
    //    so eye-level camera shots catch an unmistakable warm tungsten glow + bloom halo.
    let diff_y = -shade_h * 0.86;
    let diff_r = r_bot * 0.72;
    let dome_rings: [(f32, f32, f32, f32); 4] = [
        (diff_r, diff_y + 0.004 * scale, 0.65, -0.76),
        (diff_r * 0.76, diff_y - 0.024 * scale, 0.50, -0.86),
        (diff_r * 0.40, diff_y - 0.048 * scale, 0.28, -0.96),
        (0.0, diff_y - 0.058 * scale, 0.0, -1.0),
    ];
    let db = mesh.vertices.len() as u32;
    for &(rad, y, nr, ny) in &dome_rings {
        for i in 0..segs {
            let a = i as f32 / segs as f32 * TAU;
            let p_loc = Vec3::new(a.cos() * rad, y, a.sin() * rad);
            let n_loc = Vec3::new(a.cos() * nr, ny, a.sin() * nr).normalize();
            mesh.vertices.push(vertex(shade_xf.transform_point3(p_loc), shade_xf.transform_vector3(n_loc).normalize(), glow));
        }
    }
    for j in 0..(dome_rings.len() as u32 - 1) {
        for i in 0..segs {
            let i1 = (i + 1) % segs;
            let a = db + j * segs + i;
            let b = db + j * segs + i1;
            let c = a + segs;
            let d = b + segs;
            mesh.indices.extend_from_slice(&[a, b, d, a, d, c]);
        }
    }
}

/// Ribbed architectural stoneware planter holding dark soil, gracefully arcing woody stems, and
/// 20 sculpted botanical leaves that cast natural shadows and soft telephoto bokeh.
fn add_botanical_planter(mesh: &mut Mesh, origin: Vec3, scale: f32) {
    let pot: Part = (STAGE_PLANTER, [0.0; 3], [0.0; 2]);
    let soil: Part = (STAGE_TRIM, [0.0; 3], [0.0; 2]);
    let stem: Part = (STAGE_STEM, [0.0; 3], [0.0; 2]);
    let leaf: Part = (STAGE_FOLIAGE, [0.0; 3], [0.0; 2]);

    // 1. Ribbed stoneware ceramic planter pot with subtle organic vertical fluting.
    let pot_h = 0.44 * scale;
    let r_bot = 0.19 * scale;
    let r_mid = 0.245 * scale;
    let r_top = 0.225 * scale;
    let wall_t = 0.022 * scale;
    let segs = 128u32;
    let profile = [
        (r_bot - 0.02 * scale, 0.0, 0.15, -0.98),
        (r_bot, 0.025 * scale, 0.96, -0.26),
        (r_mid - 0.009 * scale, pot_h * 0.39, 0.98, -0.19),
        (r_mid, pot_h * 0.58, 1.0, 0.0),
        (r_mid - 0.006 * scale, pot_h * 0.79, 0.99, 0.13),
        (r_top, pot_h - 0.015 * scale, 0.96, 0.26),
        (r_top - wall_t * 0.45, pot_h, 0.15, 0.98),
        (r_top - wall_t, pot_h - 0.018 * scale, -0.98, 0.15),
        (r_top - wall_t - 0.01 * scale, pot_h - 0.10 * scale, -1.0, 0.0),
    ];
    let base_v = mesh.vertices.len() as u32;
    for (j, &(rad, y, nr, ny)) in profile.iter().enumerate() {
        let flute_amp = if (1..=5).contains(&j) { 0.007 * scale } else { 0.0 };
        for i in 0..segs {
            let a = i as f32 / segs as f32 * TAU;
            let rib = (a * 16.0).cos() * flute_amp;
            let (ca, sa) = (a.cos(), a.sin());
            let r_eff = rad + rib;
            let pos = origin + Vec3::new(ca * r_eff, y, sa * r_eff);
            let tang_tilt = (a * 16.0).sin() * 16.0 * flute_amp / r_eff;
            let n = Vec3::new(ca * nr - sa * tang_tilt, ny, sa * nr + ca * tang_tilt).normalize();
            mesh.vertices.push(vertex(pos, n, pot));
        }
    }
    for j in 0..(profile.len() as u32 - 1) {
        for i in 0..segs {
            let i1 = (i + 1) % segs;
            let a = base_v + j * segs + i;
            let b = base_v + j * segs + i1;
            let c = a + segs;
            let d = b + segs;
            mesh.indices.extend_from_slice(&[a, d, b, a, c, d]);
        }
    }

    // Dark soil surface inside planter
    let soil_y = origin.y + pot_h - 0.055 * scale;
    push_disc_xz(mesh, Vec3::new(origin.x, soil_y, origin.z), r_top - wall_t - 0.002 * scale, 24, soil);

    // 2. Five gracefully curved woody stems rising out of the planter.
    //    Each stem carries 3-4 sculpted botanical leaves fanning outward organically.
    let branches: [(Vec3, Vec3, Vec3, f32); 5] = [
        // Central tall hero stem
        (Vec3::new(0.0, 0.0, 0.0), Vec3::new(-0.04, 0.48, 0.03), Vec3::new(-0.08, 0.98, 0.08), 0.013),
        // Left-reaching stem (frames right edge of monitor gently)
        (Vec3::new(-0.03, 0.0, 0.02), Vec3::new(-0.18, 0.36, 0.12), Vec3::new(-0.34, 0.72, 0.24), 0.011),
        // Right-outer balancing stem
        (Vec3::new(0.04, 0.0, -0.01), Vec3::new(0.20, 0.42, 0.04), Vec3::new(0.38, 0.82, 0.12), 0.011),
        // Rear tall stem (rich background silhouette & bokeh)
        (Vec3::new(0.02, 0.0, -0.04), Vec3::new(0.08, 0.52, -0.18), Vec3::new(0.16, 1.04, -0.32), 0.011),
        // Front low cascading stem
        (Vec3::new(-0.01, 0.0, 0.04), Vec3::new(0.08, 0.28, 0.20), Vec3::new(0.18, 0.54, 0.36), 0.010),
    ];

    let stem_base = Vec3::new(origin.x, soil_y - 0.02 * scale, origin.z);
    for (b_idx, &(p0, p1, p2, r_stem)) in branches.iter().enumerate() {
        let a = stem_base + p0 * scale;
        let b = stem_base + p1 * scale;
        let c = stem_base + p2 * scale;
        let m1 = quad_bezier(a, b, c, 0.36);
        let m2 = quad_bezier(a, b, c, 0.70);
        push_strut(mesh, a, m1, r_stem * scale, 10, stem);
        push_strut(mesh, m1, m2, r_stem * 0.84 * scale, 10, stem);
        push_strut(mesh, m2, c, r_stem * 0.65 * scale, 8, stem);

        // Attach 3-4 sculpted organic leaves along each stem + crown leaf at tip
        let leaf_specs: [(f32, f32, f32, f32, f32); 4] = match b_idx {
            0 => [
                (0.46, 0.40, 0.42, 0.30, 0.12),
                (0.68, 2.35, 0.38, 0.34, 0.13),
                (0.86, -1.25, 0.32, 0.31, 0.12),
                (1.00, 0.95, 0.24, 0.26, 0.10),
            ],
            1 => [
                (0.45, 2.60, 0.48, 0.32, 0.13),
                (0.72, 1.55, 0.42, 0.34, 0.13),
                (0.95, 2.95, 0.36, 0.28, 0.11),
                (0.60, -2.10, 0.50, 0.26, 0.10),
            ],
            2 => [
                (0.48, -0.35, 0.44, 0.33, 0.13),
                (0.75, 0.65, 0.38, 0.34, 0.13),
                (0.98, -0.75, 0.34, 0.29, 0.11),
                (0.62, 1.40, 0.46, 0.26, 0.10),
            ],
            3 => [
                (0.50, -1.80, 0.38, 0.34, 0.13),
                (0.76, -0.55, 0.34, 0.33, 0.12),
                (0.98, 2.10, 0.28, 0.29, 0.11),
                (0.64, 0.85, 0.40, 0.27, 0.10),
            ],
            _ => [
                (0.48, 0.85, 0.56, 0.30, 0.12),
                (0.76, -0.25, 0.52, 0.32, 0.13),
                (1.00, 0.45, 0.46, 0.27, 0.11),
                (0.62, 1.95, 0.58, 0.25, 0.10),
            ],
        };
        for &(t, yaw, pitch, len, width) in &leaf_specs {
            // Connect to the actual stem segments. Young leaves reach up
            // toward the light while the large lower leaves hang down.
            let attach = if t <= 0.36 {
                a.lerp(m1, t / 0.36)
            } else if t <= 0.70 {
                m1.lerp(m2, (t - 0.36) / 0.34)
            } else {
                m2.lerp(c, (t - 0.70) / 0.30)
            };
            let node = attach + Vec3::new(yaw.sin(), 0.72, yaw.cos()) * (0.061 * scale);
            push_strut(mesh, attach, node, 0.0046 * scale, 8, stem);
            let angle = pitch - 0.65 * t * t + 0.14 * (yaw * 3.0).sin();
            push_sculpted_leaf(mesh, node, yaw, angle, len * scale, width * scale, leaf);
        }
    }
}

fn quad_bezier(a: Vec3, b: Vec3, c: Vec3, t: f32) -> Vec3 {
    let it = 1.0 - t;
    a * (it * it) + b * (2.0 * it * t) + c * (t * t)
}

/// Sculpted double-sided arched botanical leaf blade (e.g. olive / ficus / magnolia leaf) with
/// central midrib trough, tapered petiole-to-tip silhouette, and UV encoding `(across, along)`
/// so `fs_stage` renders subtle vein relief & sunlit translucency.
fn push_sculpted_leaf(mesh: &mut Mesh, attach: Vec3, yaw: f32, pitch: f32, len: f32, max_w: f32, part: Part) {
    let xf = Mat4::from_translation(attach) * Mat4::from_rotation_y(yaw) * Mat4::from_rotation_x(pitch);
    let cols = 10usize;
    let rows = 16usize;

    let eval = |u: f32, v: f32| -> Vec3 {
        // Organic teardrop-lanceolate blade profile: narrow at base, lush at 40%, pointed tip
        // sin(pi) rounds slightly negative in f32. A fractional power would drop the tip.
        let w = (v * PI).sin().max(0.0).powf(0.78) * (1.0 - 0.18 * v) * max_w;
        let x = u * w + len * 0.11 * yaw.sin() * v * v;
        // Graceful downward droop arch along the leaf spine + gentle V-trough across midrib
        let droop = len * v * (0.49 - (0.65 + 0.12 * yaw.cos()) * v);
        let cup = (u.abs() * 0.20 + u * (yaw * 2.0 + v * 3.0).sin() * 0.28) * w;
        let y = droop + cup + u * u * w * 0.055 * (v * 17.0 + yaw).sin();
        let z = v * len;
        Vec3::new(x, y, z)
    };

    // Emit front (top) and back (underside) faces so leaves look solid from every orbit angle.
    for side in [1.0_f32, -1.0_f32] {
        let base = mesh.vertices.len() as u32;
        for r in 0..=rows {
            let v = r as f32 / rows as f32;
            for c in 0..=cols {
                let u = (c as f32 / cols as f32) * 2.0 - 1.0;
                let p = eval(u, v);
                let eps = 0.02;
                let pu = eval((u + eps).min(1.0), v) - eval((u - eps).max(-1.0), v);
                let pv = eval(u, (v + eps).min(1.0)) - eval(u, (v - eps).max(0.0));
                let mut n = pv.cross(pu).normalize_or_zero();
                if n.length_squared() < 1e-4 {
                    n = Vec3::Y;
                }
                if n.y < 0.0 {
                    n = -n;
                }
                let wp = xf.transform_point3(p + n * (side * 0.00055));
                let wn = xf.transform_vector3(n * side).normalize_or_zero();
                let mut vert = vertex(wp, wn, part);
                vert.uv = [u * 0.5 + 0.5, v];
                mesh.vertices.push(vert);
            }
        }
        let stride = (cols + 1) as u32;
        for r in 0..rows as u32 {
            for c in 0..cols as u32 {
                let a = base + r * stride + c;
                let b = a + 1;
                let d = a + stride;
                let e = d + 1;
                if side > 0.0 {
                    mesh.indices.extend_from_slice(&[a, d, b, b, d, e]);
                } else {
                    mesh.indices.extend_from_slice(&[a, b, d, b, e, d]);
                }
            }
        }
    }
}

/// Curated back-wall studio elements (`z ≈ WALL_Z`): a gallery-framed minimalist architectural art
/// print on the left and a slim floating timber/slate shelf with stacked hardcover design books &
/// sculpted ceramic vessel on the right. Positioned cleanly outside the center display silhouette
/// so they enrich wide establishing shots and melt into creamy photographic bokeh on close-ups.
fn add_studio_wall_accents(mesh: &mut Mesh) {
    let frame: Part = (STAGE_TRIM, [0.0; 3], [0.0; 2]);
    let mat_board: Part = (STAGE_PAGES, [0.0; 3], [0.0; 2]);
    let art: Part = (STAGE_ART, [0.0; 3], [0.0; 2]);
    let shelf: Part = (STAGE_SHELF, [0.0; 3], [0.0; 2]);
    let cover: Part = (STAGE_NOTEBOOK, [0.0; 3], [0.0; 2]);
    let ceramic: Part = (STAGE_CERAMIC, [0.0; 3], [0.0; 2]);
    let brass: Part = (STAGE_BRASS, [0.0; 3], [0.0; 2]);

    // 1. Minimalist Gallery Art Print mounted on the back wall (upper-left studio third).
    let art_c = Vec3::new(-2.65, 2.46, WALL_Z + 0.01);
    let fw = 0.57; // half width (1.24 wide)
    let fh = 0.75; // half height (1.64 tall)
    let f_thick = 0.042;
    let f_depth = 0.055;
    // Outer frame rails (top, bottom, left, right)
    push_box(mesh, Vec3::new(fw, f_thick * 0.5, f_depth * 0.5), Mat4::from_translation(art_c + Vec3::new(0.0, fh - f_thick * 0.5, f_depth * 0.5)), frame);
    push_box(mesh, Vec3::new(fw, f_thick * 0.5, f_depth * 0.5), Mat4::from_translation(art_c + Vec3::new(0.0, -fh + f_thick * 0.5, f_depth * 0.5)), frame);
    push_box(mesh, Vec3::new(f_thick * 0.5, fh - f_thick, f_depth * 0.5), Mat4::from_translation(art_c + Vec3::new(-fw + f_thick * 0.5, 0.0, f_depth * 0.5)), frame);
    push_box(mesh, Vec3::new(f_thick * 0.5, fh - f_thick, f_depth * 0.5), Mat4::from_translation(art_c + Vec3::new(fw - f_thick * 0.5, 0.0, f_depth * 0.5)), frame);
    // Warm museum cream mat board backing inside frame
    let mat_w = fw - f_thick;
    let mat_h = fh - f_thick;
    push_quad(
        mesh,
        art_c + Vec3::new(-mat_w, -mat_h, 0.018),
        art_c + Vec3::new(mat_w, -mat_h, 0.018),
        art_c + Vec3::new(mat_w, mat_h, 0.018),
        art_c + Vec3::new(-mat_w, mat_h, 0.018),
        Vec3::Z,
        mat_board,
    );
    // Recessed minimalist architectural artwork quad with explicit [0..1] UVs
    let pw = mat_w - 0.11;
    let ph = mat_h - 0.13;
    let ab = mesh.vertices.len() as u32;
    let art_pts = [
        (art_c + Vec3::new(-pw, -ph, 0.023), [0.0, 0.0]),
        (art_c + Vec3::new(pw, -ph, 0.023), [1.0, 0.0]),
        (art_c + Vec3::new(pw, ph, 0.023), [1.0, 1.0]),
        (art_c + Vec3::new(-pw, ph, 0.023), [0.0, 1.0]),
    ];
    for (p, uv) in art_pts {
        let mut v = vertex(p, Vec3::Z, art);
        v.uv = uv;
        mesh.vertices.push(v);
    }
    mesh.indices.extend_from_slice(&[ab, ab + 1, ab + 2, ab, ab + 2, ab + 3]);

    // 2. Slim floating architectural wall shelf on the upper-right third.
    let shelf_x = 3.10;
    let shelf_y = 1.83;
    let shelf_hw = 0.74;
    let shelf_hd = 0.18;
    let shelf_ht = 0.026;
    let shelf_z = WALL_Z + shelf_hd + 0.005;
    let shelf_xf = Mat4::from_translation(Vec3::new(shelf_x, shelf_y, shelf_z)) * Mat4::from_rotation_x(-FRAC_PI_2);
    slab(mesh, Vec2::new(shelf_hw, shelf_hd), 0.012, shelf_ht, 0.004, shelf_xf, shelf, shelf, shelf);

    let shelf_top = shelf_y + shelf_ht;
    // Stack of 3 hardcover architecture monographs resting neatly on the left side of the shelf
    let books: [(f32, f32, f32, f32); 3] = [
        (0.28, 0.15, 0.046, 0.03),
        (0.25, 0.14, 0.040, -0.05),
        (0.22, 0.13, 0.036, 0.08),
    ];
    let mut by = shelf_top;
    for (i, &(bw, bd, bh, ang)) in books.iter().enumerate() {
        let bx = shelf_x - 0.34;
        let xf = Mat4::from_translation(Vec3::new(bx, by + bh * 0.5, shelf_z + 0.01)) * Mat4::from_rotation_y(ang);
        let p = if i == 1 { mat_board } else { cover };
        push_box(mesh, Vec3::new(bw, bh * 0.5, bd), xf, p);
        by += bh;
    }
    // Small brass sculptural sphere paperweight atop the book stack
    push_cylinder(mesh, Vec3::new(shelf_x - 0.34, by + 0.045, shelf_z + 0.01), 0.052, 0.09, 20, brass);

    // Tall minimalist ceramic sculptural vase on the right side of the shelf
    let vx = shelf_x + 0.36;
    let vz = shelf_z - 0.01;
    let segs = 28u32;
    let vase_profile: [(f32, f32); 6] = [
        (0.068, 0.0),
        (0.096, 0.10),
        (0.108, 0.22),
        (0.068, 0.34),
        (0.048, 0.42),
        (0.054, 0.48),
    ];
    let vb = mesh.vertices.len() as u32;
    for &(rad, y) in &vase_profile {
        for i in 0..segs {
            let a = i as f32 / segs as f32 * TAU;
            let (ca, sa) = (a.cos(), a.sin());
            let pos = Vec3::new(vx + ca * rad, shelf_top + y, vz + sa * rad);
            mesh.vertices.push(vertex(pos, Vec3::new(ca, 0.12, sa).normalize(), ceramic));
        }
    }
    for j in 0..(vase_profile.len() as u32 - 1) {
        for i in 0..segs {
            let i1 = (i + 1) % segs;
            let a = vb + j * segs + i;
            let b = vb + j * segs + i1;
            let c = a + segs;
            let d = b + segs;
            mesh.indices.extend_from_slice(&[a, d, b, a, c, d]);
        }
    }
}

/// Cylindrical rod/strut connecting two 3D points smoothly.
fn push_strut(mesh: &mut Mesh, a: Vec3, b: Vec3, radius: f32, segs: u32, part: Part) {
    let dir = b - a;
    let len = dir.length();
    if len < 1e-5 {
        return;
    }
    let y_axis = dir / len;
    let ref_v = if y_axis.y.abs() > 0.98 { Vec3::X } else { Vec3::Y };
    let x_axis = ref_v.cross(y_axis).normalize();
    let z_axis = x_axis.cross(y_axis).normalize();
    let rot = Mat4::from_cols(
        x_axis.extend(0.0),
        y_axis.extend(0.0),
        z_axis.extend(0.0),
        Vec3::ZERO.extend(1.0),
    );
    let xf = Mat4::from_translation((a + b) * 0.5) * rot;
    push_cylinder_xf(mesh, xf, radius, len, segs, part);
}

/// Minimal architectural matte ceramic espresso/coffee vessel on a bevelled coaster.
fn add_ceramic_cup(mesh: &mut Mesh, origin: Vec3, scale: f32) {
    let coaster: Part = (STAGE_COASTER, [0.0; 3], [0.0; 2]);
    let ceramic: Part = (STAGE_CERAMIC, [0.0; 3], [0.0; 2]);
    let coffee: Part = (STAGE_COFFEE, [0.0; 3], [0.0; 2]);

    // Circular cork/stone coaster sitting flat at `origin.y`.
    let coaster_h = 0.014 * scale;
    let coaster_xf = Mat4::from_translation(origin + Vec3::Y * (coaster_h * 0.5))
        * Mat4::from_rotation_x(-FRAC_PI_2);
    let radius = 0.215 * scale;
    slab(mesh, Vec2::splat(radius), radius, coaster_h * 0.5, 0.003 * scale, coaster_xf, coaster, coaster, coaster);

    // Minimalist tapered matte ceramic vessel (outer wall, rounded lip, inner cavity).
    let base_y = origin.y + coaster_h;
    let cup_h = 0.34 * scale;
    let r_bot = 0.145 * scale;
    let r_top = 0.162 * scale;
    let wall_t = 0.018 * scale;
    let segs = 80u32;

    let coffee_y = base_y + cup_h - 0.041 * scale;
    let profile = [
        (r_bot - 0.014 * scale, base_y, 0.2, -0.98),
        (r_bot - 0.005 * scale, base_y + 0.004 * scale, 0.76, -0.65),
        (r_bot, base_y + 0.016 * scale, 0.97, -0.24),
        (r_bot + 0.009 * scale, base_y + cup_h * 0.31, 0.998, -0.07),
        (r_top, base_y + cup_h - 0.010 * scale, 0.99, -0.03),
        (r_top - wall_t * 0.08, base_y + cup_h - 0.004 * scale, 0.82, 0.57),
        (r_top - wall_t * 0.25, base_y + cup_h, 0.35, 0.94),
        (r_top - wall_t * 0.75, base_y + cup_h, -0.35, 0.94),
        (r_top - wall_t * 0.92, base_y + cup_h - 0.004 * scale, -0.82, 0.57),
        (r_top - wall_t, base_y + cup_h - 0.012 * scale, -0.99, 0.10),
        (r_top - wall_t - 0.006 * scale, coffee_y - 0.02 * scale, -1.0, 0.0),
    ];
    let base_v = mesh.vertices.len() as u32;
    for &(rad, y, nr, ny) in &profile {
        for i in 0..segs {
            let a = i as f32 / segs as f32 * TAU;
            let (ca, sa) = (a.cos(), a.sin());
            let pos = Vec3::new(origin.x + ca * rad, y, origin.z + sa * rad);
            let n = Vec3::new(ca * nr, ny, sa * nr).normalize();
            mesh.vertices.push(vertex(pos, n, ceramic));
        }
    }
    for j in 0..(profile.len() as u32 - 1) {
        for i in 0..segs {
            let i1 = (i + 1) % segs;
            let a = base_v + j * segs + i;
            let b = base_v + j * segs + i1;
            let c = a + segs;
            let d = b + segs;
            mesh.indices.extend_from_slice(&[a, d, b, a, c, d]);
        }
    }

    // Dark glossy espresso meniscus inside the cup.
    push_disc_xz(mesh, Vec3::new(origin.x, coffee_y, origin.z), r_top - wall_t, segs, coffee);

    // Clean architectural C-handle angled subtly toward the left-back (-145 deg).
    let handle_ang = -2.92_f32;
    let h_xf = Mat4::from_translation(Vec3::new(origin.x, base_y + cup_h * 0.52, origin.z))
        * Mat4::from_rotation_y(handle_ang);
    let h_r = 0.09 * scale;
    let tube_r = 0.016 * scale;
    let arc_segs = 32u32;
    let ring_segs = 16u32;
    let hb = mesh.vertices.len() as u32;
    for i in 0..=arc_segs {
        let u = i as f32 / arc_segs as f32;
        let phi = (u - 0.5) * PI;
        let center = Vec3::new(r_top - 0.019 * scale + phi.cos() * h_r, phi.sin() * h_r * 1.08, 0.0);
        let radial = Vec3::new(phi.cos(), phi.sin(), 0.0).normalize();
        for j in 0..ring_segs {
            let th = j as f32 / ring_segs as f32 * TAU;
            let n_loc = (radial * th.cos() + Vec3::Z * th.sin()).normalize();
            let p_loc = center + n_loc * tube_r * (1.0 + 0.46 * phi.sin().powi(8));
            mesh.vertices.push(vertex(h_xf.transform_point3(p_loc), h_xf.transform_vector3(n_loc), ceramic));
        }
    }
    for i in 0..arc_segs {
        for j in 0..ring_segs {
            let j1 = (j + 1) % ring_segs;
            let a = hb + i * ring_segs + j;
            let b = hb + i * ring_segs + j1;
            let c = a + ring_segs;
            let d = b + ring_segs;
            mesh.indices.extend_from_slice(&[a, d, b, a, c, d]);
        }
    }
}

/// Machined aluminium MagSafe desk stand placed at `origin` with yaw `yaw_rad` and scale `scale`,
/// cradling a portrait phone whose center sits `puck_y` above `origin.y`, complete with weighted
/// base, rear hinge knuckle, and braided USB-C charging cord running cleanly toward the back wall.
fn add_magsafe_stand_at(mesh: &mut Mesh, origin: Vec3, puck_y: f32, yaw_rad: f32, scale: f32) {
    let metal: Part = (STAGE_METAL, [0.0; 3], [0.0; 2]);
    let pad: Part = (STAGE_TRIM, [0.0; 3], [0.0; 2]);
    let puck_face: Part = (STAGE_KEYCAP, [0.0; 3], [0.0; 2]);
    let cable: Part = (STAGE_CABLE, [0.0; 3], [0.0; 2]);

    let root = Mat4::from_translation(origin) * Mat4::from_rotation_y(yaw_rad);

    // 1. Weighted circular anodized aluminium base sitting dead-flat at `origin.y`.
    let base_h = 0.036 * scale;
    let base_r = 0.42 * scale;
    let base_z = -0.18 * scale;
    push_cylinder_xf(mesh, root * Mat4::from_translation(Vec3::new(0.0, 0.005 * scale, base_z)), base_r - 0.014 * scale, 0.010 * scale, 36, pad);
    push_cylinder_xf(mesh, root * Mat4::from_translation(Vec3::new(0.0, (0.008 + 0.018) * scale, base_z)), base_r, base_h, 44, metal);

    // 2. Circular MagSafe charger puck seated flush against the back of the phone (`z ≈ -0.059 * scale`).
    let puck_front_z = -0.059 * scale;
    let puck_t = 0.044 * scale;
    let puck_center_z = puck_front_z - puck_t * 0.5;
    let puck_xf = root * Mat4::from_translation(Vec3::new(0.0, puck_y, puck_center_z)) * Mat4::from_rotation_x(FRAC_PI_2);
    push_cylinder_xf(mesh, puck_xf, 0.235 * scale, puck_t, 36, metal);
    // Thin matte silicone front pad cushioning the phone's back glass.
    let face_xf = root * Mat4::from_translation(Vec3::new(0.0, puck_y, puck_front_z - 0.004 * scale)) * Mat4::from_rotation_x(FRAC_PI_2);
    push_cylinder_xf(mesh, face_xf, 0.222 * scale, 0.008 * scale, 32, puck_face);

    // 3. Machined hinge collar & cylindrical tilt barrel joining the rear of the puck to the stem.
    let knuckle_z = puck_front_z - puck_t - 0.044 * scale;
    let collar_z = (puck_front_z - puck_t + knuckle_z) * 0.5;
    let collar_xf = root * Mat4::from_translation(Vec3::new(0.0, puck_y, collar_z));
    push_box(mesh, Vec3::new(0.058 * scale, 0.036 * scale, 0.032 * scale), collar_xf, metal);
    let barrel_xf = root * Mat4::from_translation(Vec3::new(0.0, puck_y, knuckle_z)) * Mat4::from_rotation_z(FRAC_PI_2);
    push_cylinder_xf(mesh, barrel_xf, 0.038 * scale, 0.145 * scale, 24, metal);

    // 4. Sleek angled machined aluminium stem running solidly from inside the base straight into
    //    the centre of the hinge barrel (`R_x(+a)` maps `+Y -> (0, cos a, sin a)`).
    let stem_bot = Vec3::new(0.0, 0.024 * scale, base_z - 0.08 * scale);
    let stem_top = Vec3::new(0.0, puck_y, knuckle_z);
    let stem_vec = stem_top - stem_bot;
    let stem_len = stem_vec.length();
    let stem_mid = (stem_bot + stem_top) * 0.5;
    let stem_ang = stem_vec.z.atan2(stem_vec.y);
    let stem_xf = root * Mat4::from_translation(stem_mid) * Mat4::from_rotation_x(stem_ang);
    slab(mesh, Vec2::new(0.068 * scale, stem_len * 0.5), 0.012 * scale, 0.018 * scale, 0.005 * scale, stem_xf, metal, metal, metal);

    // 5. Braided USB-C charging cord exiting cleanly from the rear edge of the weighted base.
    let p0 = root.transform_point3(Vec3::new(0.0, 0.020 * scale, base_z - base_r + 0.02 * scale));
    let p1 = root.transform_point3(Vec3::new(0.0, 0.012 * scale, base_z - base_r - 0.22 * scale));
    let p2 = Vec3::new((p1.x + origin.x) * 0.5, origin.y + 0.011 * scale, p1.z.min(-1.10) - 0.45);
    let p3 = Vec3::new(p2.x, origin.y + 0.011 * scale, WALL_Z + 0.06);
    push_cable_curve(mesh, &[p0, p1, p2, p3], 0.010 * scale.max(0.75), cable);
}

/// Minimalist hardbound linen/leather studio notebook + brushed metallic pen resting at a natural angle.
fn add_notebook_and_pen(mesh: &mut Mesh, origin: Vec3, scale: f32) {
    let cover: Part = (STAGE_NOTEBOOK, [0.0; 3], [0.0; 2]);
    let pages: Part = (STAGE_PAGES, [0.0; 3], [0.0; 2]);
    let metal: Part = (STAGE_METAL, [0.0; 3], [0.0; 2]);
    let trim: Part = (STAGE_TRIM, [0.0; 3], [0.0; 2]);

    let hw = 0.28 * scale;
    let hd = 0.38 * scale;
    let thick = 0.036 * scale;
    let cover_t = 0.0055 * scale;
    let root = Mat4::from_translation(origin) * Mat4::from_rotation_y(BOOK_ANGLE);

    // Bottom cover
    let bot_xf = root * Mat4::from_translation(Vec3::new(0.0, cover_t * 0.5, 0.0)) * Mat4::from_rotation_x(-FRAC_PI_2);
    slab(mesh, Vec2::new(hw, hd), 0.012 * scale, cover_t * 0.5, 0.0018 * scale, bot_xf, cover, cover, cover);

    // Cream paper page block slightly inset from front, right, and top/bottom edges
    let page_h = thick - cover_t * 2.0;
    let page_xf = root * Mat4::from_translation(Vec3::new(-0.004 * scale, cover_t + page_h * 0.5, 0.0));
    slab(mesh, Vec2::new(hw - 0.009 * scale, hd - 0.009 * scale), 0.011 * scale,
        page_h * 0.5, 0.001 * scale, page_xf * Mat4::from_rotation_x(-FRAC_PI_2), pages, pages, pages);

    // Top cover
    let top_xf = root * Mat4::from_translation(Vec3::new(0.0, thick - cover_t * 0.5, 0.0)) * Mat4::from_rotation_x(-FRAC_PI_2);
    slab(mesh, Vec2::new(hw, hd), 0.012 * scale, cover_t * 0.5, 0.0018 * scale, top_xf, cover, cover, cover);

    // Bound spine along the left edge (-X)
    let spine_xf = root * Mat4::from_translation(Vec3::new(-hw + cover_t * 0.5, thick * 0.5, 0.0));
    push_box(mesh, Vec3::new(cover_t * 0.65, thick * 0.5, hd - 0.004 * scale), spine_xf, cover);

    // Subtle woven elastic closure band near the right edge (+X)
    let band_xf = root * Mat4::from_translation(Vec3::new(hw - 0.055 * scale, thick + 0.0015 * scale, 0.0));
    push_box(mesh, Vec3::new(0.014 * scale, 0.002 * scale, hd + 0.001 * scale), band_xf, trim);

    for side in [-1.0, 1.0] {
        let band_end = root * Mat4::from_translation(Vec3::new(hw - 0.055 * scale, thick * 0.50, hd * side));
        push_box(mesh, Vec3::new(0.014 * scale, thick * 0.50, 0.001 * scale), band_end, trim);
    }
    // A narrow grosgrain bookmark protruding from between the pages.
    let ribbon = root * Mat4::from_translation(Vec3::new(-0.135, 0.017, 0.397) * scale)
        * Mat4::from_rotation_y(-0.12) * Mat4::from_rotation_x(0.29);
    push_box(mesh, Vec3::new(0.013, 0.001, 0.030) * scale, ribbon, cover);

    // Sleek machined metallic pen resting diagonally across the notebook cover.
    let pen_r = 0.018 * scale;
    let pen_len = 0.44 * scale;
    let pen_xf = root
        * Mat4::from_translation(Vec3::new(-0.02 * scale, thick + pen_r, 0.02 * scale))
        * Mat4::from_rotation_y(0.32)
        * Mat4::from_rotation_x(FRAC_PI_2);
    push_cylinder_xf(mesh, pen_xf, pen_r, pen_len, 18, metal);
    // Pocket clip, brass barrel ring and dark nib.
    let clip = pen_xf * Mat4::from_translation(Vec3::new(0.0, -0.155, -0.022) * scale);
    push_box(mesh, Vec3::new(0.005, 0.054, 0.004) * scale, clip, metal);
    let ring = pen_xf * Mat4::from_translation(Vec3::Y * 0.16 * scale);
    push_cylinder_xf(mesh, ring, pen_r * 1.06, 0.008 * scale, 18, (STAGE_BRASS, [0.0; 3], [0.0; 2]));
    let brass: Part = (STAGE_BRASS, [0.0; 3], [0.0; 2]);
    let along = |y| pen_xf * Mat4::from_translation(Vec3::Y * (y * scale));
    push_cylinder_xf(mesh, along(-0.226), 0.011 * scale, 0.016 * scale, 24, brass);
    for i in 0..5 {
        push_cylinder_xf(mesh, along(0.177 + i as f32 * 0.008), pen_r * 1.025, 0.002 * scale, 24, trim);
    }
    // Taper the ferrule to meet the small ballpoint.
    let start = mesh.vertices.len();
    push_cylinder_xf(mesh, along(0.248), pen_r, 0.056 * scale, 24, metal);
    let tip = along(0.276).transform_point3(Vec3::ZERO);
    let axis = pen_xf.transform_vector3(Vec3::Y);
    for v in &mut mesh.vertices[start..] {
        let p = Vec3::from(v.pos);
        if (p - tip).dot(axis).abs() < 0.001 * scale {
            v.pos = tip.lerp(p, 0.23).into();
        }
        let n = Vec3::from(v.normal);
        if n.dot(axis).abs() < 0.5 {
            v.normal = (n + axis * 0.25).normalize().into();
        }
    }
    push_cylinder_xf(mesh, along(0.280), 0.003 * scale, 0.009 * scale, 12, trim);
}

/// Woven braided power cord emerging behind the Studio Display, threading cleanly through the
/// stand's circular cable pass-through hole and gliding straight back to the wall shadow reveal.
/// (`xdr`: the Studio Display XDR's instead, from the socket low on its back through the tall
/// opening in its upright, 116 mm behind, and down to the desk behind its foot.)
fn add_display_cable(mesh: &mut Mesh, primary_x: f32, props: PropLayout) {
    let cable: Part = (STAGE_CABLE, [0.0; 3], [0.0; 2]);
    if props == PropLayout::DesktopImac {
        let mut pts: Vec<Vec3> = crate::imac::cable_path().into_iter().map(|p| p + Vec3::X * primary_x).collect();
        pts.push(Vec3::new(primary_x, 0.013, WALL_Z + 0.04));
        push_cable_curve(mesh, &pts, 0.0125, cable);
        return;
    }
    if props == PropLayout::DesktopXdr {
        let pts = [
            Vec3::new(primary_x, 0.746, -0.05),
            Vec3::new(primary_x, 0.68, -0.26),
            Vec3::new(primary_x, 0.62, -0.50), // through the opening in the upright
            Vec3::new(primary_x, 0.34, -0.68),
            Vec3::new(primary_x, 0.04, -0.86),
            Vec3::new(primary_x, 0.013, -1.16),
            Vec3::new(primary_x, 0.013, WALL_Z + 0.04),
        ];
        push_cable_curve(mesh, &pts, 0.0125, cable);
        return;
    }
    let pts = [
        Vec3::new(primary_x, 0.78, -0.05),
        Vec3::new(primary_x, 0.56, -0.14),
        Vec3::new(primary_x, 0.36, -0.22), // right through the circular cutout in the stand
        Vec3::new(primary_x, 0.16, -0.40),
        Vec3::new(primary_x, 0.028, -0.64),
        Vec3::new(primary_x, 0.013, -1.10),
        Vec3::new(primary_x, 0.013, WALL_Z + 0.04),
    ];
    push_cable_curve(mesh, &pts, 0.0125, cable);
}

fn push_cable_curve(mesh: &mut Mesh, pts: &[Vec3], radius: f32, cable: Part) {
    let ring_segs = 12u32;
    let mut curve: Vec<Vec3> = Vec::with_capacity(pts.len() * 6);
    for w in 0..(pts.len() - 1) {
        let p0 = pts[w.saturating_sub(1)];
        let p1 = pts[w];
        let p2 = pts[w + 1];
        let p3 = pts[(w + 2).min(pts.len() - 1)];
        let steps = if w == pts.len() - 2 { 4 } else { 6 };
        for s in 0..steps {
            let t = s as f32 / steps as f32;
            let t2 = t * t;
            let t3 = t2 * t;
            let p = 0.5
                * ((2.0 * p1)
                    + (-p0 + p2) * t
                    + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
                    + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3);
            curve.push(p);
        }
    }
    curve.push(*pts.last().unwrap());

    let base = mesh.vertices.len() as u32;
    for (i, &p) in curve.iter().enumerate() {
        let prev = curve[i.saturating_sub(1)];
        let next = curve[(i + 1).min(curve.len() - 1)];
        let tang = (next - prev).normalize_or_zero();
        let right = Vec3::X;
        let up = tang.cross(right).normalize_or_zero();
        for j in 0..ring_segs {
            let a = j as f32 / ring_segs as f32 * TAU;
            let n = (right * a.cos() + up * a.sin()).normalize();
            mesh.vertices.push(vertex(p + n * radius, n, cable));
        }
    }
    for i in 0..(curve.len() as u32 - 1) {
        for j in 0..ring_segs {
            let j1 = (j + 1) % ring_segs;
            let a = base + i * ring_segs + j;
            let b = base + i * ring_segs + j1;
            let c = a + ring_segs;
            let d = b + ring_segs;
            mesh.indices.extend_from_slice(&[a, b, d, a, d, c]);
        }
    }
}

fn push_cylinder(mesh: &mut Mesh, center: Vec3, radius: f32, height: f32, segs: u32, part: Part) {
    push_cylinder_xf(mesh, Mat4::from_translation(center), radius, height, segs, part);
}

fn push_cylinder_xf(mesh: &mut Mesh, xf: Mat4, radius: f32, height: f32, segs: u32, part: Part) {
    let hh = height * 0.5;
    let base = mesh.vertices.len() as u32;
    for i in 0..segs {
        let a = i as f32 / segs as f32 * TAU;
        let (ca, sa) = (a.cos(), a.sin());
        let n = xf.transform_vector3(Vec3::new(ca, 0.0, sa)).normalize();
        mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(ca * radius, -hh, sa * radius)), n, part));
        mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(ca * radius, hh, sa * radius)), n, part));
    }
    for i in 0..segs {
        let i1 = (i + 1) % segs;
        let a = base + i * 2;
        let b = base + i1 * 2;
        mesh.indices.extend_from_slice(&[a, a + 1, b + 1, a, b + 1, b]);
    }
    // Top cap
    let tc = mesh.vertices.len() as u32;
    let tn = xf.transform_vector3(Vec3::Y).normalize();
    mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(0.0, hh, 0.0)), tn, part));
    for i in 0..segs {
        let a = i as f32 / segs as f32 * TAU;
        mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(a.cos() * radius, hh, a.sin() * radius)), tn, part));
    }
    for i in 0..segs {
        let i1 = (i + 1) % segs;
        mesh.indices.extend_from_slice(&[tc, tc + 1 + i1, tc + 1 + i]);
    }
    // Bottom cap
    let bc = mesh.vertices.len() as u32;
    let bn = xf.transform_vector3(-Vec3::Y).normalize();
    mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(0.0, -hh, 0.0)), bn, part));
    for i in 0..segs {
        let a = i as f32 / segs as f32 * TAU;
        mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(a.cos() * radius, -hh, a.sin() * radius)), bn, part));
    }
    for i in 0..segs {
        let i1 = (i + 1) % segs;
        mesh.indices.extend_from_slice(&[bc, bc + 1 + i, bc + 1 + i1]);
    }
}

fn push_disc_xz(mesh: &mut Mesh, center: Vec3, radius: f32, segs: u32, part: Part) {
    let base = mesh.vertices.len() as u32;
    mesh.vertices.push(vertex(center, Vec3::Y, part));
    for i in 0..segs {
        let a = i as f32 / segs as f32 * TAU;
        mesh.vertices.push(vertex(center + Vec3::new(a.cos() * radius, 0.0, a.sin() * radius), Vec3::Y, part));
    }
    for i in 0..segs {
        let i1 = (i + 1) % segs;
        mesh.indices.extend_from_slice(&[base, base + 1 + i1, base + 1 + i]);
    }
}

fn push_quad(mesh: &mut Mesh, a: Vec3, b: Vec3, c: Vec3, d: Vec3, normal: Vec3, part: Part) {
    let base = mesh.vertices.len() as u32;
    mesh.vertices.extend_from_slice(&[
        vertex(a, normal, part),
        vertex(b, normal, part),
        vertex(c, normal, part),
        vertex(d, normal, part),
    ]);
    mesh.indices.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
}

fn push_box(mesh: &mut Mesh, half: Vec3, xf: Mat4, part: Part) {
    let faces: [([Vec3; 4], Vec3); 6] = [
        ([Vec3::new(-1.0, -1.0, 1.0), Vec3::new(1.0, -1.0, 1.0), Vec3::new(1.0, 1.0, 1.0), Vec3::new(-1.0, 1.0, 1.0)], Vec3::Z),
        ([Vec3::new(1.0, -1.0, -1.0), Vec3::new(-1.0, -1.0, -1.0), Vec3::new(-1.0, 1.0, -1.0), Vec3::new(1.0, 1.0, -1.0)], -Vec3::Z),
        ([Vec3::new(1.0, -1.0, 1.0), Vec3::new(1.0, -1.0, -1.0), Vec3::new(1.0, 1.0, -1.0), Vec3::new(1.0, 1.0, 1.0)], Vec3::X),
        ([Vec3::new(-1.0, -1.0, -1.0), Vec3::new(-1.0, -1.0, 1.0), Vec3::new(-1.0, 1.0, 1.0), Vec3::new(-1.0, 1.0, -1.0)], -Vec3::X),
        ([Vec3::new(-1.0, 1.0, 1.0), Vec3::new(1.0, 1.0, 1.0), Vec3::new(1.0, 1.0, -1.0), Vec3::new(-1.0, 1.0, -1.0)], Vec3::Y),
        ([Vec3::new(-1.0, -1.0, -1.0), Vec3::new(1.0, -1.0, -1.0), Vec3::new(1.0, -1.0, 1.0), Vec3::new(-1.0, -1.0, 1.0)], -Vec3::Y),
    ];
    for (pts, n) in faces {
        let wn = xf.transform_vector3(n).normalize_or_zero();
        let base = mesh.vertices.len() as u32;
        for p in pts {
            let wp = xf.transform_point3(p * half);
            mesh.vertices.push(Vertex { pos: wp.into(), normal: wn.into(), uv: [0.0, 0.0], material: part.0, color: part.1, pbr: part.2 });
        }
        mesh.indices.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stage_resting_surface_sits_at_zero() {
        for with_mat in [false, true] {
            for props in [PropLayout::None, PropLayout::Decor, PropLayout::Desktop, PropLayout::DesktopXdr, PropLayout::DesktopImac, PropLayout::Laptop, PropLayout::Laptop16, PropLayout::PhoneStand] {
                let m = build(with_mat, props, PROP_ALL, 0.0, &[]);
                assert!(!m.vertices.is_empty());
                assert!(m.vertices.iter().all(|v| v.pos.iter().chain(&v.normal).chain(&v.uv).all(|x| x.is_finite())),
                        "invalid vertex in {props:?}");
                let desk_top = m
                    .vertices
                    .iter()
                    .filter(|v| (v.material - STAGE_DESK).abs() < 0.1)
                    .map(|v| v.pos[1])
                    .fold(f32::NEG_INFINITY, f32::max);
                let expected = if with_mat { -MAT_HEIGHT } else { 0.0 };
                assert!((desk_top - expected).abs() < 1e-4, "with_mat={with_mat} props={props:?} desk_top={desk_top}");
                if with_mat {
                    let mat_top = m
                        .vertices
                        .iter()
                        .filter(|v| (v.material - STAGE_MAT).abs() < 0.1)
                        .map(|v| v.pos[1])
                        .fold(f32::NEG_INFINITY, f32::max);
                    assert!(mat_top.abs() < 1e-4, "mat_top={mat_top}");
                }
            }
        }
    }

    #[test]
    fn laptop_pad_stays_on_the_mat_and_clears_the_base() {
        for props in [PropLayout::Laptop, PropLayout::Laptop16] {
            let (mesh, lit) = build_lit(true, props, PROP_PERIPHERALS, 0.0, &[]);
            let [x, _, half, _] = lit.contacts[4].bounds;
            let edge = mesh.vertices.iter().filter(|v| v.material == STAGE_MAT)
                .map(|v| v.pos[0]).fold(0.0, f32::max);
            assert!(x - half > 1.80 && x + half < edge - 0.10);
            assert!((half * 2.0 / keyboard::mm(props) - 160.0).abs() < 0.01);
            assert!(mesh.vertices.iter().all(|v| v.material != STAGE_INK));
        }
    }

    #[test]
    fn contact_moves_with_the_display_and_fades_when_lifted() {
        let d = crate::monitor::dims(16.0 / 9.0);
        let seated = Mat4::from_translation(Vec3::new(-0.3, d.half_h - d.centre_y, 0.0));
        let foot = device_contact(&d, seated, 1.0);
        assert!((foot.bounds[0] + 0.3).abs() < 1e-5);
        assert!(foot.shape[3] > 0.99);
        let lifted = Mat4::from_translation(Vec3::Y * 0.3) * seated;
        assert_eq!(device_contact(&d, lifted, 1.0).shape[3], 0.0);
    }

    #[test]
    fn desk_lighting_follows_the_prop_mask_and_layout() {
        for props in [PropLayout::Desktop, PropLayout::PhoneStand, PropLayout::Laptop] {
            let (_, empty) = build_lit(true, props, 0, 0.0, &[]);
            assert_eq!(empty.lamp, [0.0; 4]);
            assert!(empty.contacts.iter().all(|c| c.shape[3] == 0.0));
            let (mesh, lit) = build_lit(true, props, PROP_LAMP | PROP_PLANT, 0.0, &[]);
            let bulb = Vec3::from_slice(&lit.lamp);
            assert!(mesh.vertices.iter().any(|v| v.material == STAGE_LAMP_GLOW && Vec3::from(v.pos).distance(bulb) < 0.04));
            for c in &lit.contacts[..2] {
                assert!(c.shape[3] > 0.0);
                assert!(c.bounds[1] + c.bounds[3] < 0.16 - 1.15, "base intersects the mat");
            }
            assert!(lit.contacts[2..].iter().all(|c| c.shape[3] == 0.0));
        }
        let dock = CompanionStand::new(1.60, 0.28, 0.72, -18.0, 0.56);
        let (_, pair) = build_lit(true, PropLayout::Desktop, PROP_ALL, -0.30, &[dock]);
        assert_eq!(pair.contacts[5].shape[3], 0.0); // no notebook under the phone
        assert!(pair.contacts[6].shape[3] > 0.0);
        assert!(pair.contacts[1].bounds[0] > 3.0);
        assert!((pair.contacts[3].bounds[0] + 0.48).abs() < 1e-5);
    }

    #[test]
    fn a_cup_moved_off_the_mat_stands_on_the_desk() {
        let dock = CompanionStand::new(1.60, 0.28, 0.72, -18.0, 0.56);
        let bottom = |primary_x: f32| {
            let (_, lit) = build_lit(true, PropLayout::Laptop, PROP_ALL, primary_x, &[dock]);
            let c = lit.contacts[2];
            (c.bounds[0], build(true, PropLayout::Laptop, PROP_ALL, primary_x, &[dock]).vertices.iter()
                .filter(|v| (v.pos[0] - c.bounds[0]).abs() < 0.1 && (v.pos[2] - c.bounds[1]).abs() < 0.1 && v.normal[1] < -0.5)
                .map(|v| v.pos[1]).fold(f32::INFINITY, f32::min))
        };
        let (on, off) = (bottom(-0.3), bottom(-2.0));
        assert!((on.0 - off.0 - 1.7).abs() < 1e-3);
        assert!((on.1 - off.1 - MAT_HEIGHT).abs() < 1e-3, "{on:?} {off:?}");
    }

    #[test]
    fn magsafe_stand_stem_meets_hinge_knuckle() {
        let m = build(false, PropLayout::PhoneStand, PROP_ALL, 0.0, &[]);
        let puck_y = MAGSAFE_LIFT + 1.00;
        let knuckle_z = -0.147;
        let near_joint = m.vertices.iter().any(|v| {
            (v.material - STAGE_METAL).abs() < 0.1
                && (v.pos[1] - puck_y).abs() < 0.04
                && (v.pos[2] - knuckle_z).abs() < 0.03
        });
        assert!(near_joint, "MagSafe stand stem must connect to the hinge knuckle behind the puck");
    }

    #[test]
    fn studio_props_include_lamp_planter_and_art_and_respect_mask() {
        let m = build(true, PropLayout::Desktop, PROP_ALL, 0.0, &[]);
        assert!(m.vertices.iter().any(|v| (v.material - STAGE_LAMP_GLOW).abs() < 0.1));
        assert!(m.vertices.iter().any(|v| (v.material - STAGE_FOLIAGE).abs() < 0.1));
        assert!(m.vertices.iter().any(|v| (v.material - STAGE_ART).abs() < 0.1));
        assert!(m.vertices.iter().any(|v| (v.material - STAGE_SHELF).abs() < 0.1));

        let no_lamp = build(true, PropLayout::Desktop, PROP_ALL & !PROP_LAMP, 0.0, &[]);
        assert!(!no_lamp.vertices.iter().any(|v| (v.material - STAGE_LAMP_GLOW).abs() < 0.1));
        assert!(no_lamp.vertices.iter().any(|v| (v.material - STAGE_FOLIAGE).abs() < 0.1));

        let paired = build(true, PropLayout::Desktop, PROP_ALL, -0.30, &[CompanionStand::new(1.60, 0.28, 0.72, -18.0, 0.56)]);
        assert!(paired.vertices.iter().any(|v| (v.material - STAGE_METAL).abs() < 0.1 && v.pos[0] > 1.2));
    }
}
