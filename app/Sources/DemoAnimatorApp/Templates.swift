import AnimatorKit
import SwiftUI

/// A whole-video style in one click: a look, a motion, where the device rests, a headline beside
/// it (above it in a tall frame), and how the video opens and closes. Everything a template sets
/// is an ordinary setting afterwards, and applying one is a single undo step.
///
/// A template with a headline is a composed shot: the device and the words share the frame, so
/// it takes the camera's zooms out (a zoom brings the device to the middle, over the words).
/// They come back as suggestions on the timeline.
struct Template: Identifiable {
    let name: String
    let summary: String
    /// A built-in look's name.
    let look: String
    let motion: MotionPreset
    /// Where the device rests in a wide frame. A tall frame has no room beside the device, so
    /// there it sits low with the headline above (centred when there's no headline).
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

    var id: String { name }

    /// The stand-in words a template's second line starts with.
    static let secondLine = "A second line about it"

    static let all: [Template] = [
        Template(name: "Showcase", summary: "The device centred, your recording's colours, and an ending held on the result. Nothing but the app.",
                 look: "Studio", motion: .tiltSlide, wide: .center, headline: false, exit: nil),
        Template(name: "Headline", summary: "The device on the right, turned toward a headline on the left.",
                 look: "Studio", motion: .slideIn, wide: .right, headline: true, exit: nil),
        Template(name: "Feature", summary: "The device on the left, with a headline and a second line on the right to say what it does.",
                 look: "Studio", motion: .riseUp, wide: .left, headline: true, subtitle: true, exit: nil),
        Template(name: "Spotlight", summary: "The device on the left under a low, hard light, with a headline on the right.",
                 look: "Dramatic", motion: .riseUp, wide: .left, headline: true, exit: nil),
        // Smaller in 16:9: the reflection lifts the device, and floating, it would reach the top.
        Template(name: "Midnight", summary: "The device centred on a dark stage with a floor reflection, orbs drifting up behind it. Nothing but the app.",
                 look: "Mirror", motion: .float, wide: .center, headline: false, exit: nil, wideScale: 0.8,
                 background: .orbs, grain: 0.25),
        Template(name: "Vertical", summary: "A 9:16 video for Reels, Shorts and TikTok: a big headline over the device, on a drifting background.",
                 look: "Studio", motion: .riseUp, wide: .center, headline: true, exit: nil, aspect: .portrait,
                 background: .aurora),
        Template(name: "Launch", summary: "Opens and closes on a card with your app's name, with the app on a bright, drifting background between.",
                 look: "Daylight", motion: .float, wide: .center, headline: false, exit: nil, cards: true,
                 background: .aurora),
    ]

    var builtInLook: Look? { Look.all.first { $0.name == look } }

    /// Where the device rests at an output shape.
    func placement(for aspect: OutputAspect) -> Placement {
        aspect == .landscape ? wide : headline ? .low : .center
    }

    /// The headline's centre (0...1 of the frame) at an output shape: on the free side of a wide
    /// frame, above the device in a tall one.
    func headlinePosition(for aspect: OutputAspect) -> (x: Float, y: Float) {
        guard aspect == .landscape else { return (0.5, 0.1) }
        return wide.pose.0 > 0 ? (0.27, 0.5) : (0.73, 0.5)
    }

    /// The device style the template leaves, from the project's.
    func style(from base: Style, aspect: OutputAspect) -> Style {
        var s = builtInLook?.style(from: base) ?? base
        let placement = placement(for: aspect)
        let resting = AppModel.restingScale(for: aspect)
        placement.apply(to: &s, resting: resting)
        // A basic placement keeps whatever size is set: start it from the shape's own, smaller
        // in a tall frame so the words have room above.
        if placement.scale == nil {
            s.deviceScale = aspect == .landscape ? wideScale ?? resting : headline ? (subtitle ? 0.6 : 0.64) : resting
        }
        // The whole look: a template without motion leaves the background still.
        s.bgMotion = background
        s.bgMotionSpeed = 0.8
        s.bgGrain = grain
        return s
    }

    /// The titles the template leaves: the project's, with its first as the headline (and its
    /// second as the second line), placed and sized, keeping their words. New ones are added
    /// where the project has none. `length` is the video's, in seconds.
    func titles(from existing: [Title], aspect: OutputAspect, length: Double) -> [Title] {
        guard headline else { return existing }
        // The headline is words: pictures stay as they are, drawn under them.
        let pictures = existing.filter(\.isPicture)
        var out = existing.filter { !$0.isPicture }
        let at = headlinePosition(for: aspect)
        let wideFrame = aspect == .landscape
        // On screen for the whole video, clear of the entrance and the exit.
        let start = min(0.8, max(0, length - 2))
        let duration = max(1, length - start - 0.9)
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
        let first = placed(out.first ?? Title(), y: headlineY, size: 0.085)
        if out.isEmpty { out.append(first) } else { out[0] = first }
        if subtitle {
            var second = out.count > 1 ? out[1] : Title()
            let added = out.count < 2
            if added {
                second.text = Self.secondLine
                second.weight = .medium
            }
            second = placed(second, y: headlineY + (wideFrame ? 0.115 : 0.075), size: 0.042)
            // Arrives just after the headline and leaves with it (placed gives both the same span).
            if added, second.duration > 0.5 { (second.start, second.duration) = (second.start + 0.25, second.duration - 0.25) }
            if out.count > 1 { out[1] = second } else { out.append(second) }
        }
        return pictures + out
    }

    /// The camera and device moves the template leaves: with a headline, only the device's.
    func shots(from existing: [CameraShot]) -> [CameraShot] {
        headline ? existing.filter(\.isDevice) : existing
    }
}

extension AppModel {
    /// Applies a template in one undo step. It keeps the recording and its cuts, and the words of
    /// titles that are already there. A template with a headline removes the camera's moves.
    /// `cardName` is the app's name for a template with cards, when the cards don't have one yet;
    /// without a name there are no cards (they would be blank).
    func apply(_ template: Template, cardName: String? = nil) {
        checkpoint()
        endTemplatePreview()
        // The director's shots, framed for the layout before: framed again for this one.
        let directed = hasDirectorMove
        if let shape = template.aspect { aspect = shape }
        if let look = template.builtInLook { apply(look) }
        motion = template.motion
        style = template.style(from: style, aspect: aspect)
        shots = template.shots(from: shots)

        if template.headline {
            let new = titles.isEmpty
            titles = template.titles(from: titles, aspect: aspect, length: preview.trimEnd - preview.trimStart)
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
    }
}
