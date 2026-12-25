import AnimatorKit
import AppKit
import SwiftUI

/// A whole scene you saved, to use on any recording: the device and its light, the background, the
/// motion, the camera's and the device's moves, the titles, the cards, the captions' style, how
/// the video opens and ends, its shape, and where the other devices stand. Not what belongs to
/// one recording: its cuts, taps, captions, blurs, callouts and sound.
///
/// Kept in a folder of its own beside the saved looks, with copies of the pictures and videos it
/// uses, so it still works once the originals have moved.
struct SavedTemplate: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    /// How long the video was, which its times are fitted from (see `fit`).
    var length: Double
    var motion: MotionPreset
    var aspect: OutputAspect
    var customSize: CustomExportSize?
    var background: BackgroundMode
    var color1: Rgb
    var color2: Rgb
    var backgroundImage: URL?
    var backgroundVideo: URL?
    var environmentImage: URL?
    var style: Style
    var scene: SceneChoice?
    var screenChrome: ScreenChrome?
    var enter: TransitionKind?
    var exit: TransitionKind?
    /// Times from the start of the video, like the moves'.
    var titles: [Title]
    var cards: CardSettings
    var shots: [CameraShot]
    /// The camera was the director's: it is directed again, to the new recording's own taps.
    var directed: Bool
    /// A foldable's and a laptop lid's moves.
    var folds: [DeviceFold]
    var captions: CaptionStyle
    var primaryPlacement: PrimaryPlacement
    /// The other devices, in order. Whose recordings they showed isn't kept.
    var devices: [DeviceTrack]
    /// Its music (none in templates saved before it was kept).
    var music: [AudioClip]? = nil
    /// The devices played one after another (Sequence) rather than together.
    var inSequence: Bool? = nil

    /// Its times brought within a day: ones from a file someone sent can be anything.
    mutating func boundTimes() {
        func time(_ t: Double) -> Double { t.isFinite ? min(max(t, -86_400), 86_400) : 0 }
        length = max(0.1, time(length))
        for i in titles.indices { (titles[i].start, titles[i].duration) = (time(titles[i].start), max(0, time(titles[i].duration))) }
        for i in folds.indices { folds[i].at = time(folds[i].at) }
        for i in devices.indices { (devices[i].start, devices[i].duration) = (time(devices[i].start), max(0, time(devices[i].duration))) }
        for i in (music ?? []).indices {
            music![i].start = time(music![i].start)
            music![i].duration = music![i].duration.map { max(0, time($0)) }
        }
    }

    /// The music in a video of `new` seconds.
    func music(length new: Double) -> [AudioClip] {
        (music ?? []).map { clip in
            var c = clip
            c.id = UUID()
            if let d = clip.duration { (c.start, c.duration) = fitted(clip.start, d, to: new) } else { c.start = Self.fit(clip.start, from: length, to: new) }
            return c
        }
    }

    // MARK: Fitting it to another recording

    /// Where a time in a video of `old` seconds goes in one of `new`: as far from the start, or
    /// from the end, as it was; what is between is stretched.
    static func fit(_ t: Double, from old: Double, to new: Double) -> Double {
        guard old > 0, new > 0, abs(old - new) > 1e-6 else { return t }
        let edge = min(2.5, 0.35 * min(old, new))
        if t <= edge { return t }
        if t >= old - edge { return new - (old - t) }
        return edge + (t - edge) * (new - 2 * edge) / (old - 2 * edge)
    }

    private func fitted(_ start: Double, _ duration: Double, to new: Double) -> (Double, Double) {
        let a = Self.fit(start, from: length, to: new), b = Self.fit(start + duration, from: length, to: new)
        return (a, max(0.1, b - a))
    }

    /// The moves in a video of `new` seconds; one for another device goes to `track(id)`, and
    /// without one it goes.
    func shots(length new: Double, track: (UUID) -> UUID?) -> [CameraShot] {
        shots.compactMap { shot in
            var s = shot
            s.id = UUID()
            if let old = shot.deviceTrack {
                guard let now = track(old) else { return nil }
                s.deviceTrack = now
            }
            (s.start, s.duration) = fitted(shot.start, shot.duration, to: new)
            return s
        }
    }

    /// The titles in a video of `new` seconds, with the words of the project's own where it has
    /// some: its first for the first, and so on. One that says the same as another still does.
    /// What the project has beyond the template's stays as it is.
    func titles(from existing: [Title], length new: Double) -> [Title] {
        func words(_ list: [Title]) -> [String] {
            list.filter { !$0.isPicture }.reduce(into: []) { if !$0.contains($1.text) { $0.append($1.text) } }
        }
        let ours = words(titles), theirs = words(existing)
        let placed = titles.map { title in
            var t = title
            t.id = UUID()
            if !t.isPicture, let i = ours.firstIndex(of: t.text), i < theirs.count { t.text = theirs[i] }
            (t.start, t.duration) = fitted(title.start, title.duration, to: new)
            return t
        }
        let used = Set(theirs.prefix(ours.count)), pictures = Set(titles.compactMap(\.image))
        return existing.filter { t in t.image.map { !pictures.contains($0) } ?? !used.contains(t.text) } + placed
    }

    /// The cards, saying what the project's say where they say something.
    func cards(from existing: CardSettings) -> CardSettings {
        var c = cards
        for words in [\CardSettings.name, \.tagline, \.outroName, \.outroTagline, \.outroLine, \.statValue, \.statLabel, \.url]
        where !existing[keyPath: words].isEmpty { c[keyPath: words] = existing[keyPath: words] }
        if !existing.features.isEmpty { c.features = existing.features }
        if let logo = existing.logo { c.logo = logo }
        return c
    }

    /// The style on `current`'s device where the template's is of another kind: a phone's
    /// recording doesn't go on a laptop, nor a window's, which is shown on its own.
    func style(on current: Style) -> Style {
        func kind(_ s: Style) -> Int {
            let d = s.deviceSize
            return d.isLaptop || d.isMonitor ? (s.screenOnly ? 3 : 0) : d.isWatch ? 1 : 2
        }
        var s = style
        guard kind(s) != kind(current) else { return s }
        (s.deviceSize, s.deviceModel, s.deviceColor, s.watchBand) = (current.deviceSize, current.deviceModel, current.deviceColor, current.watchBand)
        (s.customFinish, s.customFinishColor, s.hideNotch) = (current.customFinish, current.customFinishColor, current.hideNotch)
        (s.screenOnly, s.flat) = (current.screenOnly, current.flat)
        return s
    }

    var backgroundChoice: BackgroundChoice {
        switch background {
        case .auto: .auto
        case .gradient: .gradient(top: color1, bottom: color2)
        case .solid: .solid(color1)
        case .image: backgroundImage.map { .image($0) } ?? .auto
        case .video: backgroundVideo.map { .video($0) } ?? .auto
        case .blur: .blurredVideo
        case .transparent: .transparent
        }
    }

    // MARK: Its files

    /// Passes each file it uses through `change`; nil leaves the file out.
    mutating func changeFiles(_ change: (URL) -> URL?) {
        backgroundImage = backgroundImage.flatMap(change)
        backgroundVideo = backgroundVideo.flatMap(change)
        environmentImage = environmentImage.flatMap(change)
        cards.logo = cards.logo.flatMap(change)
        titles = titles.compactMap { title in
            guard let image = title.image else { return title }
            var t = title
            t.image = change(image)
            return t.image == nil ? nil : t
        }
        music = music?.compactMap { clip in
            guard let url = change(clip.url) else { return nil }
            var c = clip
            c.url = url
            return c
        }
        if let path = screenChrome?.screenBackdropImage { screenChrome?.screenBackdropImage = change(URL(fileURLWithPath: path))?.path }
        // Device models and scenes are named, never paths: a name that leads elsewhere isn't one.
        func model(_ id: String) -> String { id.contains("/") || id.contains("..") ? "" : id }
        style.deviceModel = model(style.deviceModel)
        for i in devices.indices { devices[i].deviceModel = model(devices[i].deviceModel) }
        if scene?.id.contains("..") == true { scene = nil }
    }
}

