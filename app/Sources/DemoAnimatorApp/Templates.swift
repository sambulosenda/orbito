import AnimatorKit
import SwiftUI

/// A whole-video style in one click: a look, a motion, where the device rests, a headline beside
/// it (above it in a tall frame), and how the video opens and closes. Everything a template sets
/// is an ordinary setting afterwards, and applying one is a single undo step.
///
/// A template with a headline is a composed shot: the device and the words share the frame, so
/// it takes the camera's zooms out (a zoom brings the device to the middle, over the words).
/// They come back as suggestions on the timeline. In a video of 7 s or more the headline holds
/// the opening and the ending, and the director closes in on what happens between them.
/// Each recording's accent, once read.
@MainActor final class AccentCache {
    static let shared = AccentCache()
    var colours: [URL: Rgb?] = [:]
}

/// Where the camera finds each of two devices on a desk, for a shot of it alone.
struct DeskPair: Equatable {
    struct CloseUp: Equatable {
        var panX: Float = 0, panY: Float = 0, zoom: Float = 1.3, focus: Float = 0
    }
    var main = CloseUp(panX: -0.1)
    var second = CloseUp(panX: 0.78, panY: 0.145, zoom: 1.54, focus: -0.14)
}

struct Template: Identifiable {
    let name: String
    let summary: String
    /// A built-in look's name.
    let look: String
    let motion: MotionPreset
    /// Where the device rests in a wide frame. A tall frame has no room beside the device, so
    /// there it sits low with the headline above (centred when there's no headline). Beside a
    /// headline, a wide device (a laptop, or a window floating alone) takes half the frame,
    /// turned toward the words (see `style`).
    let wide: Placement
    let headline: Bool
    /// A smaller second line under the headline.
    var subtitle = false
    /// How the device leaves. Beside a headline it drops away: a slide would carry it across the words.
    let exit: TransitionKind?
    /// Opens on an intro card and closes on an outro card with the app's name.
    var cards = false
    /// The output shape the template is made for (nil: whatever the project has).
    var aspect: OutputAspect? = nil
    /// The device's size in a wide frame, where the look or the motion needs more room than the
    /// shape's own leaves (nil: the shape's own).
    var wideScale: Float? = nil
    /// How its background moves (a calm pace), and how much grain is on it.
    var background: BackgroundMotion = .none
    var grain: Float = 0
    /// 3D architectural desk stage (`.none`: plain studio backdrop).
    var stage: Stage = .none
    /// Optional studio lighting override for the template (nil: keep project's).
    var studio: Studio? = nil
    /// Optional key light angle override.
    var lightAngleDeg: Float? = nil
    /// Optical depth-of-field blur, bloom, screen light bounce, and floor reflection overrides.
    var lensBlur: Float = 0
    var bloom: Float = 0
    var screenLight: Float = 0
    var reflection: Float? = nil
    /// Preferred 3D device when the recording is wide/Mac (e.g. `.monitor` for Studio Display)
    /// and optional finish override (e.g. `.black` for Obsidian Desk). Phones/tablets stay adaptive.
    var wideDeviceOverride: DeviceSize? = nil
    var wideColorOverride: DeviceColor? = nil
    /// Optional multi-shot cinematic camera sequence (built across the clip's duration).
    var choreography: DeskChoreography? = nil
    /// A look of its own, in place of the built-in one named.
    var own: Look? = nil
    /// The camera's shots, for a video's length and a computer's screen or a phone's (nil: the
    /// project's own moves stay).
    var moves: ((_ length: Double, _ computer: Bool) -> [CameraShot])? = nil
    /// Where the camera is for its card, when it isn't straight ahead.
    var still: (yaw: Float, pitch: Float, distance: Float)? = nil

    var id: String { name }
    /// It says where the camera goes, so the director doesn't.
    var hasCamera: Bool { choreography != nil || moves != nil }

    /// Multi-shot editorial camera choreography styles for 3D desk templates: combines smooth
    /// dollies with razor-sharp zero-blend editorial cuts across separate timeline camera shots.
    enum DeskChoreography {
        case epicConcrete, warmWalnut, daylightOak, obsidianKeynote, goldenLoft, midnightStudio, ecosystemDesk

        /// Preview camera pose for static template thumbnails (shows lamp + plant + sunbeam + architecture).
        var thumbnailCamera: (yaw: Float, pitch: Float, distance: Float) {
            switch self {
            case .epicConcrete: (-12, 12, 1.10)
            case .warmWalnut: (-11, 10, 1.10)
            case .daylightOak: (-7, 11, 1.10)
            case .obsidianKeynote: (-12, 9, 1.10)
            case .goldenLoft: (-10, 12, 1.10)
            case .midnightStudio: (-12, 9, 1.10)
            case .ecosystemDesk: (-9, 10, 1.13)
            }
        }

