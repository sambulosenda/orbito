import AnimatorKit
import AppKit
import SwiftUI

/// A look you saved: the device's style (lighting, shadow, placement, lens effects; not its
/// motion) and the background. Shown with the built-in looks and applied the same way.
struct SavedLook: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var style: Style
    var background: BackgroundMode
    var color1: Rgb
    var color2: Rgb
    var backgroundImage: URL?

    var look: Look {
        let saved = style
        return Look(name: name, summary: "Your look", background: background, colors: (color1, color2),
                    adjust: { $0.copyLook(from: saved) }, userID: id, backgroundImage: backgroundImage)
    }
}

/// Motion you saved: a motion preset with its speed, bounce and motion blur, and optionally the
/// camera and device moves (at their times from the trim start).
struct SavedMotion: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var motion: MotionPreset
    var speed: Float
    var bounce: Float
    var blur: Float
    var autoZoom: Float
    var zoomHold: Float
    /// Nil or empty: applying keeps the project's own moves.
    var shots: [CameraShot]?

    var summary: String {
        let base = motionPresets.first { $0.preset == motion }?.title ?? "Motion"
        let n = shots?.count ?? 0
        return n > 0 ? "\(base) with \(n) move\(n == 1 ? "" : "s")" : base
    }
}

extension Style {
    /// Takes `other`'s look (device, light, shadow, placement and lens effects), keeping this
    /// style's motion and tap settings.
    mutating func copyLook(from o: Style) {
        cornerRadius = o.cornerRadius
        deviceScale = o.deviceScale
        shadowSoftness = o.shadowSoftness
        shadowOpacity = o.shadowOpacity
        lightAngleDeg = o.lightAngleDeg
        reflection = o.reflection
        flat = o.flat
        screenCorner = o.screenCorner
        rippleSize = o.rippleSize
        rippleColor = o.rippleColor
        rippleAutoColor = o.rippleAutoColor
        rippleShape = o.rippleShape
        rippleOpacity = o.rippleOpacity
        deviceX = o.deviceX
        deviceY = o.deviceY
        deviceYawDeg = o.deviceYawDeg
        devicePitchDeg = o.devicePitchDeg
        deviceRollDeg = o.deviceRollDeg
        deviceModel = o.deviceModel
        deviceColor = o.deviceColor
        deviceSize = o.deviceSize
        watchBand = o.watchBand
        deviceLogo = o.deviceLogo
        lidIntro = o.lidIntro
        keyLight = o.keyLight
        keyLightAuto = o.keyLightAuto
        studio = o.studio
        envIntensity = o.envIntensity
        envYawDeg = o.envYawDeg
        envBackground = o.envBackground
        envPitchDeg = o.envPitchDeg
        envContrast = o.envContrast
        lensBlur = o.lensBlur
        focusOffset = o.focusOffset
        bloom = o.bloom
        bloomThreshold = o.bloomThreshold
        bloomSpread = o.bloomSpread
        screenLight = o.screenLight
        pattern = o.pattern
        patternColor = o.patternColor
        patternOpacity = o.patternOpacity
        patternSize = o.patternSize
        patternWeight = o.patternWeight
        patternRotationDeg = o.patternRotationDeg
        bgVideoBlur = o.bgVideoBlur
        bgVideoDim = o.bgVideoDim
        bgImageBlur = o.bgImageBlur
        bgImageDim = o.bgImageDim
        bgGradient = o.bgGradient
        bgGradientAngleDeg = o.bgGradientAngleDeg
        bgBlend = o.bgBlend
        bgBlendColor = o.bgBlendColor
        bgBlendOpacity = o.bgBlendOpacity
        bgMotion = o.bgMotion
        bgMotionSpeed = o.bgMotionSpeed
        bgMotionAmount = o.bgMotionAmount
        bgGrain = o.bgGrain
        grainWholeFrame = o.grainWholeFrame
        bgEven = o.bgEven
        vignette = o.vignette
        vignetteSoftness = o.vignetteSoftness
        bgParallax = o.bgParallax
        clay = o.clay
        clayColor = o.clayColor
        customFinish = o.customFinish
        customFinishColor = o.customFinishColor
        hideNotch = o.hideNotch
        hand = o.hand
        handLeft = o.handLeft
        handThumb = o.handThumb
        handHold = o.handHold
        handBoth = o.handBoth
        handTouchScreen = o.handTouchScreen
        handPointer = o.handPointer
        screenSharpen = o.screenSharpen
        gradeExposure = o.gradeExposure
        gradeContrast = o.gradeContrast
        gradeSaturation = o.gradeSaturation
        glow = o.glow
        glowColor = o.glowColor
        lights = o.lights
        roomLight = o.roomLight
        realShadows = o.realShadows
    }
}