/// The saved templates' folders: `Templates/<id>/template.json`, its picture and its files.
enum TemplateStore {
    static var folder: URL { PresetLibrary.url.deletingLastPathComponent().appendingPathComponent("Templates", isDirectory: true) }
    static func folder(of id: UUID) -> URL { folder.appendingPathComponent(id.uuidString, isDirectory: true) }
    static func picture(of id: UUID) -> URL { folder(of: id).appendingPathComponent("picture.jpg") }

    /// All of them, in the order they were saved. One that can't be read is left where it is.
    static func load() -> [SavedTemplate] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return dirs.filter { UUID(uuidString: $0.lastPathComponent) != nil }.compactMap { dir -> (SavedTemplate, Date)? in
            let file = dir.appendingPathComponent("template.json")
            guard let data = try? Data(contentsOf: file) else { return nil }
            do {
                var template = try JSONDecoder().decode(SavedTemplate.self, from: data)
                // Its own files, wherever the folder is now.
                template.changeFiles { url in
                    let here = dir.appendingPathComponent(url.lastPathComponent)
                    return FileManager.default.fileExists(atPath: here.path) ? here : nil
                }
                let made = try? FileManager.default.attributesOfItem(atPath: dir.path)[.creationDate] as? Date
                return (template, made ?? .distantPast)
            } catch {
                NSLog("[templates] couldn't read \(file.path): \(error)")
                return nil
            }
        }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// Writes it with copies of its files, and returns it using those.
    static func save(_ template: SavedTemplate, picture: CGImage?) throws -> SavedTemplate {
        let dir = folder(of: template.id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            var kept: [URL: URL] = [:]
            var failure: Error?
            var out = template
            out.changeFiles { url in
                if let have = kept[url] { return have }
                let copy = dir.appendingPathComponent("file-\(kept.count + 1)" + (url.pathExtension.isEmpty ? "" : ".\(url.pathExtension)"))
                do { try FileManager.default.copyItem(at: url, to: copy) } catch { failure = failure ?? error }
                kept[url] = copy
                return copy
            }
            if let failure { throw failure }
            try write(out)
            if let picture, let jpg = NSBitmapImageRep(cgImage: picture).representation(using: .jpeg, properties: [.compressionFactor: 0.85]) {
                try jpg.write(to: self.picture(of: template.id))
            }
            return out
        } catch {
            // (its folder is new: nothing else is in it)
            try? FileManager.default.removeItem(at: dir)
            throw error
        }
    }