        /// CameraShot times are relative to the trimmed output. One continuous move for
        /// very short clips, then a brief sequence, then the full set of shots.
        /// `pair`: where the camera finds each of two devices on the desk (`.ecosystemDesk`).
        func shots(length span: Double, pair: DeskPair? = nil) -> [CameraShot] {
            guard span > 0 else { return [] }
            func key(_ at: Double, yaw: Float, pitch: Float, zoom: Float, panX: Float = 0, panY: Float = 0,
                     lens: Float = 50, blur: Float = 0, easing: CameraEasing = .easeInOut) -> CameraKeyframe {
                var k = CameraKeyframe(at: at)
                // Steep views need room for the front corners of the keyboard.
                // Limit travel on brief clips so the move finishes gently.
                let overhead = min(1, max(0, (pitch - 10) / 3))
                let limit: Float = span < 5.5 ? 1.25 : 1.65
                k.yaw = yaw
                k.pitch = pitch
                k.zoom = min(zoom, limit, 1.65 - 0.64 * overhead)
                let wide = min(1, max(0, (1.20 - k.zoom) / 0.18))
                k.panX = panX
                k.panY = panY + (0.052 + 0.018 * overhead) * wide
                k.lens = lens
                // The scene already supplies optical blur. Keep UI text and keys readable.
                k.blur = blur * (0.72 - 0.44 * wide)
                k.easing = easing
                return k
            }
            /// One device of the pair by itself, `closer` than its close-up.
            func on(_ shot: DeskPair.CloseUp, _ at: Double, yaw: Float, pitch: Float, closer: Float,
                    lens: Float, blur: Float, easing: CameraEasing) -> CameraKeyframe {
                var k = key(at, yaw: yaw, pitch: pitch, zoom: shot.zoom * closer, lens: lens, blur: blur, easing: easing)
                (k.panX, k.panY, k.focus) = (shot.panX, shot.panY, shot.focus)
                return k
            }
            func cut(_ f0: Double, _ f1: Double, _ keys: [CameraKeyframe]) -> CameraShot {
                var s = CameraShot(kind: .keyframes, start: span * f0, duration: span * (f1 - f0))
                s.hold = true
                s.blend = 0
                s.keys = keys
                // Let the last shot settle before playback loops or a title cuts in.
                if f1 == 1, s.duration >= 0.8, var settled = keys.last {
                    settled.id = UUID()
                    settled.at = 1 - min(0.16, 0.20 / s.duration)
                    s.keys.insert(settled, at: keys.count - 1)
                }
                return s
            }
            if span < 2.5 {
                let pose = thumbnailCamera
                return [cut(0, 1, [
                    key(0, yaw: pose.yaw, pitch: pose.pitch, zoom: 1 / pose.distance, panY: 0.03),
                    key(1, yaw: pose.yaw * 0.35, pitch: 6, zoom: 1, panY: 0.015, easing: .easeOut),
                ])]
            }
            let short = span < 5.5
            switch self {
            case .epicConcrete:
                // Ultramock-grade 5-shot editorial film:
                // 1) Tight macro corner reveal -> 2) Hero concrete wide establish (keyboard/cup/sunbeam)
                // 3) Telephoto UI glide -> 4) High architectural 3/4 orbit -> 5) Poised center finale.
                if short {
                    return [
                        cut(0.00, 0.42, [
                            key(0.0, yaw: -24, pitch: 10, zoom: 0.94, panX: 0.02, panY: 0.04, lens: 42, blur: 0.06, easing: .easeOut),
                            key(1.0, yaw: -14, pitch: 8, zoom: 1.06, panX: 0.0, panY: 0.02, lens: 46, blur: 0.08, easing: .easeInOut),
                        ]),
                        cut(0.42, 1.00, [
                            key(0.0, yaw: 14, pitch: 4, zoom: 1.38, panX: -0.04, panY: -0.04, lens: 64, blur: 0.14, easing: .easeInOut),
                            key(1.0, yaw: 4, pitch: 5, zoom: 1.00, panX: 0, panY: 0.01, lens: 50, blur: 0.04, easing: .easeOut),
                        ]),
                    ]
                }
                return [
                    cut(0.00, 0.18, [
                        key(0.0, yaw: 32, pitch: 5, zoom: 1.52, panX: -0.08, panY: -0.05, lens: 72, blur: 0.18, easing: .easeOut),
                        key(1.0, yaw: 24, pitch: 4, zoom: 1.40, panX: -0.04, panY: -0.03, lens: 68, blur: 0.14, easing: .linear),
                    ]),
                    cut(0.18, 0.44, [
                        key(0.0, yaw: -24, pitch: 10, zoom: 0.93, panX: 0.03, panY: 0.04, lens: 42, blur: 0.06, easing: .easeInOut),
                        key(1.0, yaw: -14, pitch: 8, zoom: 1.05, panX: 0.0, panY: 0.02, lens: 46, blur: 0.08, easing: .linear),
                    ]),
                    cut(0.44, 0.70, [
                        key(0.0, yaw: 12, pitch: 3, zoom: 1.42, panX: -0.03, panY: -0.04, lens: 65, blur: 0.15, easing: .easeInOut),
                        key(1.0, yaw: 2, pitch: 3, zoom: 1.32, panX: 0.02, panY: -0.03, lens: 62, blur: 0.12, easing: .linear),
                    ]),
                    cut(0.70, 0.86, [
                        key(0.0, yaw: -28, pitch: 15, zoom: 1.08, panX: 0.04, panY: 0.03, lens: 54, blur: 0.10, easing: .easeOut),
                        key(1.0, yaw: -20, pitch: 13, zoom: 1.14, panX: 0.02, panY: 0.02, lens: 56, blur: 0.10, easing: .linear),
                    ]),
                    cut(0.86, 1.00, [
                        key(0.0, yaw: 8, pitch: 6, zoom: 1.04, panX: 0, panY: 0.02, lens: 50, blur: 0.05, easing: .easeOut),
                        key(1.0, yaw: 3, pitch: 6, zoom: 0.96, panX: 0, panY: 0.02, lens: 50, blur: 0.04, easing: .easeOut),
                    ]),
                ]
            case .warmWalnut:
                // Cozy 4-shot studio cut sequence highlighting acoustic walnut slats, desk mat, and warm lamp light.
                if short {
                    return [
                        cut(0.00, 0.45, [
                            key(0.0, yaw: -20, pitch: 10, zoom: 0.95, panX: 0.02, panY: 0.04, lens: 44, blur: 0.06, easing: .easeOut),
                            key(1.0, yaw: -10, pitch: 8, zoom: 1.08, panX: 0, panY: 0.02, lens: 48, blur: 0.08, easing: .linear),
                        ]),
                        cut(0.45, 1.00, [
                            key(0.0, yaw: 16, pitch: 5, zoom: 1.36, panX: -0.04, panY: -0.04, lens: 64, blur: 0.14, easing: .easeInOut),
                            key(1.0, yaw: 6, pitch: 6, zoom: 0.98, panX: 0, panY: 0.02, lens: 52, blur: 0.05, easing: .easeOut),
                        ]),
                    ]
                }
                return [
                    cut(0.00, 0.28, [
                        key(0.0, yaw: -22, pitch: 10, zoom: 0.94, panX: 0.02, panY: 0.04, lens: 44, blur: 0.07, easing: .easeInOut),
                        key(1.0, yaw: -12, pitch: 8, zoom: 1.06, panX: 0, panY: 0.02, lens: 48, blur: 0.09, easing: .linear),
                    ]),
                    cut(0.28, 0.56, [
                        key(0.0, yaw: 16, pitch: 4, zoom: 1.44, panX: -0.05, panY: -0.04, lens: 66, blur: 0.16, easing: .easeInOut),
                        key(1.0, yaw: 6, pitch: 4, zoom: 1.34, panX: 0.02, panY: -0.03, lens: 62, blur: 0.13, easing: .linear),
                    ]),
                    cut(0.56, 0.80, [
                        key(0.0, yaw: -26, pitch: 14, zoom: 1.12, panX: 0.03, panY: 0.03, lens: 58, blur: 0.11, easing: .easeOut),
                        key(1.0, yaw: -18, pitch: 12, zoom: 1.18, panX: 0.01, panY: 0.02, lens: 60, blur: 0.11, easing: .linear),
                    ]),
                    cut(0.80, 1.00, [
                        key(0.0, yaw: 10, pitch: 7, zoom: 1.04, panX: 0, panY: 0.02, lens: 52, blur: 0.05, easing: .easeOut),
                        key(1.0, yaw: 4, pitch: 6, zoom: 0.96, panX: 0, panY: 0.02, lens: 50, blur: 0.04, easing: .easeOut),
                    ]),
                ]
            case .daylightOak:
                // Bright, crisp 4-shot Scandinavian daylight film with airy morning sunbeam.
                if short {
                    return [
                        cut(0.00, 0.50, [
                            key(0.0, yaw: 20, pitch: 10, zoom: 0.94, panX: -0.02, panY: 0.04, lens: 44, blur: 0.04, easing: .easeOut),
                            key(1.0, yaw: 10, pitch: 8, zoom: 1.06, panX: 0, panY: 0.02, lens: 48, blur: 0.06, easing: .linear),
                        ]),
                        cut(0.50, 1.00, [
                            key(0.0, yaw: -12, pitch: 4, zoom: 1.34, panX: 0.02, panY: -0.04, lens: 60, blur: 0.10, easing: .easeInOut),
                            key(1.0, yaw: -4, pitch: 6, zoom: 0.96, panX: 0, panY: 0.02, lens: 50, blur: 0.04, easing: .easeOut),
                        ]),
                    ]
                }
                return [
                    cut(0.00, 0.28, [
                        key(0.0, yaw: 20, pitch: 10, zoom: 0.94, panX: -0.02, panY: 0.04, lens: 45, blur: 0.05, easing: .easeInOut),
                        key(1.0, yaw: 11, pitch: 8, zoom: 1.06, panX: 0, panY: 0.02, lens: 48, blur: 0.06, easing: .linear),
                    ]),
                    cut(0.28, 0.58, [
                        key(0.0, yaw: -10, pitch: 3, zoom: 1.38, panX: 0.03, panY: -0.04, lens: 62, blur: 0.12, easing: .easeInOut),
                        key(1.0, yaw: 0, pitch: 3, zoom: 1.28, panX: -0.02, panY: -0.03, lens: 58, blur: 0.10, easing: .linear),
                    ]),
                    cut(0.58, 0.80, [
                        key(0.0, yaw: 26, pitch: 14, zoom: 1.08, panX: -0.03, panY: 0.03, lens: 54, blur: 0.08, easing: .easeOut),
                        key(1.0, yaw: 18, pitch: 12, zoom: 1.14, panX: -0.01, panY: 0.02, lens: 56, blur: 0.08, easing: .linear),
                    ]),
                    cut(0.80, 1.00, [
                        key(0.0, yaw: -10, pitch: 6, zoom: 1.04, panX: 0, panY: 0.02, lens: 50, blur: 0.04, easing: .easeOut),
                        key(1.0, yaw: -4, pitch: 6, zoom: 0.96, panX: 0, panY: 0.02, lens: 50, blur: 0.04, easing: .easeOut),
                    ]),
                ]
            case .obsidianKeynote:
                // Dramatic 5-shot Apple Keynote cut sequence: rim-lit macro -> dark fluted wide ->
                // telephoto push -> high slate orbit -> poised keynote close.
                if short {
                    return [
                        cut(0.00, 0.45, [
                            key(0.0, yaw: -26, pitch: 7, zoom: 0.95, panX: 0.02, panY: 0.03, lens: 44, blur: 0.08, easing: .easeOut),
                            key(1.0, yaw: -15, pitch: 6, zoom: 1.08, panX: 0, panY: 0.02, lens: 48, blur: 0.10, easing: .linear),
                        ]),
                        cut(0.45, 1.00, [
                            key(0.0, yaw: 18, pitch: 4, zoom: 1.42, panX: -0.03, panY: -0.04, lens: 68, blur: 0.16, easing: .easeInOut),
                            key(1.0, yaw: 8, pitch: 6, zoom: 0.98, panX: 0, panY: 0.02, lens: 52, blur: 0.05, easing: .easeOut),
                        ]),
                    ]
                }
                return [
                    cut(0.00, 0.18, [
                        key(0.0, yaw: -34, pitch: 4, zoom: 1.55, panX: 0.08, panY: -0.04, lens: 74, blur: 0.18, easing: .easeOut),
                        key(1.0, yaw: -25, pitch: 4, zoom: 1.42, panX: 0.04, panY: -0.02, lens: 68, blur: 0.15, easing: .linear),
                    ]),
                    cut(0.18, 0.44, [
                        key(0.0, yaw: 24, pitch: 9, zoom: 0.93, panX: -0.02, panY: 0.04, lens: 42, blur: 0.07, easing: .easeInOut),
                        key(1.0, yaw: 14, pitch: 8, zoom: 1.04, panX: 0, panY: 0.02, lens: 46, blur: 0.08, easing: .linear),
                    ]),
                    cut(0.44, 0.70, [
                        key(0.0, yaw: -10, pitch: 3, zoom: 1.46, panX: 0.03, panY: -0.04, lens: 68, blur: 0.16, easing: .easeInOut),
                        key(1.0, yaw: 0, pitch: 3, zoom: 1.34, panX: -0.02, panY: -0.03, lens: 64, blur: 0.13, easing: .linear),
                    ]),
                    cut(0.70, 0.86, [
                        key(0.0, yaw: 30, pitch: 15, zoom: 1.10, panX: -0.04, panY: 0.03, lens: 56, blur: 0.12, easing: .easeOut),
                        key(1.0, yaw: 20, pitch: 13, zoom: 1.16, panX: -0.02, panY: 0.02, lens: 58, blur: 0.11, easing: .linear),
                    ]),
                    cut(0.86, 1.00, [
                        key(0.0, yaw: -10, pitch: 6, zoom: 1.04, panX: 0, panY: 0.02, lens: 52, blur: 0.06, easing: .easeOut),
                        key(1.0, yaw: -4, pitch: 6, zoom: 0.96, panX: 0, panY: 0.02, lens: 50, blur: 0.04, easing: .easeOut),
                    ]),
                ]
            case .goldenLoft:
                // Warm golden-hour 5-shot editorial film:
                // 1) Wide establish across brass lamp, Venetian blind sunbeams & smoked oak
                // 2) Intimate telephoto UI push-in with dreamy foliage bokeh
                // 3) Low sunlit 3/4 sweep -> 4) High architectural overview -> 5) Warm hero settle.
                if short {
                    return [
                        cut(0.00, 0.48, [
                            key(0.0, yaw: -20, pitch: 10, zoom: 0.93, panX: 0.02, panY: 0.04, lens: 42, blur: 0.08, easing: .easeOut),
                            key(1.0, yaw: -11, pitch: 8, zoom: 1.06, panX: 0, panY: 0.02, lens: 48, blur: 0.10, easing: .linear),
                        ]),
                        cut(0.48, 1.00, [
                            key(0.0, yaw: 14, pitch: 4, zoom: 1.38, panX: -0.04, panY: -0.04, lens: 66, blur: 0.16, easing: .easeInOut),
                            key(1.0, yaw: 5, pitch: 6, zoom: 0.96, panX: 0, panY: 0.02, lens: 50, blur: 0.05, easing: .easeOut),
                        ]),
                    ]
                }
                return [
                    cut(0.00, 0.24, [
                        key(0.0, yaw: -22, pitch: 10, zoom: 0.92, panX: 0.02, panY: 0.04, lens: 42, blur: 0.08, easing: .easeInOut),
                        key(1.0, yaw: -13, pitch: 8, zoom: 1.04, panX: 0, panY: 0.02, lens: 46, blur: 0.10, easing: .linear),
                    ]),
                    cut(0.24, 0.50, [
                        key(0.0, yaw: 14, pitch: 4, zoom: 1.44, panX: -0.04, panY: -0.04, lens: 68, blur: 0.18, easing: .easeInOut),
                        key(1.0, yaw: 4, pitch: 4, zoom: 1.34, panX: 0.02, panY: -0.03, lens: 64, blur: 0.14, easing: .linear),
                    ]),
                    cut(0.50, 0.72, [
                        key(0.0, yaw: -26, pitch: 14, zoom: 1.10, panX: 0.03, panY: 0.03, lens: 56, blur: 0.12, easing: .easeOut),
                        key(1.0, yaw: -18, pitch: 12, zoom: 1.16, panX: 0.01, panY: 0.02, lens: 58, blur: 0.12, easing: .linear),
                    ]),
                    cut(0.72, 0.88, [
                        key(0.0, yaw: 24, pitch: 6, zoom: 1.24, panX: -0.04, panY: -0.02, lens: 62, blur: 0.14, easing: .easeOut),
                        key(1.0, yaw: 16, pitch: 6, zoom: 1.18, panX: -0.02, panY: -0.01, lens: 58, blur: 0.12, easing: .linear),
                    ]),
                    cut(0.88, 1.00, [
                        key(0.0, yaw: -8, pitch: 6, zoom: 1.04, panX: 0, panY: 0.02, lens: 50, blur: 0.06, easing: .easeOut),
                        key(1.0, yaw: -3, pitch: 6, zoom: 0.95, panX: 0, panY: 0.02, lens: 50, blur: 0.04, easing: .easeOut),
                    ]),
                ]
            case .midnightStudio:
                // Pro creator 5-shot midnight launch film:
                // 1) Tight rim-lit corner push -> 2) Wide dual amber/indigo studio reveal
                // 3) Smooth telephoto UI glide -> 4) High architectural sweep -> 5) Confident center hold.
                if short {
                    return [
                        cut(0.00, 0.45, [
                            key(0.0, yaw: -24, pitch: 8, zoom: 0.94, panX: 0.02, panY: 0.03, lens: 44, blur: 0.09, easing: .easeOut),
                            key(1.0, yaw: -14, pitch: 7, zoom: 1.08, panX: 0, panY: 0.02, lens: 48, blur: 0.11, easing: .linear),
                        ]),
                        cut(0.45, 1.00, [
                            key(0.0, yaw: 16, pitch: 4, zoom: 1.44, panX: -0.03, panY: -0.04, lens: 68, blur: 0.18, easing: .easeInOut),
                            key(1.0, yaw: 6, pitch: 6, zoom: 0.96, panX: 0, panY: 0.02, lens: 52, blur: 0.06, easing: .easeOut),
                        ]),
                    ]
                }
                return [
                    cut(0.00, 0.18, [
                        key(0.0, yaw: -32, pitch: 5, zoom: 1.54, panX: 0.07, panY: -0.04, lens: 74, blur: 0.20, easing: .easeOut),
                        key(1.0, yaw: -23, pitch: 4, zoom: 1.40, panX: 0.03, panY: -0.02, lens: 68, blur: 0.16, easing: .linear),
                    ]),
                    cut(0.18, 0.44, [
                        key(0.0, yaw: -20, pitch: 9, zoom: 0.92, panX: 0.02, panY: 0.04, lens: 42, blur: 0.08, easing: .easeInOut),
                        key(1.0, yaw: -10, pitch: 8, zoom: 1.04, panX: 0, panY: 0.02, lens: 46, blur: 0.09, easing: .linear),
                    ]),
                    cut(0.44, 0.70, [
                        key(0.0, yaw: 12, pitch: 3, zoom: 1.46, panX: -0.03, panY: -0.04, lens: 68, blur: 0.17, easing: .easeInOut),
                        key(1.0, yaw: 2, pitch: 3, zoom: 1.34, panX: 0.02, panY: -0.03, lens: 64, blur: 0.14, easing: .linear),
                    ]),
                    cut(0.70, 0.86, [
                        key(0.0, yaw: 28, pitch: 14, zoom: 1.10, panX: -0.04, panY: 0.03, lens: 56, blur: 0.12, easing: .easeOut),
                        key(1.0, yaw: 18, pitch: 12, zoom: 1.16, panX: -0.02, panY: 0.02, lens: 58, blur: 0.11, easing: .linear),
                    ]),
                    cut(0.86, 1.00, [
                        key(0.0, yaw: -9, pitch: 6, zoom: 1.04, panX: 0, panY: 0.02, lens: 52, blur: 0.06, easing: .easeOut),
                        key(1.0, yaw: -3, pitch: 6, zoom: 0.95, panX: 0, panY: 0.02, lens: 50, blur: 0.04, easing: .easeOut),
                    ]),
                ]
            case .ecosystemDesk:
                let pair = pair ?? DeskPair()
                // Signature paired Ecosystem Desk 5-shot editorial film:
                // 1) Wide establish across desktop + companion iPhone on MagSafe stand
                // 2) Telephoto close-up on the main desktop screen (left)
                // 3) Crisp editorial cut to the companion iPhone docked on the right
                // 4) High architectural 3/4 sweep across the full studio desk
                // 5) Balanced centered finale holding both devices together.
                if short {
                    return [
                        cut(0.00, 0.48, [
                            key(0.0, yaw: -16, pitch: 10, zoom: 0.88, panX: 0.04, panY: 0.04, lens: 42, blur: 0.08, easing: .easeOut),
                            key(1.0, yaw: -8, pitch: 8, zoom: 1.00, panX: 0.02, panY: 0.02, lens: 46, blur: 0.09, easing: .linear),
                        ]),
                        // Give the phone its own shot. A fast pull across both screens
                        // on short timelines made the recording difficult to follow.
                        cut(0.48, 0.72, [
                            on(pair.second, 0.0, yaw: -18, pitch: 6, closer: 0.94, lens: 66, blur: 0.10, easing: .easeInOut),
                            on(pair.second, 1.0, yaw: -14, pitch: 6, closer: 0.96, lens: 66, blur: 0.09, easing: .easeInOut),
                        ]),
                        cut(0.72, 1.00, [
                            key(0.0, yaw: -10, pitch: 8, zoom: 0.97, panX: 0.04, panY: 0.02, lens: 48, blur: 0.06, easing: .easeOut),
                            key(1.0, yaw: -6, pitch: 7, zoom: 0.92, panX: 0.04, panY: 0.02, lens: 48, blur: 0.05, easing: .easeOut),
                        ]),
                    ]
                }
                return [
                    cut(0.00, 0.24, [
                        key(0.0, yaw: -18, pitch: 10, zoom: 0.88, panX: 0.05, panY: 0.04, lens: 42, blur: 0.08, easing: .easeInOut),
                        key(1.0, yaw: -10, pitch: 9, zoom: 0.98, panX: 0.02, panY: 0.02, lens: 45, blur: 0.09, easing: .linear),
                    ]),
                    cut(0.24, 0.50, [
                        on(pair.main, 0.0, yaw: 10, pitch: 4, closer: 1.08, lens: 64, blur: 0.16, easing: .easeInOut),
                        on(pair.main, 1.0, yaw: 2, pitch: 4, closer: 1, lens: 62, blur: 0.13, easing: .linear),
                    ]),
                    cut(0.50, 0.72, [
                        on(pair.second, 0.0, yaw: -22, pitch: 6, closer: 1.06, lens: 70, blur: 0.12, easing: .easeOut),
                        on(pair.second, 1.0, yaw: -15, pitch: 6, closer: 1, lens: 66, blur: 0.10, easing: .linear),
                    ]),
                    cut(0.72, 0.88, [
                        key(0.0, yaw: 22, pitch: 14, zoom: 1.02, panX: 0.02, panY: 0.03, lens: 54, blur: 0.10, easing: .easeOut),
                        key(1.0, yaw: 14, pitch: 12, zoom: 1.08, panX: 0.02, panY: 0.02, lens: 56, blur: 0.10, easing: .linear),
                    ]),
                    cut(0.88, 1.00, [
                        key(0.0, yaw: -8, pitch: 7, zoom: 0.96, panX: 0.04, panY: 0.02, lens: 48, blur: 0.05, easing: .easeOut),
                        key(1.0, yaw: -3, pitch: 7, zoom: 0.90, panX: 0.04, panY: 0.02, lens: 48, blur: 0.04, easing: .easeOut),
                    ]),
                ]
            }
        }
    }

