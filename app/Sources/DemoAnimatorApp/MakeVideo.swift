import AnimatorKit
import SwiftUI

/// Where a video is going, and what that asks of it: the shapes to export, how long it should
/// be, and the template that suits it.
enum Destination: String, CaseIterable, Identifiable {
    case reels, appStore, website, launch, walkthrough
    var id: String { rawValue }

    var title: String {
        switch self {
        case .reels: return "Reels, TikTok and Shorts"
        case .appStore: return "App Store preview"
        case .website: return "A website's hero"
        case .launch: return "A launch post"
        case .walkthrough: return "A walkthrough"
        }
    }

    var detail: String {
        switch self {
        case .reels: return "9:16, about 15 s, the point in the first second"
        case .appStore: return "Both App Store sizes, 15–30 s"
        case .website: return "16:9, about 12 s, made to loop"
        case .launch: return "16:9 and 1:1, about 20 s, opening and closing on your app's name"
        case .walkthrough: return "16:9, the whole recording, every step shown"
        }
    }

    var shapes: [OutputAspect] {
        switch self {
        case .reels: return [.portrait]
        case .appStore: return [.appStore886, .appStore1080]
        case .website, .walkthrough: return [.landscape]
        case .launch: return [.landscape, .square]
        }
    }

    /// How long the video may be, and the length aimed at when the recording is longer.
    var length: (range: ClosedRange<Double>, aim: Double)? {
        switch self {
        case .reels: return (10...20, 15)
        case .appStore: return (15...30, 24)
        case .website: return (8...15, 12)
        case .launch: return (15...30, 20)
        case .walkthrough: return nil
        }
    }

    /// How many tapped controls it points out with a callout: every step of a walkthrough; the
    /// moments that matter in the shorter videos (more would crowd them).
    var callouts: Int {
        switch self {
        case .walkthrough: return .max
        case .appStore, .launch: return 3
        case .reels, .website: return 2
        }
    }

    /// The template that suits it, with a headline or without (a template made for a headline
    /// would leave its space empty).
    func template(headline: Bool) -> String {
        switch self {
        case .reels, .appStore: return headline ? "Vertical" : "Showcase"
        case .website, .walkthrough: return headline ? "Headline" : "Showcase"
        case .launch: return headline ? "Headline" : "Launch"
        }
    }
}

/// What Make It for Me did, and what's still worth a look.
@MainActor struct MadeVideo {
    var did: [String] = []
    /// What Polish did, in its own words (a sentence of its own).
    var polished: String?
    /// All of it, in sentences.
    var summary: String {
        [did.isEmpty ? nil : AppModel.sentence(did) + ".", polished.map { "Then refined: " + $0.prefix(1).lowercased() + $0.dropFirst() + "." }]
            .compactMap { $0 }.joined(separator: " ")
    }
    var files: [URL] = []
    var left: [ReviewIssue] = []
    var notes: [String] = []
}

extension AppModel {
    /// The recording is wider than tall (a Mac window, a website): beside it in a wide frame
    /// there's no room for words.
    var recordingIsWide: Bool { preview.videoSize.width > preview.videoSize.height * 1.1 }

    /// The stretch of the video, `length` long, where the most happens (taps, screens changing),
    /// starting a moment before the first of them and leaving room for the ending; in seconds of
    /// the video. nil when the video isn't longer than that.
    func bestStretch(length: Double) -> (from: Double, to: Double)? {
        let t0 = preview.trimStart, content = outputLength
        guard content > length + 0.5 else { return nil }
        var events = editedTouches.tracks.map { $0.begin - t0 }
        events += activities.compactMap { editedTime(ofSource: $0.start).map { $0 - t0 } }
        var best = (from: 0.0, score: -1)
        for k in 0...Int(((content - length) / 0.25).rounded(.down)) {
            let from = Double(k) * 0.25
            // What happens with room for the hook before it and the ending after it.
            let score = events.filter { $0 >= from + 0.4 && $0 <= from + length - 2.0 }.count
            if score > best.score { best = (from, score) }
        }
        return (best.from, best.from + length)
    }