    /// Writes it over the one with its id (a new name).
    static func write(_ template: SavedTemplate) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(template).write(to: folder(of: template.id).appendingPathComponent("template.json"), options: .atomic)
    }

    /// Takes it off the list. Its pictures, video and music stay: a project it was used on plays
    /// them from here until it is saved with copies of its own.
    static func delete(_ id: UUID) throws {
        let dir = folder(of: id), files = FileManager.default
        try files.removeItem(at: dir.appendingPathComponent("template.json"))
        try? files.removeItem(at: picture(of: id))
        if try files.contentsOfDirectory(atPath: dir.path).allSatisfy({ $0 == ".DS_Store" }) { try files.removeItem(at: dir) }
    }
}

/// A template with its files in it, to send to someone.
struct PackedTemplate: Codable {
    var template: SavedTemplate
    var picture: Data?
    /// By their names in the template's folder.
    var files: [String: Data]

    /// Larger files are left out (a long background video): the template does without.
    static let largest = 60_000_000

    init(_ saved: SavedTemplate) {
        var template = saved, files: [String: Data] = [:]
        template.changeFiles { url in
            guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= Self.largest,
                  let data = try? Data(contentsOf: url) else { return nil }
            files[url.lastPathComponent] = data
            return URL(fileURLWithPath: "/" + url.lastPathComponent)
        }
        (self.template, self.files) = (template, files)
        picture = try? Data(contentsOf: TemplateStore.picture(of: saved.id))
    }

    /// What a file that came as `name` is called here. Only its extension is the sender's, and
    /// that only if it's plain: a name can hold a "/" where macOS decodes one ("..%2F..%2Fx").
    static func nameHere(_ name: String, number: Int) -> String {
        let ext = name.split(separator: ".", omittingEmptySubsequences: false).dropFirst().last ?? ""
        let plain = (1...8).contains(ext.count) && ext.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return "file-\(number)" + (plain ? ".\(ext)" : "")
    }

    /// Adds it to this Mac's, as a new one.
    func unpack() throws -> SavedTemplate {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("template-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        var out = template
        out.id = UUID()
        out.boundTimes()
        // Only what came in the file: a path in it is someone else's Mac's, never read here.
        var written: [String: URL] = [:]
        out.changeFiles { url in
            let name = url.lastPathComponent
            if let have = written[name] { return have }
            guard let data = files[name] else { return nil }
            let here = scratch.appendingPathComponent(Self.nameHere(name, number: written.count + 1))
            guard (try? data.write(to: here)) != nil else { return nil }
            written[name] = here
            return here
        }
        return try TemplateStore.save(out, picture: picture.flatMap { NSBitmapImageRep(data: $0)?.cgImage })
    }
}

extension AppModel {
    /// Templates you saved, for every project (shared by every window).
    var savedTemplates: [SavedTemplate] {
        get { AppWide.shared.templates }
        set { AppWide.shared.templates = newValue }
    }