    /// The stand-in words a template's second line starts with.
    static let secondLine = "A second line about it"

    // The templates with a headline open on the device already in the frame (tilt-pop): the
    // first frame is the thumbnail feeds autoplay from, and an empty one reads as nothing there.
    static let first: [Template] = [
        Template(name: "Showcase", summary: "The device centred, your recording's colours, and an ending held on the result. Nothing but the app.",
                 look: "Studio", motion: .tiltSlide, wide: .center, headline: false, exit: nil),
        Template(name: "Straight", summary: "The device centred and dead straight, facing you square on: it rises in and holds. Nothing but the app.",
                 look: "Studio", motion: .frontOn, wide: .center, headline: false, exit: nil),
        Template(name: "Headline", summary: "The device on the right, turned toward a headline on the left.",
                 look: "Studio", motion: .tiltPop, wide: .right, headline: true, exit: nil),
        Template(name: "Feature", summary: "The device on the left, with a headline and a second line on the right to say what it does.",
                 look: "Studio", motion: .tiltPop, wide: .left, headline: true, subtitle: true, exit: nil),
        Template(name: "Spotlight", summary: "The device on the left under a low, hard light, with a headline on the right.",
                 look: "Dramatic", motion: .riseUp, wide: .left, headline: true, exit: nil),
        // Smaller in 16:9: the reflection lifts the device, and floating, it would reach the top.
        Template(name: "Midnight", summary: "The device centred on a dark stage with a floor reflection, orbs drifting up behind it. Nothing but the app.",
                 look: "Mirror", motion: .float, wide: .center, headline: false, exit: nil, wideScale: 0.8,
                 background: .orbs, grain: 0.25),
        Template(name: "Vertical", summary: "A 9:16 video for Reels, Shorts and TikTok: a big headline over the device, on a drifting background.",
                 look: "Studio", motion: .tiltPop, wide: .center, headline: true, exit: nil, aspect: .portrait,
                 background: .aurora),
        Template(name: "Launch", summary: "Opens and closes on a card with your app's name, with the app on a bright, drifting background between.",
                 look: "Daylight", motion: .float, wide: .center, headline: false, exit: nil, cards: true,
                 background: .aurora),
        Template(name: "Stage", summary: "The device centred in a plain dark studio, a soft light under it. Nothing but the app.",
                 look: "Stage", motion: .float, wide: .center, headline: false, exit: nil, wideScale: 0.8),
        Template(name: "Epic Concrete", summary: "An architectural concrete studio desk with glowing lamp, botanical planter, framed art, optical lens blur, and a multi-cut camera sequence.",
                 look: "Studio", motion: .static, wide: .center, headline: false, exit: nil, wideScale: 0.72, grain: 0.16,
                 stage: .concrete, studio: .soft, lightAngleDeg: -32, lensBlur: 0.18, bloom: 0.20, screenLight: 0.14, reflection: 0.0,
                 wideDeviceOverride: .monitor, wideColorOverride: .silver, choreography: .epicConcrete),
        Template(name: "Warm Desk", summary: "Oiled dark walnut desk with acoustic slats, charcoal felt mat, glowing tungsten lamp, and a sweeping multi-cut camera glide.",
                 look: "Studio", motion: .static, wide: .center, headline: false, exit: nil, wideScale: 0.72, grain: 0.14,
                 stage: .walnut, studio: .soft, lightAngleDeg: -42, lensBlur: 0.19, bloom: 0.26, screenLight: 0.22, reflection: 0.0,
                 wideDeviceOverride: .laptopOled, wideColorOverride: .silver, choreography: .warmWalnut),
        Template(name: "Daylight Desk", summary: "Pale Scandinavian oak desk against a bright plaster wall with morning louver light, white architectural lamp, and crisp cuts.",
                 look: "Daylight", motion: .static, wide: .center, headline: false, exit: nil, wideScale: 0.72, grain: 0.10,
                 stage: .oak, studio: .bright, lightAngleDeg: -22, lensBlur: 0.15, bloom: 0.16, screenLight: 0.08, reflection: 0.0,
                 wideDeviceOverride: .monitor, wideColorOverride: .silver, choreography: .daylightOak),
        Template(name: "Obsidian Desk", summary: "Honed Nero Marquina dark slate desk with stitched leather mat, Space Black hardware, warm lamp pool, and keynote camera sweeps.",
                 look: "Dramatic", motion: .static, wide: .center, headline: false, exit: nil, wideScale: 0.72, grain: 0.15,
                 stage: .obsidian, studio: .rim, lightAngleDeg: -55, lensBlur: 0.18, bloom: 0.26, screenLight: 0.24, reflection: 0.0,
                 wideDeviceOverride: .monitor, wideColorOverride: .black, choreography: .obsidianKeynote),
        Template(name: "Golden Loft", summary: "Sun-drenched golden-hour loft with smoked oak, Venetian blind sunset light, brass desk lamp, terracotta plant, and editorial cuts.",
                 look: "Studio", motion: .static, wide: .center, headline: false, exit: nil, wideScale: 0.72, grain: 0.14,
                 stage: .loft, studio: .soft, lightAngleDeg: -38, lensBlur: 0.18, bloom: 0.28, screenLight: 0.14, reflection: 0.0,
                 wideDeviceOverride: .laptopOled, wideColorOverride: .silver, choreography: .goldenLoft),
        Template(name: "Midnight Studio", summary: "Pro creator dark studio desk with dual amber/indigo wall wash, glowing tungsten lamp, cool keyboard lighting, and dramatic launch cuts.",
                 look: "Dramatic", motion: .static, wide: .center, headline: false, exit: nil, wideScale: 0.72, grain: 0.14,
                 stage: .midnight, studio: .rim, lightAngleDeg: -48, lensBlur: 0.19, bloom: 0.32, screenLight: 0.26, reflection: 0.0,
                 wideDeviceOverride: .monitor, wideColorOverride: .black, choreography: .midnightStudio),
        Template(name: "Ecosystem Desk", summary: "Your devices together on a walnut desk: a MacBook with an iPhone on its own MagSafe stand, cutting between both screens.",
                 look: "Studio", motion: .static, wide: .center, headline: false, exit: nil, wideScale: 0.70, grain: 0.14,
                 stage: .walnut, studio: .soft, lightAngleDeg: -40, lensBlur: 0.18, bloom: 0.26, screenLight: 0.20, reflection: 0.0,
                 wideDeviceOverride: .laptopOled, wideColorOverride: .silver, choreography: .ecosystemDesk),
    ]

