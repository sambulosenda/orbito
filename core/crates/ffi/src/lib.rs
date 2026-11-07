//! UniFFI surface for the Swift host. Only commands and settings cross the boundary; pixel data
//! stays on the GPU. The host passes IOSurface pointers (from IOSurface-backed CVPixelBuffers),
//! which are wrapped as Metal textures in place, without copying.

use std::sync::{Arc, Mutex};

use engine::wgpu;
use engine::{Background, Engine, EngineConfig, Preset};

uniffi::setup_scaffolding!();

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum RenderError {
    #[error("GPU error: {message}")]
    Gpu { message: String },
    #[error("invalid surface: {message}")]
    InvalidSurface { message: String },
}

#[derive(Clone, Copy, Debug, uniffi::Enum)]
pub enum MotionPreset {
    TiltSlide,
    Float,
    ParallaxTilt,
    ZoomToArea,
    SpinReveal,
    SlideIn,
    Static,
}

#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct Rgb {
    pub r: f32,
    pub g: f32,
    pub b: f32,
}

#[derive(Clone, Debug, uniffi::Enum)]
pub enum BackgroundKind {
    /// Fills with `bg_top`.
    Solid,
    /// `bg_top` to `bg_bottom`.
    Gradient,
    /// RGBA8 sRGB pixels, cover-fitted.
    Image { rgba: Vec<u8>, width: u32, height: u32 },
    /// The video itself, blurred and dimmed.
    BlurredVideo,
}

/// Gradient colours [top, bottom] picked from a small RGBA8 thumbnail of the video (k-means).
#[uniffi::export]
pub fn auto_background_colors(rgba: Vec<u8>) -> Vec<Rgb> {
    let (top, bottom) = engine::palette::auto_gradient(&rgba);
    [top, bottom].into_iter().map(|c| Rgb { r: c[0], g: c[1], b: c[2] }).collect()
}

#[derive(Clone, Debug, uniffi::Record)]
pub struct RenderSettings {
    pub width: u32,
    pub height: u32,
    /// Width / height of the input video as displayed.
    pub screen_aspect: f32,
    pub msaa: u32,
    pub preset: MotionPreset,
    pub background: BackgroundKind,
    /// sRGB, 0..1. Gradient stops (Solid uses bg_top); also tint reflections and shadow.
    pub bg_top: Rgb,
    pub bg_bottom: Rgb,
    /// Clockwise quarter turns from the video track's preferredTransform (0..3).
    pub input_quarter_turns: u32,
}

#[uniffi::export]
pub fn default_render_settings(width: u32, height: u32, screen_aspect: f32) -> RenderSettings {
    let c = EngineConfig::new(width, height, screen_aspect);
    RenderSettings {
        width,
        height,
        screen_aspect,
        msaa: c.msaa,
        preset: MotionPreset::TiltSlide,
        background: BackgroundKind::Gradient,
        bg_top: Rgb { r: c.bg_top[0], g: c.bg_top[1], b: c.bg_top[2] },
        bg_bottom: Rgb { r: c.bg_bottom[0], g: c.bg_bottom[1], b: c.bg_bottom[2] },
        input_quarter_turns: 0,
    }
}

#[derive(uniffi::Object)]
pub struct FrameRenderer {
    engine: Engine,
    // Serialises frames: the engine has one uniform buffer and one MSAA target.
    lock: Mutex<()>,
}

#[uniffi::export]
impl FrameRenderer {
    #[uniffi::constructor]
    pub fn new(settings: RenderSettings) -> Result<Arc<Self>, RenderError> {
        let mut cfg = EngineConfig::new(settings.width, settings.height, settings.screen_aspect);
        cfg.msaa = settings.msaa;
        cfg.preset = match settings.preset {
            MotionPreset::TiltSlide => Preset::TiltSlide,
            MotionPreset::Float => Preset::Float,
            MotionPreset::ParallaxTilt => Preset::ParallaxTilt,
            MotionPreset::ZoomToArea => Preset::ZoomToArea,
            MotionPreset::SpinReveal => Preset::SpinReveal,
            MotionPreset::SlideIn => Preset::SlideIn,
            MotionPreset::Static => Preset::Static,
        };
        cfg.background = match settings.background {
            BackgroundKind::Solid => Background::Solid,
            BackgroundKind::Gradient => Background::Gradient,
            BackgroundKind::Image { rgba, width, height } => {
                if rgba.len() != (width as usize) * (height as usize) * 4 {
                    return Err(RenderError::InvalidSurface { message: "background image size mismatch".into() });
                }
                Background::Image { width, height, rgba }
            }
            BackgroundKind::BlurredVideo => Background::BlurredVideo,
        };
        cfg.bg_top = [settings.bg_top.r, settings.bg_top.g, settings.bg_top.b];
        cfg.bg_bottom = [settings.bg_bottom.r, settings.bg_bottom.g, settings.bg_bottom.b];
        cfg.output_format = wgpu::TextureFormat::Bgra8UnormSrgb;
        cfg.input_quarter_turns = settings.input_quarter_turns % 4;
        let engine = Engine::new(cfg).map_err(|e| RenderError::Gpu { message: e.to_string() })?;
        Ok(Arc::new(FrameRenderer { engine, lock: Mutex::new(()) }))
    }

