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
    /// How the device leaves. Beside a headline it drops away: a slide would carry it across the words.
    let exit: TransitionKind?
    /// Opens on an intro card and closes on an outro card with the project's name.
    let cards: Bool

    var id: String { name }

    static let all: [Template] = [
        Template(name: "Showcase", summary: "The device centred, your recording's colours, and a clean exit. Nothing but the app.",
                 look: "Studio", motion: .tiltSlide, wide: .center, headline: false, exit: .drop, cards: false),
        Template(name: "Headline", summary: "The device on the right, turned toward a headline on the left.",
                 look: "Studio", motion: .slideIn, wide: .right, headline: true, exit: .drop, cards: false),
        Template(name: "Spotlight", summary: "The device on the left under a low, hard light, with a headline on the right.",
                 look: "Dramatic", motion: .riseUp, wide: .left, headline: true, exit: .drop, cards: false),
        Template(name: "Launch", summary: "Opens and closes on a card with your app's name, with the app on a bright background between.",
                 look: "Daylight", motion: .float, wide: .center, headline: false, exit: nil, cards: true),
    ]

    /// Where the device rests at an output shape.
    func placement(for aspect: OutputAspect) -> Placement {
        aspect == .landscape ? wide : headline ? .low : .center
    }

    /// The headline's centre (0...1 of the frame) and alignment at an output shape: on the free
    /// side of a wide frame, above the device in a tall one.
    func headlinePosition(for aspect: OutputAspect) -> (x: Float, y: Float, align: TitleAlign) {
        guard aspect == .landscape else { return (0.5, 0.1, .center) }
        let deviceX = wide.pose.0
        return deviceX > 0 ? (0.27, 0.5, .left) : (0.73, 0.5, .left)
    }
}

extension AppModel {
    /// Applies a template in one undo step. It keeps the recording and its cuts, and the words of
    /// a headline that is already there. A template with a headline removes the camera's moves.
    /// `cardName` is the app's name for a template with cards, when the cards don't have one yet;
    /// without a name there are no cards (they would be blank).
    func apply(_ template: Template, cardName: String? = nil) {
        checkpoint()
        if let look = Look.all.first(where: { $0.name == template.look }) { apply(look) }
        motion = template.motion
        let placement = template.placement(for: aspect)
        var s = style
        placement.apply(to: &s, resting: Self.restingScale(for: aspect))
        // A basic placement keeps whatever size is set: start it from the shape's own, smaller
        // in a tall frame so the headline has room above.
        if placement.scale == nil {
            s.deviceScale = aspect != .landscape && template.headline ? 0.64 : Self.restingScale(for: aspect)
        }
        style = s

        if template.headline {
            shots.removeAll { !$0.isDevice }
            let new = titles.isEmpty
            var title = titles.first ?? Title()
            let at = template.headlinePosition(for: aspect)
            (title.x, title.y, title.align) = (at.x, at.y, at.align)
            title.size = 0.085
            // Behind the device, so its motion passes in front of the words.
            title.depth = .back
            // On screen for the whole video, clear of the entrance and the exit.
            let length = preview.trimEnd - preview.trimStart
            title.start = min(0.8, max(0, length - 2))
            title.duration = max(1, length - title.start - 0.9)
            if new { titles.append(title) } else { titles[0] = title }
            // New words are a placeholder: put the cursor in them, so they get replaced.
            selectedTitle = title.id
            if new { editingTitle = title.id }
        }

        setExit(template.exit, step: false)

        // The name on the cards is only ever what was typed, so a stand-in never ends up in an export.
        if template.cards, cards.name.isEmpty, let typed = cardName?.trimmingCharacters(in: .whitespacesAndNewlines), !typed.isEmpty {
            cards.name = typed
        }
        cards.intro = template.cards && !cards.name.isEmpty
        cards.outro = template.cards && !cards.name.isEmpty
    }
}