    var builtInLook: Look? { own ?? Look.all.first { $0.name == look } }

    /// Where the device rests at an output shape.
    func placement(for aspect: OutputAspect) -> Placement {
        aspect.isWide() ? wide : headline ? .low : .center
    }

    /// The headline's centre (0...1 of the frame) at an output shape: on the free side of a wide
    /// frame, above the device in a tall one.
    func headlinePosition(for aspect: OutputAspect) -> (x: Float, y: Float) {
        guard aspect.isWide() else { return (0.5, 0.1) }
        return wide.pose.0 > 0 ? (0.27, 0.5) : (0.73, 0.5)
    }

    /// A wide device beside a headline in a wide frame: how far across, its size, its turn
    /// toward the words. Half the frame, so a two-line headline has the other half.
    static let besideWide: (x: Float, scale: Float, yaw: Float) = (0.15, 0.64, 12)

    /// How large a wide device is in a tall frame: most of the way across.
    static let wideInTall: Float = 0.88

    /// The device style the template leaves, from the project's. `wideDevice`: the device is
    /// wider than tall (a laptop, or a window recording floating alone).
    /// `wideGroup`: what's in the frame is (devices side by side), whatever the first of them.
    func style(from base: Style, aspect: OutputAspect, wideDevice: Bool = false, wideGroup: Bool = false) -> Style {
        var s = builtInLook?.style(from: base) ?? base
        let placement = placement(for: aspect)
        let resting = AppModel.restingScale(for: aspect)
        placement.apply(to: &s, resting: resting)
        // A basic placement keeps whatever size is set: start it from the shape's own, smaller
        // in a tall frame so the words have room above.
        if placement.scale == nil {
            s.deviceScale = aspect.isWide() ? wideScale ?? resting : headline ? (subtitle ? 0.6 : 0.64) : resting
        }
        // Across a tall frame a wide device has room to spare over and under it, and none beside.
        if wideDevice, !aspect.isWide(), placement.scale == nil { s.deviceScale = Self.wideInTall }
        // Moved the phone's way, a wide device would fill the words' half and run off the frame.
        if wideDevice || wideGroup, aspect.isWide(), headline, placement == .left || placement == .right {
            let side: Float = placement == .right ? 1 : -1
            (s.deviceX, s.deviceScale, s.deviceYawDeg) = (side * Self.besideWide.x, Self.besideWide.scale, -side * Self.besideWide.yaw)
        }
        // The whole look: a template without motion leaves the background still.
        s.bgMotion = background
        s.bgMotionSpeed = 0.8
        s.bgGrain = grain
        s.stage = stage
        s.stageRoom = true
        s.stageProps = true
        s.stagePropMask = StageProp.allMask
        s.stageMood = .auto
        if let studio { s.studio = studio }
        if let lightAngleDeg { s.lightAngleDeg = lightAngleDeg }
        s.lensBlur = lensBlur
        s.bloom = bloom
        s.screenLight = screenLight
        if let reflection { s.reflection = reflection }
        if hasCamera {
            // Template cuts define framing and focus, including across taps.
            s.cameraYawDeg = 0
            s.cameraPitchDeg = 0
            s.cameraPanX = 0
            s.cameraPanY = 0
            s.cameraDistance = 1
            s.cameraLens = 1
            s.focusOffset = 0
            s.autoZoom = 0
        }
        if stage != .none {
            // Adaptive device selection: wide/Mac recordings default to the desk's own Mac (a Studio Display or a MacBook Pro)
            // unless the user loaded a custom .glb model; phones/tablets/watches stay as they are.
            if wideDevice, let dev = wideDeviceOverride, s.deviceModel.isEmpty {
                s.deviceSize = dev
                s.flat = false
                s.screenOnly = false
                if let col = wideColorOverride { s.deviceColor = col }
            }
        }
        return s
    }

