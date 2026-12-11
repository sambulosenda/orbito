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

    var id: String { name }

    /// The stand-in words a template's second line starts with.
    static let secondLine = "A second line about it"

    // The templates with a headline open on the device already in the frame (tilt-pop): the
    // first frame is the thumbnail feeds autoplay from, and an empty one reads as nothing there.
    static let all: [Template] = [
        Template(name: "Showcase", summary: "The device centred, your recording's colours, and an ending held on the result. Nothing but the app.",
                 look: "Studio", motion: .tiltSlide, wide: .center, headline: false, exit: nil),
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

    /// A wide device beside a headline in a wide frame: how far across, its size, its turn
    /// toward the words. Half the frame, so a two-line headline has the other half.
    static let besideWide: (x: Float, scale: Float, yaw: Float) = (0.15, 0.64, 12)

    /// The device style the template leaves, from the project's. `wideDevice`: the device is
    /// wider than tall (a laptop, or a window recording floating alone).
    func style(from base: Style, aspect: OutputAspect, wideDevice: Bool = false) -> Style {
        var s = builtInLook?.style(from: base) ?? base
        let placement = placement(for: aspect)
        let resting = AppModel.restingScale(for: aspect)
        placement.apply(to: &s, resting: resting)
        // A basic placement keeps whatever size is set: start it from the shape's own, smaller
        // in a tall frame so the words have room above.
        if placement.scale == nil {
            s.deviceScale = aspect == .landscape ? wideScale ?? resting : headline ? (subtitle ? 0.6 : 0.64) : resting
        }
        // Moved the phone's way, a wide device would fill the words' half and run off the frame.
        if wideDevice, aspect == .landscape, headline, placement == .left || placement == .right {
            let side: Float = placement == .right ? 1 : -1
            (s.deviceX, s.deviceScale, s.deviceYawDeg) = (side * Self.besideWide.x, Self.besideWide.scale, -side * Self.besideWide.yaw)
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
    /// `accent`: the app's own colour; a white headline fades into it, top to bottom.
    func titles(from existing: [Title], aspect: OutputAspect, length: Double, wideDevice: Bool = false, accent: Rgb? = nil) -> [Title] {
        guard headline else { return existing }
        // Beside a wide device the words have half the frame: larger, on two lines, from the edge.
        let besideWide = wideDevice && aspect == .landscape
        // The headline is words: pictures stay as they are, drawn under them.
        let pictures = existing.filter(\.isPicture)
        var out = existing.filter { !$0.isPicture }
        let at = headlinePosition(for: aspect)
        let wideFrame = aspect == .landscape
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

    /// The camera and device moves the template leaves: with a headline, only the device's.
    func shots(from existing: [CameraShot]) -> [CameraShot] {
        headline ? existing.filter(\.isDevice) : existing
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

    /// The device is wider than tall: a laptop, or a landscape recording floating alone.
    var deviceIsWide: Bool {
        style.deviceSize == .laptop && !style.screenOnly
            || style.screenOnly && preview.videoSize.width > preview.videoSize.height
    }

    /// Applies a template in one undo step. It keeps the recording and its cuts, and the words of
    /// titles that are already there. A template with a headline removes the camera's moves.
    /// `cardName` is the app's name for a template with cards, when the cards don't have one yet;
    /// without a name there are no cards (they would be blank).
    func apply(_ template: Template, cardName: String? = nil) {
        checkpoint()
        endTemplatePreview()
        // Before there's a recording, what carries over to it: the format, look and motion.
        if input == nil {
            if let shape = template.aspect { aspect = shape }
            if let look = template.builtInLook { apply(look) }
            motion = template.motion
            style = template.style(from: style, aspect: aspect, wideDevice: deviceIsWide)
            return
        }
        // The director's shots, framed for the layout before: framed again for this one.
        let directed = hasDirectorMove
        if let shape = template.aspect { aspect = shape }
        if let look = template.builtInLook { apply(look) }
        motion = template.motion
        style = template.style(from: style, aspect: aspect, wideDevice: deviceIsWide)
        shots = template.shots(from: shots)

        if template.headline {
            let new = titles.isEmpty
            titles = template.titles(from: titles, aspect: aspect, length: preview.trimEnd - preview.trimStart,
                                     wideDevice: deviceIsWide, accent: headlineAccent)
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