    /// How long a reel's opening headline is up (seconds).
    static let reelHook = 2.6

    /// How long an end card is up.
    static let endCardLength = 2.5

    /// The video ends on the app: an end card over its last screen with its name (and your
    /// brand's logo), a line under it and where to get it.
    /// `button`: its words (nil: the App Store's).
    func endOnCard(name: String, line: String, button: String? = nil) {
        cards.outro = true
        cards.outroStyle = .endCard
        cards.background = .product
        cards.outroName = name
        cards.outroLine = line.split(whereSeparator: \.isNewline).joined(separator: " ")
        cards.outroDuration = Self.endCardLength
        if let button { cards.outroTagline = button }
        if cards.logo == nil { cards.logo = brandKit.logo }
    }

    /// An end card's button for a computer's screen, which the App Store's wouldn't suit: a Mac
    /// app's window is downloaded; anything else (a website) is started.
    var computerButton: String { style.screenOnly ? "Download for Mac" : "Get started" }

    /// Make It for Me: a finished video for `destination`, exported in each shape it needs (the
    /// caller makes it one undo step). `headline`: the words, nil or empty for none. `appName`
    /// names the cards of a launch.
    /// `button`: the end card's button words (nil: what suits the recording).
    func makeVideo(for destination: Destination, headline: String?, appName: String?, music: URL?, folder: URL?,
                   button: String? = nil, logo: URL? = nil, progress: @escaping (String) -> Void = { _ in }) async throws -> MadeVideo {
        guard input != nil else { throw AgentBridge.Refusal("NO_VIDEO", "Open a recording first.") }
        var made = MadeVideo()

        // The name typed, or else your brand kit's.
        let typed = appName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = typed.isEmpty ? brandKit.name.trimmingCharacters(in: .whitespacesAndNewlines) : typed
        // A reel's end card (see below) plays on after the video: the length aimed at is the
        // whole of it, card included, so the video itself is fitted to what's left.
        // A website's hero ends on one too: what it is, the headline and the way in, rather than
        // on whatever the page last showed.
        let endsOnCard = !name.isEmpty && (destination == .reels && !recordingIsWide || destination == .website)
        let typedButton = button?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cardButton: String? = !typedButton.isEmpty ? typedButton : recordingIsWide || destination == .website ? computerButton : nil
        let cardTail = endsOnCard ? Self.endCardLength - CardTiming.outroOverlap : 0

        // The length: the stretch where the most happens, as an edit (so the ending can hold).
        // The camera as the director left it (nobody's changed it since) is made again for the
        // video once it's cut to length: carried through the cuts instead, its shots no longer
        // land when the taps and the page's sections do.
        let directed = hasUntouchedDirectorMove && !isLocked(.camera)
        if let length = destination.length, canEdit, !isLocked(.video) {
            let fit = length.aim - cardTail
            // First the waits between the taps, shortened: every tap stays in the video.
            let t0 = preview.trimStart
            let waits = Tighten.cuts(events: editedTouches.tracks.map { $0.begin - t0 }, length: outputLength, aim: fit)
            if !waits.isEmpty {
                progress("Shortening the waits")
                var e = workingEdits
                for cut in waits.reversed() { e.cut(from: t0 + cut.from, to: t0 + cut.to) }
                await applyEdits(e)
                preview.setTrim(start: preview.trimStart, end: preview.duration)
                made.did.append("shortened \(Self.count(waits.count, "wait")) between taps to fit \(Int(length.aim)) s")
            }
            if let stretch = bestStretch(length: fit) {
                progress("Choosing the best \(Int(length.aim)) s")
                let t0 = preview.trimStart
                var e = workingEdits
                if t0 + stretch.to < e.duration - 0.05 { e.cut(from: t0 + stretch.to, to: e.duration) }
                if stretch.from > 0.05 { e.cut(from: t0, to: t0 + stretch.from) }
                await applyEdits(e)
                preview.setTrim(start: preview.trimStart, end: preview.duration)
                made.did.append("kept the \(Self.seconds(stretch.to - stretch.from)) where the most happens")
            } else if outputLength + cardTail < length.range.lowerBound {
                made.notes.append("The recording is \(Self.seconds(outputLength + cardTail)) long\(cardTail > 0 ? " with its end card" : ""); for \(destination.title), \(Int(length.range.lowerBound))–\(Int(length.range.upperBound)) s works best.")
            }
        }

        if directed, shots.contains(where: { !$0.isDevice }), lastDirected.map({ made in shots.first { $0.id == made.id } != made }) ?? true {
            applyDirector()
        }

        // The words: only what was typed (words read off the screen make poor headlines). Beside or
        // over the device; on the opening card for a launch, and for a wide recording in a wide
        // frame, which leaves no room for them beside it.
        let words = headline?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // (Not a website's hero: its words go beside the page or window from the first frame, as
        // the Headline template lays a wide screen out. A card of words alone held the product
        // back two seconds, on a first frame that was empty.)
        let onCard = destination == .launch || (recordingIsWide && destination.shapes.first == .landscape && destination != .website)
        let template = Template.all.first { $0.name == destination.template(headline: !words.isEmpty && !onCard) }
        if let template { made.did.append("used the \(template.name) template") }
        if !words.isEmpty { made.did.append("titled it “\(words)”\(onCard ? " on its opening card" : "")") }
        if destination == .launch, name.isEmpty { made.notes.append("Give your app's name for the closing card (and the opening one).") }
        if destination == .reels && !recordingIsWide || destination == .website {
            if name.isEmpty { made.notes.append("Give your app's name for an end card.") } else { made.did.append("ended it on \(name)'s end card") }
        }

        // What's tapped, pointed out: a callout on the controls that matter, named from their
        // words (in place of any there were). Polish then keeps their labels off the titles in
        // each shape.
        if !touches.isEmpty, !isLocked(.titles), !offLanes.contains(.titles) {
            progress("Pointing out what's tapped")
            let taps = await tapsWithControls()
            let pointed = CalloutRenderer.key(CalloutRenderer.fromTaps(taps, length: outputLength), count: destination.callouts)
            if !pointed.isEmpty {
                callouts = pointed
                let named = pointed.filter(\.hasLabel).count
                made.did.append(named == pointed.count ? "named \(Self.count(named, "tapped control")) with a callout"
                                : "pointed out \(Self.count(pointed.count, "tapped control")) with a callout")
            }
        }

        // The music, if any: added, its beat found, for Polish to cut to.
        if let music {
            progress("Adding the music")
            var clip = AudioClip(url: music, lane: .music, start: 0)
            clip.volume = 0.8; clip.fadeIn = 0.5; clip.fadeOut = 1.5; clip.loop = true; clip.duck = true
            audio.clips.append(clip)
            loadAudioInfo(music)
            for _ in 0..<40 where beatGrids[music] == nil { try await Task.sleep(for: .milliseconds(250)) }
            made.did.append(beatGrids[music] == nil ? "added the music (it has no steady beat to cut to)" : "added the music")
        }

        // Each shape laid out, polished, reviewed and exported for itself; the main shape last, so
        // the project is left in it.
        let place = folder ?? workingFolder
        let several = destination.shapes.count > 1
        let standIns = Set([Title().text, Template.secondLine])
        for shape in destination.shapes.reversed() {
            let label = shape.rawValue.replacingOccurrences(of: ":", with: "x")
            progress("Styling \(label)")
            if aspect != shape { aspect = shape }
            // The words in first, so the template sets them as the headline they are (on two
            // lines in a tall frame), not as the stand-in it would have placed.
            if let template, template.headline, !words.isEmpty {
                if let i = titles.firstIndex(where: { !$0.isPicture }) { titles[i].text = words } else {
                    var t = Title()
                    t.text = words
                    titles.append(t)
                }
            }
            if let template { apply(template, cardName: nil) }
            // A template made for 9:16 serves the App Store's sizes too.
            if aspect != shape { aspect = shape }
            if let template, template.headline, !words.isEmpty, let i = titles.firstIndex(where: { !$0.isPicture }) {
                // Over the device in a tall frame, the headline is the hook: up for the first
                // seconds, then the camera is free to close in on what's tapped.
                if template.aspect != nil {
                    titles[i].start = 0.4
                    titles[i].duration = min(3.1, max(1, outputLength - 1.5))
                    // A reel is judged on its first frame (it's the cover, and the half second
                    // in which it's swiped past or not): the words are there from the start,
                    // not arriving once the phone has.
                    if destination == .reels {
                        titles[i].start = 0
                        titles[i].animIn = .none
                        // Long enough to read twice, and gone in time for the camera to close in
                        // on the first taps: behind the phone, it holds the camera wide while it's up.
                        titles[i].duration = min(titles[i].duration + 0.4, Self.reelHook)
                    }
                }
            }
            titles.removeAll { standIns.contains($0.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
            (selectedTitle, editingTitle) = (nil, nil)
            if onCard, !(name.isEmpty && words.isEmpty) {
                // A website's opening card is its hook: the headline alone, large (the end card
                // names the app). A launch opens on the app's name with the headline under it.
                let hook = destination == .website && !words.isEmpty
                cards.name = hook || name.isEmpty ? words : name
                cards.tagline = hook || name.isEmpty ? "" : words
                cards.intro = true
                cards.outro = destination == .launch && !name.isEmpty
            }
            // A reel ends on the app: its name (with your brand's logo), the headline and where to
            // get it, over its last screen. Not for a computer's screen, which the App Store
            // button wouldn't suit.
            if endsOnCard {
                if let logo { cards.logo = logo }
                endOnCard(name: name, line: words, button: cardButton)
                if cards.logo == nil, shape == destination.shapes.first {
                    made.notes.append("The end card has no icon: give the app's (logo: a picture file, or logo_from_recording: [time, x, y, w, h] to cut it from the recording).")
                }
                // The card says the headline: not the template's again over the ending as well,
                // which would cross the card's words as it arrives.
                if !words.isEmpty, let head = titles.first(where: { !$0.isPicture }) {
                    titles.removeAll { $0.id != head.id && $0.text == head.text && $0.start > head.start }
                }
            }

            // In your brand, when you've set one up (before Polish, which keeps its words readable).
            if !brandKit.isEmpty {
                brandedSettings = brandKit.apply(to: brandedSettings, length: outputLength, frame: brandFrame)
                if shape == destination.shapes.first { made.did.append("put it in your brand") }
            }

            // Then everything Polish does: the director's shots on each control tapped, the ending,
            // readable titles, the beat.
            progress("Polishing \(label)")
            if await polishNow(), shape == destination.shapes.first, let summary = directedSummary { made.polished = summary }
            made.left += await fullReview(exportShapes: [shape]).map { issue in
                var i = issue
                if several { i.message = "In \(label): " + i.message }
                return i
            }

            progress("Exporting \(label)")
            let file = "\(fileName) – \(destination.title)\(several ? " \(label)" : "").mp4"
            let url = place.appendingPathComponent(file)
            do {
                _ = try await agentExport(to: url) { o in
                    o.aspect = shape
                    o.preset = .hd1080
                    if o.codec == .prores4444 { o.codec = .hevc }
                    // App Store Connect takes H.264 at 30 fps only.
                    if shape.isAppStore { o.codec = .h264; o.fps = 30; o.tenBit = false }
                }
                made.files.insert(url, at: 0)
            } catch AgentExportRefusal.previewLength(let s) {
                made.notes.append(String(format: "Not exported in \(label): an App Store preview is 15–30 s, and this is %.1f s.", s))
            }
        }
        if several { made.did.append("fitted and polished it for each of \(destination.shapes.map { $0.rawValue }.joined(separator: ", "))") }
        return made
    }
}

/// The sheet Insert › Make It for Me… shows.
struct MakeVideoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var destination = Destination.reels
    @State private var headline = ""
    @State private var appName = ""
    @State private var music: URL?
    @State private var exportFolder: URL?
    @State private var working: String?
    @State private var made: MadeVideo?
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(made.map { $0.files.isEmpty ? "No files exported" : "Export complete" } ?? "Auto-Create & Export")
                .font(.title2.weight(.semibold))
            if made == nil {
                Text("Create and save a finished video automatically. Bezelcut chooses a section of your recording, applies a template, adjusts the camera and exports for your destination. This changes your current edit; Undo restores the edit but keeps exported files.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let made {
                result(made)
            } else {
                form
            }
        }
        .padding(22)
        .frame(width: 460)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Where it's going", selection: $destination) {
                ForEach(Destination.allCases) { d in
                    VStack(alignment: .leading) {
                        Text(d.title)
                        Text(d.detail).font(.caption).foregroundStyle(.secondary)
                    }.tag(d)
                }
            }
            .pickerStyle(.radioGroup)
            TextField("Headline (optional)", text: $headline, prompt: Text("A few words on what it does"))
            if destination == .launch {
                TextField("Your app's name, for the cards", text: $appName)
            }
            HStack {
                Button(music == nil ? "Add Music…" : music!.lastPathComponent) { chooseMusic() }
                if music != nil { Button("Remove") { music = nil }.buttonStyle(.borderless) }
            }
            HStack {
                Text("Save to").foregroundStyle(.secondary)
                Button {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.canCreateDirectories = true
                    panel.allowsMultipleSelection = false
                    panel.directoryURL = outputFolder
                    panel.message = "Choose where to save the finished video"
                    if panel.runModal() == .OK { exportFolder = panel.url }
                } label: {
                    Label(outputFolder.lastPathComponent, systemImage: "folder")
                }
                .help(outputFolder.path)
                .disabled(working != nil)
            }
            if let failure { Text(failure).foregroundStyle(.red).font(.callout) }
            HStack {
                if let working { ProgressView().controlSize(.small); Text(working + "…").foregroundStyle(.secondary) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(working != nil)
                Button("Create & Export") { make() }.keyboardShortcut(.defaultAction).disabled(working != nil)
            }
        }
    }

    private func result(_ made: MadeVideo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(made.summary).fixedSize(horizontal: false, vertical: true)
            ForEach(made.notes, id: \.self) { Text($0).foregroundStyle(.orange).font(.callout) }
            if !made.left.isEmpty {
                Text("Still worth a look: " + made.left.prefix(3).map(\.message).joined(separator: " ")).font(.callout).foregroundStyle(.secondary)
            }
            ForEach(made.files, id: \.self) { Text($0.lastPathComponent).font(.callout.monospaced()) }
            HStack {
                Spacer()
                if let first = made.files.first {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(made.files.isEmpty ? [first] : made.files) }
                }
                Button("Review Edit") {
                    model.switchMode(to: .edit)
                    dismiss()
                }
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
    }

    private var outputFolder: URL {
        exportFolder ?? model.exportFolder ?? model.defaultExportURL().deletingLastPathComponent()
    }

    private func chooseMusic() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie]
        panel.message = "Choose music for the video"
        if panel.runModal() == .OK { music = panel.url }
    }

    private func make() {
        failure = nil
        working = "Starting"
        Task {
            let step = model.beginOneStep()
            do {
                let result = try await model.makeVideo(for: destination, headline: headline, appName: appName.isEmpty ? nil : appName,
                                                       music: music, folder: outputFolder) { working = $0 }
                if let change = model.endOneStep(from: step) { model.autoSteps.append((change.from, change.to, "Auto-Create & Export")) }
                made = result
            } catch {
                _ = model.endOneStep(from: step)
                failure = "\(error)"
            }
            working = nil
        }
    }
}