    /// The titles the template leaves: the project's, with its first as the headline (and its
    /// second as the second line), placed and sized, keeping their words. New ones are added
    /// where the project has none. `length` is the video's, in seconds.
    /// `accent`: the app's own colour; a white headline fades into it, top to bottom.
    func titles(from existing: [Title], aspect: OutputAspect, length: Double, wideDevice: Bool = false, accent: Rgb? = nil) -> [Title] {
        guard headline else { return existing }
        // Beside a wide device the words have half the frame: larger, on two lines, from the edge.
        let besideWide = wideDevice && aspect.isWide()
        // The headline is words: pictures stay as they are, drawn under them.
        let pictures = existing.filter(\.isPicture)
        var out = existing.filter { !$0.isPicture }
        let at = headlinePosition(for: aspect)
        let wideFrame = aspect.isWide()
        // Over the opening and again over the ending, the camera free between them to close in on
        // what happens (a headline the camera pushed in on would be hidden or cropped). A short
        // video, with no room for close-ups between, keeps it throughout.
        let long = length >= 7
        let start = min(long ? 0.4 : 0.8, max(0, length - 2))
        let duration = long ? min(3.2, max(2.4, length * 0.3)) : max(1, length - start - 0.9)
        func placed(_ title: Title, y: Float, size: Float) -> Title {
            var t = title
            (t.x, t.y, t.size) = (at.x, y, size)
            t.align = wideFrame ? .left : .center
            // Behind the device, so its motion passes in front of the words.
            t.depth = .back
            (t.start, t.duration) = (start, duration)
            return t
        }
        // With a second line the pair is centred on the headline's spot (stacked from it in a tall frame).
        let headlineY = subtitle && wideFrame ? at.y - 0.05 : at.y
        var first = placed(out.first ?? Title(), y: headlineY, size: 0.085)
        if !wideFrame {
            // In a tall frame, big and on two lines (three words or more), its top just under the
            // band the platforms cover: one line across the frame reads small, and at the spot
            // above the review would only move it down.
            if first.text.split(separator: " ").count >= 3, let two = Review.wrapped(first) { first = two }
            first.size = 0.1
            first.y += Float(Review.safeArea(aspect).minY + 0.008 - Review.bounds(first, aspect: aspect).minY)
        }
        if out.isEmpty { out.append(first) } else { out[0] = first }
        if subtitle {
            var second = out.count > 1 ? out[1] : Title()
            let added = out.count < 2
            if added {
                second.text = Self.secondLine
                second.weight = .medium
            }
            second = placed(second, y: headlineY + (wideFrame ? 0.115 : 0.075), size: 0.042)
            // Stacked under the headline as it is in a tall frame.
            if !wideFrame { second.y += Float(Review.bounds(first, aspect: aspect).maxY + 0.012 - Review.bounds(second, aspect: aspect).minY) }
            // Arrives just after the headline and leaves with it (placed gives both the same span).
            if added, second.duration > 0.5 { (second.start, second.duration) = (second.start + 0.25, second.duration - 0.25) }
            if out.count > 1 { out[1] = second } else { out.append(second) }
        }
        if besideWide { out = Self.besideWideDevice(out, subtitle: subtitle, deviceOnRight: wide.pose.0 > 0) }
        if let accent, !out.isEmpty, out[0].color.r > 0.9, out[0].color.g > 0.9, out[0].color.b > 0.9 {
            out[0].gradient = true
            out[0].color2 = accent
        }
        if long {
            // The headline again over the ending hold (in place of one an earlier template left).
            let used = subtitle ? 2 : 1
            out = Array(out.prefix(used)) + out.dropFirst(used).filter { $0.text != out[0].text }
            var again = out[0]
            again.id = UUID()
            again.start = max(out[0].start + out[0].duration + 1.5, length - 2.4)
            again.duration = length - again.start - 0.1
            if again.duration >= 1.2 { out.append(again) }
        }
        return pictures + out
    }