/// Saved looks and motions, kept for every project in Application Support.
struct PresetLibrary: Codable {
    var looks: [SavedLook] = []
    var motions: [SavedMotion] = []
    /// Your brand kit (nil: none set up).
    var brand: BrandKit? = nil
    /// Title styles you saved (nil in libraries saved before text presets).
    var texts: [TextPreset]? = nil
    var captionLooks: [SavedCaptionLook]? = nil
    /// Whole scenes, in a file made to be sent only (they are kept in `TemplateStore`).
    var templates: [PackedTemplate]? = nil

    /// DEMO_ANIMATOR_PRESETS_FILE overrides it (tests). A test copy of the app, with a bundle id of
    /// its own, has a folder of its own: what is saved in it stays out of the user's presets.
    static var url: URL {
        if let path = ProcessInfo.processInfo.environment["DEMO_ANIMATOR_PRESETS_FILE"] { return URL(fileURLWithPath: path) }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Orbito", isDirectory: true)
        return url(in: dir, bundleID: Bundle.main.bundleIdentifier)
    }

    static func url(in folder: URL, bundleID: String?) -> URL {
        let own = bundleID == nil || bundleID == "com.sambulosenda.orbito"
        return (own ? folder : folder.appendingPathComponent(bundleID!, isDirectory: true)).appendingPathComponent("Presets.json")
    }

    static func load() -> PresetLibrary {
        guard let data = try? Data(contentsOf: url) else { return PresetLibrary() }
        do {
            return try JSONDecoder().decode(PresetLibrary.self, from: data)
        } catch {
            // Keep the unreadable file rather than overwrite it on the next save.
            let backup = url.deletingPathExtension().appendingPathExtension("unreadable.json")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.copyItem(at: url, to: backup)
            NSLog("[presets] couldn't read \(url.path): \(error); kept a copy at \(backup.path)")
            return PresetLibrary()
        }
    }

    func save() {
        do {
            try FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(self).write(to: Self.url, options: .atomic)
        } catch {
            NSLog("[presets] couldn't save: \(error)")
        }
    }
}

extension AppModel {
    // MARK: Saving

    /// Saves the project's look under a name you type. Returns false if cancelled.
    @discardableResult
    func saveCurrentLook(named given: String? = nil) -> Bool {
        guard let name = given ?? askName(title: "Save Look", message: "Name this look to use it in any project.",
                                          suggestion: "My Look \(presets.looks.count + 1)") else { return false }
        presets.looks.append(SavedLook(name: name, style: style, background: backgroundMode,
                                       color1: rgbColor(color1), color2: rgbColor(color2), backgroundImage: backgroundImage))
        presets.save()
        refreshLookImages()
        return true
    }

    /// Saves the project's motion (and, if you choose, its camera and device moves).
    @discardableResult
    func saveCurrentMotion(named given: String? = nil, includeMoves: Bool? = nil) -> Bool {
        var withMoves = includeMoves ?? false
        let name: String
        if let given {
            name = given
        } else {
            let check = shots.isEmpty ? nil : "Include the \(shots.count) camera and device move\(shots.count == 1 ? "" : "s")"
            guard let answer = askName(title: "Save Motion", message: "Name this motion to use it in any project.",
                                       suggestion: "My Motion \(presets.motions.count + 1)", checkbox: check) else { return false }
            name = answer
            withMoves = lastNameCheckbox
        }
        presets.motions.append(SavedMotion(name: name, motion: motion, speed: style.motionSpeed, bounce: style.motionBounce,
                                           blur: style.motionBlur, autoZoom: style.autoZoom, zoomHold: style.zoomHold,
                                           shots: withMoves && !shots.isEmpty ? shots : nil))
        presets.save()
        return true
    }

    // MARK: Applying

    func apply(_ saved: SavedMotion) {
        checkpoint()
        hoverResume = nil
        livePreviewName = nil
        motion = saved.motion
        style.motionSpeed = saved.speed
        style.motionBounce = saved.bounce
        style.motionBlur = saved.blur
        style.autoZoom = saved.autoZoom
        style.zoomHold = saved.zoomHold
        if let moves = saved.shots, !moves.isEmpty {
            // Fresh ids, so the same motion applied twice doesn't share moves.
            shots = moves.map { var s = $0; s.id = UUID(); return s }
            selectedShot = nil
        }
    }

