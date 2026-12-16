import AnimatorKit
import AppKit
import SwiftUI

/// A project's look: device style (including placement), background and motion preset.
/// Copy Look in one project, Paste Look in another, for a series that matches.
struct ProjectLook: Codable {
    var style: Style
    var backgroundMode: BackgroundMode
    var color1: Rgb
    var color2: Rgb
    var backgroundImage: URL?
    var motion: MotionPreset
}

extension NSPasteboard.PasteboardType {
    static let titleStyle = NSPasteboard.PasteboardType("com.sambulosenda.demoanimator.title-style")
    static let projectLook = NSPasteboard.PasteboardType("com.sambulosenda.demoanimator.look")
}

extension AppModel {
    /// Copy Style acts on the selected title; with none selected it copies the whole look.
    var styleTargetIsTitle: Bool { selectedTitle.map { id in titles.contains { $0.id == id } } ?? false }

    func copyStyle() {
        let pb = NSPasteboard.general
        if styleTargetIsTitle, let t = titles.first(where: { $0.id == selectedTitle }),
           let data = try? JSONEncoder().encode(TitleStyle(t)) {
            pb.clearContents()
            pb.setData(data, forType: .titleStyle)
        } else if input != nil, let data = try? JSONEncoder().encode(currentLook) {
            pb.clearContents()
            pb.setData(data, forType: .projectLook)
        }
    }

    /// Pastes a copied title style onto the selected title (or every title), or a copied look onto
    /// the project. One undo step either way. Which it is follows what the paste is aimed at, as
    /// Copy does: with a title selected (or all of them asked for) only a title's style is
    /// pasted, never a look over the whole project.
    func pasteStyle(toAllTitles: Bool = false) {
        let pb = NSPasteboard.general
        if toAllTitles || styleTargetIsTitle {
            guard let data = pb.data(forType: .titleStyle), let style = try? JSONDecoder().decode(TitleStyle.self, from: data) else {
                NSSound.beep()
                notify(pb.data(forType: .projectLook) == nil
                    ? "There's no title style to paste. Select a title and choose Copy Title Style first."
                    : toAllTitles ? "What's copied is a look, not a title's style, so there is nothing to give the titles."
                    : "What's copied is a look, not a title's style. To paste the look, click away from the title first.")
                return
            }
            // All titles means all words: a text style has nothing to give a picture.
            let targets = toAllTitles ? Set(titles.filter { !$0.isPicture }.map(\.id)) : Set([selectedTitle].compactMap { $0 })
            guard !targets.isEmpty else { NSSound.beep(); return }
            checkpoint()
            for i in titles.indices where targets.contains(titles[i].id) { style.apply(to: &titles[i]) }
        } else if let data = pb.data(forType: .projectLook), let look = try? JSONDecoder().decode(ProjectLook.self, from: data),
                  input != nil {
            checkpoint()
            var s = look.style
            s.motionDelay = style.motionDelay   // derived from the intro card, not part of a look
            style = s
            backgroundMode = look.backgroundMode
            color1 = color(look.color1)
            color2 = color(look.color2)
            backgroundImage = look.backgroundImage
            motion = look.motion
        } else {
            NSSound.beep()
        }
    }

    private var currentLook: ProjectLook {
        ProjectLook(style: style, backgroundMode: backgroundMode, color1: rgbColor(color1), color2: rgbColor(color2),
                    backgroundImage: backgroundImage, motion: motion)
    }
}