    /// A headline beside the device in a wide frame, on the side away from it, lined up on its
    /// left, in the frame's middle: for a wide device larger and on two lines, from the edge (8%
    /// in), as `besideWideDevice` sets a template's; for a phone, at the template's spot.
    static func beside(_ title: Title, deviceOnRight: Bool, wide: Bool) -> Title {
        var t = title
        (t.align, t.y) = (.left, 0.5)
        guard wide else {
            t.x = deviceOnRight ? 0.27 : 0.73
            return t
        }
        t.size = max(t.size, 0.102)
        t.text = twoLines(t.text)
        let w = Float(TitleRenderer.box(t, frame: CGSize(width: 1920, height: 1080)).width)
        t.x = deviceOnRight ? 0.08 + w / 2 : 0.92 - w / 2
        return t
    }

    /// The headline (and second line) beside a wide device: the headline larger and on two
    /// lines, the pair stacked about the frame's middle, each from the edge on the words' side
    /// (8% in), the device having the other half.
    static func besideWideDevice(_ titles: [Title], subtitle: Bool, deviceOnRight: Bool) -> [Title] {
        guard !titles.isEmpty else { return titles }
        var out = titles
        let frame = CGSize(width: 1920, height: 1080)
        out[0].size *= 1.2
        out[0].text = twoLines(out[0].text)
        let gap: Float = 0.03
        let heights = out.prefix(subtitle ? 2 : 1).map { Float(TitleRenderer.box($0, frame: frame).height) }
        var y = 0.5 - (heights.reduce(0, +) + gap * Float(heights.count - 1)) / 2
        for i in heights.indices {
            let w = Float(TitleRenderer.box(out[i], frame: frame).width)
            out[i].x = deviceOnRight ? 0.08 + w / 2 : 0.92 - w / 2
            out[i].y = y + heights[i] / 2
            y += heights[i] + gap
        }
        return out
    }