    /// The project's scene as a template.
    func template(named name: String) -> SavedTemplate {
        let t0 = preview.trimStart, length = max(0.1, preview.trimEnd - t0)
        let directed = hasDirectorMove
        return SavedTemplate(
            name: name, length: length, motion: motion, aspect: aspect, customSize: aspect == .custom ? customSize : nil,
            background: backgroundMode, color1: rgbColor(color1), color2: rgbColor(color2),
            backgroundImage: backgroundMode == .image ? backgroundImage : nil, backgroundVideo: backgroundMode == .video ? backgroundVideo : nil,
            environmentImage: environmentImage, style: style, scene: scene, screenChrome: screenChrome.isActive ? screenChrome : nil,
            enter: entrance, exit: exitMove, titles: titles, cards: cards,
            shots: directed ? shots.filter(\.isDevice) : shots, directed: directed,
            folds: foldMarkers.map { var f = $0; f.at -= t0; return f }, captions: captions.style, primaryPlacement: primaryPlacement,
            devices: deviceTracks.filter { $0.lane == nil }.map { track in
                var t = track
                (t.url, t.name) = (URL(fileURLWithPath: "/"), "")
                return t
            },
            music: audio.clips.filter { $0.lane == .music }, inSequence: playsInSequence ? true : nil)
    }

    /// Saves the project's whole scene under a name you type (or `given`), with a picture of the
    /// frame that's showing. Nil if cancelled.
    @discardableResult
    func saveTemplate(named given: String? = nil) async throws -> SavedTemplate? {
        guard let footage, let name = given ?? askName(title: "Save Template",
            message: "Name this scene to use it on any recording: its device, light, background, camera, titles, cards, music and ending.",
            suggestion: "My Template \(savedTemplates.count + 1)") else { return nil }
        let made = template(named: name)
        let wide = aspect.isWide(custom: customSize), at = preview.time - preview.trimStart
        var picture: CGImage?
        var options = stillOptions()
        options.watermark = false
        if let stills = try? await FrameStills(footage: footage, options: options) {
            // At the video's start a device may still be arriving.
            let t = stills.timing.intro + min(max(at, min(1.5, made.length / 2)), made.length)
            picture = try? stills.images(at: [t], width: wide ? 352 : 112, height: 198).first
        }
        let saved = try TemplateStore.save(made, picture: picture)
        savedTemplates.append(saved)
        return saved
    }

    /// The same from a button: says so if it couldn't be saved.
    func askToSaveTemplate() {
        Task {
            do { try await saveTemplate() } catch { NSAlert(error: error).runModal() }
        }
    }