    /// Renders the frame at time `t` (seconds) and blocks until the GPU has finished writing it.
    ///
    /// `input_surface` and `output_surface` are `IOSurfaceRef` pointers (not retained by the
    /// caller for us; they must stay alive for the duration of the call). Both must be 32BGRA;
    /// the output must be `width x height`.
    pub fn render_frame(&self, t: f64, input_surface: u64, output_surface: u64) -> Result<(), RenderError> {
        let _guard = self.lock.lock().unwrap_or_else(|e| e.into_inner());
        let input = unsafe { apple::wrap_surface(&self.engine, input_surface, false)? };
        let output = unsafe { apple::wrap_surface(&self.engine, output_surface, true)? };
        let cfg = self.engine.config();
        if output.width() != cfg.width || output.height() != cfg.height {
            return Err(RenderError::InvalidSurface {
                message: format!("output is {}x{}, expected {}x{}", output.width(), output.height(), cfg.width, cfg.height),
            });
        }
        let idx = self.engine.render(
            t,
            &input.create_view(&Default::default()),
            &output.create_view(&Default::default()),
        );
        self.engine.wait(idx);
        Ok(())
    }
}

#[cfg(target_vendor = "apple")]
mod apple {
    use super::RenderError;
    use engine::wgpu;
    use engine::Engine;
    use objc2_io_surface::IOSurfaceRef;
    use objc2_metal::{MTLDevice, MTLPixelFormat, MTLStorageMode, MTLTextureDescriptor, MTLTextureType, MTLTextureUsage};

    const BGRA: u32 = u32::from_be_bytes(*b"BGRA");

    /// Wraps an IOSurface as a wgpu texture sharing its memory.
    ///
    /// # Safety
    /// `ptr` must be a live `IOSurfaceRef`.
    pub unsafe fn wrap_surface(engine: &Engine, ptr: u64, render_target: bool) -> Result<wgpu::Texture, RenderError> {
        let invalid = |m: &str| RenderError::InvalidSurface { message: m.to_string() };
        if ptr == 0 {
            return Err(invalid("null IOSurface"));
        }
        let surface: &IOSurfaceRef = unsafe { &*(ptr as usize as *const IOSurfaceRef) };
        if surface.pixel_format() != BGRA {
            return Err(invalid(&format!("pixel format {:#x}, expected BGRA", surface.pixel_format())));
        }
        let (w, h) = (surface.width(), surface.height());

        let hal_device = unsafe { engine.device().as_hal::<wgpu::hal::api::Metal>() }
            .ok_or_else(|| RenderError::Gpu { message: "not a Metal device".into() })?;
        let desc = unsafe {
            MTLTextureDescriptor::texture2DDescriptorWithPixelFormat_width_height_mipmapped(
                MTLPixelFormat::BGRA8Unorm_sRGB,
                w,
                h,
                false,
            )
        };
        desc.setStorageMode(MTLStorageMode::Shared);
        desc.setUsage(if render_target {
            MTLTextureUsage::RenderTarget | MTLTextureUsage::ShaderRead
        } else {
            MTLTextureUsage::ShaderRead
        });
        let raw = hal_device
            .raw_device()
            .newTextureWithDescriptor_iosurface_plane(&desc, surface, 0)
            .ok_or_else(|| invalid("Metal could not create a texture for this IOSurface"))?;
        drop(hal_device);

        let size = wgpu::Extent3d { width: w as u32, height: h as u32, depth_or_array_layers: 1 };
        let hal_texture = unsafe {
            wgpu::hal::metal::Device::texture_from_raw(
                raw,
                wgpu::TextureFormat::Bgra8UnormSrgb,
                MTLTextureType::Type2D,
                1,
                1,
                wgpu::hal::CopyExtent { width: size.width, height: size.height, depth: 1 },
                None,
            )
        };
        let usage = if render_target {
            wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING
        } else {
            wgpu::TextureUsages::TEXTURE_BINDING
        };
        Ok(unsafe {
            engine.device().create_texture_from_hal::<wgpu::hal::api::Metal>(
                hal_texture,
                &wgpu::TextureDescriptor {
                    label: Some("iosurface"),
                    size,
                    mip_level_count: 1,
                    sample_count: 1,
                    dimension: wgpu::TextureDimension::D2,
                    format: wgpu::TextureFormat::Bgra8UnormSrgb,
                    usage,
                    view_formats: &[],
                },
                if render_target { wgpu::TextureUses::UNINITIALIZED } else { wgpu::TextureUses::RESOURCE },
            )
        })
    }
}