    /// `text` on two lines of about the same length, broken between words; as it is when it's
    /// already on more than one line or is one word.
    static func twoLines(_ text: String) -> String {
        guard !text.contains("\n") else { return text }
        let words = text.split(separator: " ")
        guard words.count > 1 else { return text }
        let total = text.count
        var best = 1, bestDiff = Int.max
        for i in 1..<words.count {
            let first = words[..<i].joined(separator: " ").count
            let diff = abs(first - (total - first - 1))
            if diff < bestDiff { (best, bestDiff) = (i, diff) }
        }
        return words[..<best].joined(separator: " ") + "\n" + words[best...].joined(separator: " ")
    }

    /// The camera and device moves the template leaves: with a headline, only the device's;
    /// with a desk choreography, replaces camera moves with its multi-shot sequence (keeping device moves).
    /// `pair`: a second device beside the first, on any desk: the camera cuts between the two.
    /// `tall`: a phone by itself, whose close-ups keep all of it in the frame.
    func shots(from existing: [CameraShot], length: Double = 8, pair: DeskPair? = nil, tall: Bool = false,
               computer: Bool = false) -> [CameraShot] {
        if let moves { return existing.filter(\.isDevice) + moves(max(0.1, length), computer) }
        if let choreography {
            let sequence: DeskChoreography = pair != nil ? .ecosystemDesk : choreography == .ecosystemDesk ? .warmWalnut : choreography
            var cuts = sequence.shots(length: length, pair: pair)
            if tall, pair == nil {
                // Closer than this its top or bottom would be cut off, unless it's in the middle.
                for i in cuts.indices {
                    for k in cuts[i].keys.indices where cuts[i].keys[k].zoom > 1.08 {
                        cuts[i].keys[k].zoom = min(cuts[i].keys[k].zoom, 1.27)
                        cuts[i].keys[k].panY = cuts[i].keys[k].pitch > 10 ? -0.022 : 0 // (from above it sits higher)
                    }
                }
            }
            return existing.filter(\.isDevice) + cuts
        }
        return headline ? existing.filter(\.isDevice) : existing
    }
}