    /// Puts a saved scene on this recording, in one undo step. The recording, its cuts, taps,
    /// captions' words and sound stay, and the words already in titles and on cards. Its music
    /// comes too, unless the project has some.
    func apply(_ saved: SavedTemplate) {
        checkpoint()
        endTemplatePreview()
        let before = styleBeforeTemplate
        defer { lastTemplate = (before, style) }
        (aspect, customSize) = (saved.aspect, saved.customSize ?? customSize)
        style = saved.style(on: style)
        motion = saved.motion
        (color1, color2) = (color(saved.color1), color(saved.color2))
        if let image = saved.backgroundImage { backgroundImage = image }
        if let video = saved.backgroundVideo { backgroundVideo = video }
        backgroundMode = saved.background
        environmentImage = saved.environmentImage
        // Before there's a recording, only what carries over to it.
        guard input != nil else { return }
        scene = saved.scene
        screenChrome = saved.screenChrome ?? ScreenChrome()
        // The devices go where the template's stood, as far as there are recordings for them.
        let rows = deviceTracks.filter { $0.lane == nil }
        var tracks: [UUID: UUID] = [:]
        if !saved.devices.isEmpty, rows.count >= saved.devices.count {
            if playsInSequence, saved.inSequence != true { leaveSequence() }
            for (from, to) in zip(saved.devices, rows) {
                tracks[from.id] = to.id
                extraTracks = extraTracks.map { t in
                    guard t.row == to.row, !t.isFaceCam else { return t }
                    var t = t
                    t.takeDevice(of: from)
                    return t
                }
            }
            (primaryPlacement, activeLayout) = (saved.primaryPlacement, nil)
            if saved.inSequence == true { applyLayoutWithoutCheckpoint(.sequence) }
        }
        // (Once they're in place: one after another they make a longer video than together.)
        let t0 = preview.trimStart, length = max(0.1, preview.trimEnd - t0)
        shots = saved.shots(length: length) { tracks[$0] }
        selectedShot = nil
        foldMarkers = saved.folds.map { fold in
            var f = fold
            f.id = UUID()
            f.at = t0 + SavedTemplate.fit(fold.at, from: saved.length, to: length)
            return f
        }
        titles = saved.titles(from: titles, length: length)
        cards = saved.cards(from: cards)
        var look = captions.style
        look.takeLook(saved.captions)
        captions.style = look
        var e = workingEdits
        if !e.segments.isEmpty {
            e.segments[0].transition = saved.enter
            e.exit = saved.exit
            edits = e.isIdentity(sourceDuration: sourceDuration) ? nil : e
            preview.setEdits(edits)
        }
        if !audio.clips.contains(where: { $0.lane == .music }), !isLocked(.music) { audio.clips += saved.music(length: length) }
        if saved.directed, applyDirector() { selectedShot = nil }
    }

    /// Shows it on the canvas without changing the project (`previewTemplate(nil)` puts it back).
    /// The shape, the cards and the other devices aren't shown.
    func previewTemplate(_ saved: SavedTemplate) {
        guard input != nil else { return }
        previewTemplate(nil)
        hoverResume = (preview.time, preview.isPlaying)
        livePreviewName = saved.name
        let length = max(0.1, preview.trimEnd - preview.trimStart)
        preview.setStyle(saved.style(on: style))
        Task { await preview.setBackground(saved.backgroundChoice) }
        preview.setMotion(saved.motion)
        preview.setTitles(saved.titles(from: liveTitles, length: length), cards: cards)
        preview.setCameraShots(saved.shots(length: length) { _ in nil })
        if preview.reduceMotion { preview.showSettled() } else { preview.seek(to: preview.trimStart); preview.play() }
    }

    func rename(template id: UUID) {
        guard let i = savedTemplates.firstIndex(where: { $0.id == id }),
              let name = askName(title: "Rename Template", message: "", suggestion: savedTemplates[i].name) else { return }
        var renamed = savedTemplates[i]
        renamed.name = name
        do {
            try TemplateStore.write(renamed)
            savedTemplates[i] = renamed
        } catch { NSAlert(error: error).runModal() }
    }

    func delete(template id: UUID) {
        guard let saved = savedTemplates.first(where: { $0.id == id }), confirmDeleting("template", named: saved.name) else { return }
        do {
            try TemplateStore.delete(id)
            savedTemplates.removeAll { $0.id == id }
        } catch { NSAlert(error: error).runModal() }
    }
}

/// A saved template in the tray.
struct SavedTemplateCard: View {
    @Environment(AppModel.self) private var model
    let saved: SavedTemplate

    var body: some View {
        Button { model.apply(saved) } label: {
            PresetCard(title: saved.name, selected: false, image: ZStack {
                Rectangle().fill(.black.opacity(0.85))
                if let picture = NSImage(contentsOf: TemplateStore.picture(of: saved.id)) {
                    SwiftUI.Image(nsImage: picture).resizable().aspectRatio(contentMode: .fit)
                } else {
                    SwiftUI.Image(systemName: "film.stack").font(.system(size: 22)).foregroundStyle(.white.opacity(0.6))
                }
            }.frame(width: 176, height: 99))
        }
        .buttonStyle(.plain)
        .modifier(HoverPreview(start: { model.previewTemplate(saved) }, stop: { model.previewTemplate(nil) }))
        .help("Your template: the whole scene, on this recording")
        .accessibilityLabel("\(saved.name), your template")
        .contextMenu {
            Button("Rename…") { model.rename(template: saved.id) }
            Button("Export…") { model.exportPresets(looks: [], motions: [], templates: [saved], name: saved.name) }
            Button("Delete", role: .destructive) { model.delete(template: saved.id) }
        }
    }
}