    func isCurrent(_ saved: SavedMotion) -> Bool {
        motion == saved.motion && style.motionSpeed == saved.speed && style.motionBounce == saved.bounce
            && style.motionBlur == saved.blur
    }

    // MARK: Sharing

    /// Writes looks, motions and templates to a JSON file you can send to someone (or keep).
    func exportPresets(looks: [SavedLook], motions: [SavedMotion], templates: [SavedTemplate] = [], name: String) {
        guard !looks.isEmpty || !motions.isEmpty || !templates.isEmpty else { NSSound.beep(); return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = name + ".json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            var file = PresetLibrary(looks: looks, motions: motions)
            if !templates.isEmpty { file.templates = templates.map(PackedTemplate.init) }
            try enc.encode(file).write(to: url, options: .atomic)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// Adds the looks, motions and templates from preset files. Each gets a new identity, so importing the
    /// same file twice gives two copies rather than mixing them up.
    func importPresets() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var looks = 0, motions = 0, templates = 0, failed: [String] = []
        for url in panel.urls {
            guard let data = try? Data(contentsOf: url), let lib = try? JSONDecoder().decode(PresetLibrary.self, from: data) else {
                failed.append(url.lastPathComponent)
                continue
            }
            for var l in lib.looks { l.id = UUID(); presets.looks.append(l); looks += 1 }
            for var m in lib.motions { m.id = UUID(); presets.motions.append(m); motions += 1 }
            for packed in lib.templates ?? [] {
                do { savedTemplates.append(try packed.unpack()); templates += 1 } catch {
                    NSLog("[templates] couldn't add \(packed.template.name): \(error)")
                    failed.append(packed.template.name)
                }
            }
            for var t in lib.texts ?? [] { t.id = "mine-" + UUID().uuidString.lowercased(); presets.texts = (presets.texts ?? []) + [t] }
            for var c in lib.captionLooks ?? [] {
                c.id = "mine-" + UUID().uuidString.lowercased()
                presets.captionLooks = (presets.captionLooks ?? []) + [c]
            }
        }
        presets.save()
        refreshLookImages()
        let alert = NSAlert()
        let counts = [(looks, "look"), (motions, "motion"), (templates, "template")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        alert.messageText = counts.isEmpty ? "Nothing was imported" : "Imported " + counts.formatted(.list(type: .and))
        if !failed.isEmpty { alert.informativeText = "Couldn't read: " + failed.joined(separator: ", ") }
        alert.runModal()
    }

    // MARK: Text presets

    /// Bezelcut's text presets, then yours.
    var allTextPresets: [TextPreset] { TextPreset.builtIn + (presets.texts ?? []) }

    /// Saves `title`'s look as a text preset under a name you type (or `given`). Returns it,
    /// nil if cancelled.
    @discardableResult
    func saveTextPreset(from title: Title, named given: String? = nil) -> TextPreset? {
        let mine = presets.texts ?? []
        guard let name = given ?? askName(title: "Save Text Preset", message: "Name this title style to use it in any project.",
                                          suggestion: "My Style \(mine.count + 1)") else { return nil }
        let preset = TextPreset(id: "mine-" + UUID().uuidString.lowercased(), name: name, group: .yours,
                                summary: "Your style", style: TitleStyle(title))
        presets.texts = mine + [preset]
        presets.save()
        return preset
    }

    func rename(textPreset id: String) {
        guard var mine = presets.texts, let i = mine.firstIndex(where: { $0.id == id }),
              let name = askName(title: "Rename Text Preset", message: "", suggestion: mine[i].name) else { return }
        mine[i].name = name
        presets.texts = mine
        presets.save()
    }

    // MARK: Caption looks

    /// Gives every caption a look (a built-in preset, or one you saved), keeping where they sit.
    func applyCaptionLook(preset: CaptionPreset? = nil, saved: SavedCaptionLook? = nil) {
        endCaptionPreview()
        checkpoint()
        var s = captions.style
        if let preset { preset.apply(to: &s) } else if let saved { s.takeLook(saved.style) }
        captions.style = s
    }

    /// Shows captions in a look on the canvas without changing them (hovering a preset); nil puts
    /// them back.
    func previewCaptionLook(preset: CaptionPreset? = nil, saved: SavedCaptionLook? = nil) {
        var track = captions
        if let preset { preset.apply(to: &track.style) } else if let saved { track.style.takeLook(saved.style) } else {
            endCaptionPreview()
            return
        }
        preview.setCaptions(track)
    }

    func endCaptionPreview() { preview.setCaptions(captions) }

    @discardableResult
    func saveCaptionLook(named given: String? = nil) -> SavedCaptionLook? {
        let mine = presets.captionLooks ?? []
        guard let name = given ?? askName(title: "Save Caption Style", message: "Name this caption style to use it in any project.",
                                          suggestion: "My Captions \(mine.count + 1)") else { return nil }
        let look = SavedCaptionLook(id: "mine-" + UUID().uuidString.lowercased(), name: name, style: captions.style)
        presets.captionLooks = mine + [look]
        presets.save()
        return look
    }

    func rename(captionLook id: String) {
        guard var mine = presets.captionLooks, let i = mine.firstIndex(where: { $0.id == id }),
              let name = askName(title: "Rename Caption Style", message: "", suggestion: mine[i].name) else { return }
        mine[i].name = name
        presets.captionLooks = mine
        presets.save()
    }

    func delete(captionLook id: String) {
        guard let saved = presets.captionLooks?.first(where: { $0.id == id }),
              confirmDeleting("caption style", named: saved.name) else { return }
        presets.captionLooks?.removeAll { $0.id == id }
        presets.save()
    }

    func delete(textPreset id: String) {
        guard let saved = presets.texts?.first(where: { $0.id == id }), confirmDeleting("text preset", named: saved.name) else { return }
        presets.texts?.removeAll { $0.id == id }
        presets.save()
    }

    /// Gives the titles `ids` (words only, not pictures) a preset's look, as one undo step. Each
    /// keeps its words, place, timing and layer.
    func applyTextPreset(_ preset: TextPreset, to ids: Set<UUID>) {
        let targets = titles.indices.filter { ids.contains(titles[$0].id) && !titles[$0].isPicture }
        guard !targets.isEmpty else { return }
        checkpoint()
        for i in targets { preset.style.apply(to: &titles[i], keepLayer: true) }
    }

    // MARK: Library

    func rename(look id: UUID) {
        guard let i = presets.looks.firstIndex(where: { $0.id == id }),
              let name = askName(title: "Rename Look", message: "", suggestion: presets.looks[i].name) else { return }
        presets.looks[i].name = name
        presets.save()
    }

    func rename(motion id: UUID) {
        guard let i = presets.motions.firstIndex(where: { $0.id == id }),
              let name = askName(title: "Rename Motion", message: "", suggestion: presets.motions[i].name) else { return }
        presets.motions[i].name = name
        presets.save()
    }

    func delete(look id: UUID) {
        guard let saved = presets.looks.first(where: { $0.id == id }), confirmDeleting("look", named: saved.name) else { return }
        presets.looks.removeAll { $0.id == id }
        presets.save()
    }

    func delete(motion id: UUID) {
        guard let saved = presets.motions.first(where: { $0.id == id }), confirmDeleting("motion", named: saved.name) else { return }
        presets.motions.removeAll { $0.id == id }
        presets.save()
    }

    /// Saved looks and motions belong to every project, so deleting one is outside any
    /// project's Undo: it asks first.
    func confirmDeleting(_ kind: String, named name: String) -> Bool {
        guard ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SHOTS"] == nil else { return true }
        let alert = NSAlert()
        alert.messageText = "Delete the \(kind) “\(name)”?"
        alert.informativeText = "It goes from every project's tray, and can't be brought back with Undo. Projects already using it stay as they are."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[0].hasDestructiveAction = true
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// A small name prompt. Nil when cancelled or left empty. `checkbox` adds an option whose
    /// answer is left in `lastNameCheckbox`.
    func askName(title: String, message: String, suggestion: String, checkbox: String? = nil) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = suggestion
        alert.accessoryView = field
        if let checkbox {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = checkbox
            alert.suppressionButton?.state = .on
        }
        alert.window.initialFirstResponder = field
        let ok = alert.runModal() == .alertFirstButtonReturn
        lastNameCheckbox = alert.suppressionButton?.state == .on && checkbox != nil
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return ok && !name.isEmpty ? name : nil
    }
}