extension AppModel {
    /// The app's own colour, read once from an early frame of its recording (see `accentColor`).
    var recordingAccent: Rgb? {
        guard let input, let poster = preview.poster else { return nil }
        if let cached = AccentCache.shared.colours[input] { return cached }
        let found = accentColor(poster)
        AccentCache.shared.colours[input] = found
        return found
    }

    /// The colour a white headline fades into: the brand's accent or the recording's, when it stands
    /// out from the background (an orange headline end on an orange background would vanish).
    var headlineAccent: Rgb? {
        guard let accent = brandKit.isEmpty ? recordingAccent : brandKit.accentColor else { return nil }
        let behind: [Rgb] = backgroundMode == .auto ? preview.palette : [rgbColor(color1), rgbColor(color2)]
        let a = Review.luminance(accent)
        return behind.allSatisfy { Review.contrast(a, Review.luminance($0)) >= 2.5 } ? accent : nil
    }

    /// The device is wider than tall: a laptop, Studio Display, or a landscape recording floating alone.
    var deviceIsWide: Bool {
        ([.laptop, .laptop16, .laptopOled, .laptop16Oled, .monitor, .monitorXdr, .imac].contains(style.deviceSize) && !style.screenOnly)
            || (preview.videoSize.width > preview.videoSize.height && DeviceSize.isComputerScreen(pixels: preview.videoSize))
            || (style.screenOnly && preview.videoSize.width > preview.videoSize.height)
    }

    /// Wider than tall together: a wide device, or several standing side by side.
    var groupIsWide: Bool { deviceIsWide || deviceTracks.contains { $0.linked && !$0.hidden } }

    /// The two devices the desk's camera cuts between, with the project's style, placement and
    /// device rows as given. The second one's cut needs a screen there for the whole shot: a
    /// hidden row, a watch or a clip that ends early would leave an empty close-up (nil).
    func deskPair(style: Style, placement: PrimaryPlacement, rows: [DeviceTrack]) -> DeskPair? {
        guard let first = rows.first, !first.hidden, !first.deviceSize.isWatch,
              first.duration >= preview.trimStart + 0.72 * (preview.trimEnd - preview.trimStart) else { return nil }
        let arranger = MultiDeviceLayout.arranger(primaryStyle: style, primaryAspect: shownAspect, tracks: [first], frame: frameAspect)
        let spots = [DeviceSpot(x: placement.posX, y: placement.posY, z: placement.posZ, scale: placement.scale, yaw: style.deviceYawDeg),
                     DeviceSpot(x: first.posX, y: first.posY, z: first.posZ, scale: first.scale, yaw: first.yawDeg)]
        let shots = spots.indices.map { i in
            let c = arranger.closeUp(on: i, in: spots)
            return DeskPair.CloseUp(panX: c.panX, panY: c.panY, zoom: c.zoom, focus: c.focus)
        }
        return DeskPair(main: shots[0], second: shots[1])
    }

    /// Applies a template in one undo step. It keeps the recording and its cuts, and the words of
    /// titles that are already there. A template with a headline removes the camera's moves; a
    /// straight one (Front On) takes the turns out of them.
    /// `cardName` is the app's name for a template with cards, when the cards don't have one yet;
    /// without a name there are no cards (they would be blank).
    func apply(_ template: Template, cardName: String? = nil) {
        checkpoint()
        endTemplatePreview()
        let before = styleBeforeTemplate
        style = before
        defer { lastTemplate = (before, style) }
        // Before there's a recording, what carries over to it: the format, look and motion.
        if input == nil {
            if let shape = template.aspect { aspect = shape }
            if let look = template.builtInLook { apply(look) }
            motion = template.motion
            style = template.style(from: style, aspect: aspect, wideDevice: deviceIsWide, wideGroup: groupIsWide)
            return
        }
        // The director's shots, framed for the layout before: framed again for this one.
        let directed = !template.hasCamera && hasDirectorMove
        if let shape = template.aspect { aspect = shape }
        if let look = template.builtInLook { apply(look) }
        motion = template.motion
        style = template.style(from: style, aspect: aspect, wideDevice: deviceIsWide, wideGroup: groupIsWide)
        // Any desk stands every device on it, not the first alone.
        if template.choreography != nil, hasMultipleDevices { applyLayoutWithoutCheckpoint(.ecosystemDesk) }
        shots = template.shots(from: shots, length: preview.trimEnd - preview.trimStart,
                               pair: deskPair(style: style, placement: primaryPlacement, rows: deviceTracks.filter { $0.lane == nil }),
                               tall: !groupIsWide && frameAspect > 1, computer: deviceIsWide)
        if template.hasCamera { selectedShot = nil }

        if template.headline {
            let new = titles.isEmpty
            titles = template.titles(from: titles, aspect: aspect, length: preview.trimEnd - preview.trimStart,
                                     wideDevice: groupIsWide, accent: headlineAccent)
            // New words are a placeholder: put the cursor in them, so they get replaced.
            selectedTitle = titles.first?.id
            if new { editingTitle = titles.first?.id }
        }

        setExit(template.exit, step: false)

        // The name on the cards is only ever what was typed, so a stand-in never ends up in an export.
        if template.cards, cards.name.isEmpty, let typed = cardName?.trimmingCharacters(in: .whitespacesAndNewlines), !typed.isEmpty {
            cards.name = typed
        }
        cards.intro = template.cards && !cards.name.isEmpty
        cards.outro = template.cards && !cards.name.isEmpty
        // A template whose background moves puts its cards on it.
        if template.cards { cards.background = template.background == .none ? .colours : .scene }
        if directed, applyDirector() { selectedShot = nil }
        // A straight template means straight all through: the camera's and the device's moves
        // keep their zooms and pans but lose their turns, and moves that only turn go.
        if template.motion == .frontOn {
            shots = shots.compactMap { $0.kind == .orbit || $0.kind == .sweep ? nil : $0.straightened }
        }
        // A laptop's new hand is seen from over the deck.
        if before.hand == 0, handIsOnDeck, !shots.contains(where: { !$0.isDevice }), Hands.cameraIsUntouched(style) {
            Hands.lookAtTrackpad(&style)
        }
    }
}

extension CameraShot {
    /// The move with no turn, tilt or roll in any keyframe: it only zooms and pans.
    var straightened: CameraShot {
        var s = self
        for i in s.keys.indices {
            (s.keys[i].yaw, s.keys[i].pitch, s.keys[i].roll) = (0, 0, 0)
        }
        return s
    }
}
