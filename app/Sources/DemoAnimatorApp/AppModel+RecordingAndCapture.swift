import AVFoundation
import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    // MARK: Recording a Simulator or an iPhone

    /// What can be recorded: the running Simulators, the iPhones and iPads on a cable, then the
    /// windows open on this Mac.
    var recordingSources: [RecordingSource] {
        simulators.map(RecordingSource.simulator) + iPhones.map(RecordingSource.device) + macWindows.map(RecordingSource.window)
    }

    /// Looks again for running Simulators and connected iPhones (when the window appears or
    /// comes back to the front). The first time, it lets connected iPhones show up at all, and
    /// from then on follows them being plugged in and out.
    func refreshRecordingSources() {
        Task { simulators = await SimulatorRecording.booted() }
        guard !FileAccess.sandboxed else { return }
        // Only once allowed: listing windows before that would ask for permission unprompted.
        if MacWindowRecorder.allowed { Task { macWindows = await MacWindowRecorder.windows() } }
        if deviceObservers.isEmpty {
            IPhoneRecorder.allowScreenCaptureDevices()
            for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
                deviceObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.iPhones = IPhoneRecorder.connected() }
                })
            }
        }
        iPhones = IPhoneRecorder.connected()
    }

    func record(_ source: RecordingSource) {
        switch source {
        case .simulator(let device): recordSimulator(device)
        case .device(let device): recordIPhone(device)
        case .window(let window):
            startRecording(named: window.appName) { try await MacWindowRecording.start(window, to: $0) }
        }
    }

    /// Opens the window picker, or asks to be allowed to record the screen first.
    func pickWindowToRecord() {
        guard MacWindowRecorder.allowed else { askToRecordWindows(); return }
        WindowPicker.present(for: self)
    }

    /// Records the last picked window (or screen) again, straight to the countdown.
    func recordAgain() {
        guard MacWindowRecorder.allowed else { askToRecordWindows(); return }
        WindowPicker.recordAgain(for: self)
    }

    /// Records the window or display chosen in the picker. `excluding` is the picker's own
    /// frame, kept out of a display's movie; `hideDesktopIcons` keeps the icons out of it too.
    func recordPicked(_ target: MacWindow, excluding: [CGWindowID], hideDesktopIcons: Bool) {
        startRecording(named: target.appName) {
            try await MacWindowRecording.start(target, to: $0, excluding: excluding, hideDesktopIcons: hideDesktopIcons)
        }
    }

    /// Recording a window before recording the screen is allowed: asks (the system's question,
    /// the first time); otherwise walks through turning it on in System Settings, then offers to
    /// reopen Bezelcut, as a new permission only counts once it has.
    func askToRecordWindows() {
        if MacWindowRecorder.requestAccess() {
            refreshRecordingSources()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Let Bezelcut record your screen"
        alert.informativeText = "1. Click Open System Settings.\n2. Turn on Bezelcut under Screen & System Audio Recording.\n3. Come back here and click Reopen Bezelcut."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn,
              let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(settings)
        let reopen = NSAlert()
        reopen.messageText = "Turned Bezelcut on?"
        reopen.informativeText = "Bezelcut reopens to start using it. Unsaved projects ask to be saved first."
        reopen.addButton(withTitle: "Reopen Bezelcut")
        reopen.addButton(withTitle: "Not Now")
        if reopen.runModal() == .alertFirstButtonReturn { Self.relaunch() }
    }

    /// Quits and opens Bezelcut again (once it has quit; given up after a minute, if quitting was
    /// cancelled).
    static func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "for i in $(seq 1 300); do kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null || exec open \"$0\"; sleep 0.2; done",
                          Bundle.main.bundleURL.path]
        try? task.run()
        NSApp.terminate(nil)
    }


    /// Starts recording `device`'s screen into Movies/Orbito, named for it (or for `name`: the
    /// app filmed). Stopping opens the recording.
    func recordSimulator(_ device: SimulatorDevice, named name: String? = nil) {
        startRecording(named: name ?? device.name) { try await SimulatorRecording.start(device, to: $0) }
    }

    /// Starts recording a connected iPhone's or iPad's screen and sound into Movies/Orbito.
    func recordIPhone(_ device: IPhoneDevice) {
        startRecording(named: device.name) { try await IPhoneRecording.start(device, to: $0) }
    }

    /// The app a Mac-window recording was made of, from the name `startRecording` gave its file
    /// ("Safari 2026-11-10 at 15.34.52.mov"): what the menu bar of Screen UI names. Nil for any
    /// other file, and for a recording of a phone, tablet, watch or whole display.
    var recordedAppName: String? {
        guard let name = input?.deletingPathExtension().lastPathComponent,
              let stamp = name.range(of: #" \d{4}-\d{2}-\d{2} at \d{2}\.\d{2}\.\d{2}$"#, options: .regularExpression) else { return nil }
        let app = String(name[..<stamp.lowerBound])
        let device = ["iPhone", "iPad", "Apple Watch", "Apple TV", "Apple Vision"].contains { app.hasPrefix($0) }
        return app.isEmpty || device || app.hasSuffix("Display") ? nil : app
    }

    func startRecording(named name: String, _ start: @escaping (URL) async throws -> any ScreenRecording) {
        guard screenRecording == nil, !startingRecording else { return }
        startingRecording = true
        recordingStatus = ""
        // "iPhone 17 Pro 2026-11-10 at 15.34.52.mov", as the system names screen recordings.
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let stamp = format.string(from: Date())
        let folder = (FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser)
            .appendingPathComponent("Orbito", isDirectory: true)
        let url = folder.appendingPathComponent("\(name) \(stamp).mov")
        Task {
            defer { startingRecording = false }
            do {
                screenRecording = try await start(url)
                recordingStarted = Date()
            } catch {
                recordingStatus = "\(error)"
                refreshRecordingSources()
            }
        }
    }

    /// Stops the recording: it fills this window if it's empty, otherwise goes on the timeline at
    /// the playhead. `ownWindow` opens it as a project of its own whatever this window holds (an
    /// agent's take: it isn't asked about, and no alert can wait on a click it can't make).
    func stopRecording(ownWindow: Bool = false) {
        guard let recording = screenRecording else { return }
        screenRecording = nil
        recordingStarted = nil
        Task {
            do {
                let url = try await recording.stop()
                // Read once stopped, so the last click is in.
                if let touches = recording.recordedTouches { Self.recordedTouches[url] = touches }
                // A window floats as itself; a whole display plays on a laptop.
                if let mac = recording as? MacWindowRecording, mac.window.display == nil { Self.recordedWindows.insert(url) }
                let keys = recording.recordedKeys
                if !keys.isEmpty { Self.recordedKeys[url] = keys }
                if let outer = recording.outerURL { Self.recordedDuoOuter[url] = outer }
                let folds = recording.recordedFolds
                if !folds.isEmpty { Self.recordedDuoFolds[url] = folds }
                // Like Matte: a take recorded from a project with footage goes on its timeline,
                // at the playhead, bringing its clicks, pointer and shortcuts with it. A Duo's
                // (two screens, its folds) still opens on its own.
                if !ownWindow, footage != nil, recording.outerURL == nil, folds.isEmpty, !Self.harness {
                    documentLog.info("recording added to timeline \(url.lastPathComponent, privacy: .public)")
                    let take = Self.recordedTouches.removeValue(forKey: url)
                    Self.recordedKeys.removeValue(forKey: url)
                    Self.recordedWindows.remove(url)
                    insertTake(url, touches: take, keys: keys)
                } else {
                    open(url)
                }
            } catch {
                recordingStatus = "\(error)"
            }
        }
    }

    /// Abandons the recording and deletes its file (the menu bar timer's Cancel Recording).
    func cancelRecording() {
        guard let recording = screenRecording else { return }
        screenRecording = nil
        recordingStarted = nil
        recording.cancel()
    }

    /// The Simulator recording under way, for an agent to play the take on.
    var simulatorRecording: SimulatorRecording? { screenRecording as? SimulatorRecording }
    /// Where the recording under way is being written.
    var screenRecordingURL: URL? { screenRecording?.url }
    /// The name of what's being recorded.
    var recordingDevice: String? { screenRecording?.deviceName }

    /// A Simulator or an iPhone is being recorded, or is about to be.
    var isRecordingScreen: Bool { screenRecording != nil || startingRecording }

    /// Ends the recording and keeps its file without opening it (for quitting). Left alone, the
    /// tool doing the recording would outlive the app and go on writing to the file.
    func finishRecordingAndWait(atMost seconds: Double) async {
        await finished(within: seconds) {
            while self.startingRecording { try? await Task.sleep(for: .milliseconds(50)) }
            guard let recording = self.screenRecording else { return }
            self.screenRecording = nil
            self.recordingStarted = nil
            _ = try? await recording.stop()
        }
    }

    func importTapLog() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Choose a JSON tap log: [{\"t\": 1.2, \"x\": 0.5, \"y\": 0.4, \"phase\": \"began\"}, …]"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            touches = try TouchImport.load(url, videoSize: preview.videoSize)
            style.hideIndicators = false
            tapStatus = ""
        } catch {
            tapStatus = "\(error)"
        }
    }

    /// Adds a tap where the preview was clicked (x, y in 0..1 of the preview), at the playhead.
    /// Click to Focus: the lens blur's focus on what is at canvas point (x, y) (0...1), turning
    /// lens blur on if it was off. A click on nothing leaves the focus as it was.
    func focus(at preview: PreviewController, x: Double, y: Double) {
        pickingFocus = false
        guard let f = preview.focusAt(x: Float(x), y: Float(y)), f.isFinite else { NSSound.beep(); return }
        checkpoint()
        style.focusOffset = min(max(f, -2), 2)
        if style.lensBlur == 0 { style.lensBlur = 0.3 }
    }

    func addTap(previewX: Double, previewY: Double) {
        checkpoint()
        guard let p = preview.screenPoint(x: previewX, y: previewY) else {
            NSSound.beep()
            return
        }
        var set = touches
        let sourceTime = edits?.sourceTime(at: preview.time) ?? preview.time
        set.tracks.append(TouchSet.tap(at: sourceTime, x: p.x, y: p.y))
        set.tracks.sort { $0.begin < $1.begin }
        if set.source == .none { set.source = .manual }
        touches = set
        pauses = nil
    }

    /// Every touch at once (agents adding taps, swipes and pinches).
    func setTouches(_ set: TouchSet) {
        touches = set.tracks.isEmpty ? TouchSet.pointerOnly(set.pointer) : set
        pauses = nil
    }

    /// Turns the recording `quarters` quarter turns clockwise, its crop edges with it: one step.
    func turnRecording(by quarters: UInt32) {
        guard !refuseLocked(.video) else { return }
        checkpoint()
        var new = crop
        let r = CropSettings.turn(crop.rect, by: quarters)
        new.left = r[0]; new.top = r[1]; new.right = max(0, 1 - r[0] - r[2]); new.bottom = max(0, 1 - r[1] - r[3])
        new.turns = (crop.turns + quarters) % 4
        setCrop(new)
    }

    /// A new crop. A new turn turns what's placed on the recording with it: taps, blurred areas.
    func setCrop(_ new: CropSettings) {
        let by = (new.turns % 4 + 4 - crop.turns % 4) % 4
        if by != 0 {
            touches = CropSettings.turn(touches, by: by)
            censors = censors.map { c in
                var c = c
                c.rect = CropSettings.turn(c.rect, by: by)
                return c
            }
            tapTargets = []
        }
        crop = new
    }

    func removeTap(at index: Int) {
        removeTaps(at: [index])
    }

    func removeTaps(at indices: [Int], step: Bool = true) {
        let sorted = Set(indices).sorted(by: >)
        guard !sorted.isEmpty else { return }
        if step { checkpoint() }
        var set = touches
        for i in sorted where set.tracks.indices.contains(i) {
            set.tracks.remove(at: i)
        }
        touches = set.tracks.isEmpty ? TouchSet.pointerOnly(set.pointer) : set
        pauses = nil
    }

    func clearTaps() {
        checkpoint()
        // The pointer isn't a tap: it stays.
        touches = TouchSet.pointerOnly(touches.pointer)
        pauses = nil
    }

    /// How big the pointer of a Mac recording is drawn (1 the system's size; 0 not drawn). Settles
    /// into history as other settings do (a slider's drag is one step).
    func setPointerScale(_ scale: Float) {
        guard var pointer = touches.pointer else { return }
        pointer.scale = min(max(scale, 0), 3)
        touches.pointer = pointer
    }

    // MARK: Camera moves

    /// Turns a preset camera move into a custom move with the same shape (one undo step).
    func editAsKeyframes(_ id: UUID) {
        guard let i = shots.firstIndex(where: { $0.id == id }), shots[i].canEditAsKeyframes else { return }
        checkpoint()
        shots[i] = shots[i].asKeyframes()
        selectedShot = id
    }

    func addShot(_ kind: CameraMoveKind) {
        guard !refuseLocked(.camera) else { return }
        checkpoint()
        if kind == .zoomToArea {
            redrawShot = nil
            drawingZoom = true
            addingTaps = false
            return
        }
        var s = CameraShot(kind: kind, start: max(0, preview.time - preview.trimStart))
        s.duration = min(3.5, max(1, preview.trimEnd - preview.trimStart - s.start))
        shots.append(s)
        selectedShot = s.id
    }

    /// Adds a device move (the device's own keyframed pose) at the playhead: for the selected
    /// device, the main one if none of the others is selected.
    func addDeviceMove() {
        guard !refuseLocked(.device) else { return }
        checkpoint()
        let start = max(0, preview.time - preview.trimStart)
        var s = CameraShot.deviceMove(start: start, duration: min(3, max(1, preview.trimEnd - preview.trimStart - start)))
        if let id = selectedDeviceTrack, extraTracks.contains(where: { $0.id == id && !$0.isFaceCam }) {
            s.deviceTrack = id
        }
        shots.append(s)
        selectedShot = s.id
    }

    func redrawZoom(_ id: UUID) {
        redrawShot = id
        drawingZoom = true
        addingTaps = false
    }

    /// Finishes drawing: corners are 0..1 of the preview. Returns false if the drag missed the screen.
    @discardableResult
    func finishZoomArea(from a: CGPoint, to b: CGPoint) -> Bool {
        checkpoint()
        if drawingCensor { return finishCensorArea(from: a, to: b) }
        drawingZoom = false
        guard abs(a.x - b.x) > 0.01, abs(a.y - b.y) > 0.01,
              let p = preview.screenPoint(x: min(a.x, b.x), y: min(a.y, b.y)),
              let q = preview.screenPoint(x: max(a.x, b.x), y: max(a.y, b.y)) else {
            NSSound.beep()
            return false
        }
        let rect = [min(p.x, q.x), min(p.y, q.y), abs(q.x - p.x), abs(q.y - p.y)]
        if let id = redrawShot, let i = shots.firstIndex(where: { $0.id == id }) {
            shots[i].rect = rect
        } else {
            var s = CameraShot(kind: .zoomToArea, start: max(0, preview.time - preview.trimStart))
            s.duration = min(3, max(1, preview.trimEnd - preview.trimStart - s.start))
            s.rect = rect
            shots.append(s)
            selectedShot = s.id
        }
        redrawShot = nil
        return true
    }

    // MARK: Privacy

    func pushCensors() { preview.setCensors(censorRegions(censors, edits: edits)) }

    func pushHands() {
        preview.setHandSpans(handSpans(hands, edits: edits))
        preview.setTyping(Typing.keys(typing, edits: edits))
    }

    func drawCensor() {
        guard !refuseLocked(.blur) else { return }
        drawingCensor = true
        drawingZoom = false
        addingTaps = false
    }

    @discardableResult
    func finishCensorArea(from a: CGPoint, to b: CGPoint) -> Bool {
        checkpoint()
        drawingCensor = false
        guard abs(a.x - b.x) > 0.005, abs(a.y - b.y) > 0.005,
              let p = preview.screenPoint(x: min(a.x, b.x), y: min(a.y, b.y)),
              let q = preview.screenPoint(x: max(a.x, b.x), y: max(a.y, b.y)) else {
            NSSound.beep()
            return false
        }
        let rect = [min(p.x, q.x), min(p.y, q.y), abs(q.x - p.x), abs(q.y - p.y)]
        let t = edits?.sourceTime(at: preview.time) ?? preview.time
        let c = Censor(rect: rect, start: t, end: t + 3, label: "Area", wholeVideo: true)
        censors.append(c)
        selectedCensor = c.id
        return true
    }

    func findPrivateInfo() {
        guard let footage else { return }
        scanningPrivacy = true
        privacyStatus = ""
        activity = ("Finding private info", 0)
        // As with taps: a scan stopped and winding down leaves the next one alone.
        privacyScan += 1
        let scan = privacyScan
        privacyTask = Task {
            defer {
                if scan == privacyScan {
                    if scanningPrivacy { activity = detectingTaps ? tapActivity : nil }
                    scanningPrivacy = false
                }
            }
            do {
                let found = try await PrivacyScan.scan(footage) { p in
                    Task { @MainActor in if self.scanningPrivacy, scan == self.privacyScan { self.activity = ("Finding private info", p) } }
                }
                try Task.checkCancellation()
                guard self.sameFootage(footage) else { return }
                censors.removeAll { $0.label != "Area" }
                censors += found.map { c in
                    var c = c
                    c.rect = CropSettings.turn(c.rect, by: crop.turns)
                    return c
                }
                // Says what was looked for, so "nothing found" isn't read as "nothing private here".
                let names = ["Card": "card numbers", "Email": "emails", "IBAN": "bank account numbers", "Key": "keys", "Phone": "phone numbers"]
                let kinds = Set(found.map(\.label)).sorted().map { names[$0] ?? $0.lowercased() }.joined(separator: ", ")
                privacyStatus = found.isEmpty
                    ? "No emails, phone numbers, card or bank account numbers, or keys found. Names, addresses and passwords aren't looked for: use Blur an Area."
                    : "Blurred \(kinds). Names, addresses and passwords aren't looked for: use Blur an Area."
            } catch {
                privacyStatus = Self.friendly(error)
            }
        }
    }

    func removeCensor(_ id: UUID) {
        checkpoint()
        censors.removeAll { $0.id == id }
        if selectedCensor == id { selectedCensor = nil }
    }

    func removeShot(_ id: UUID) {
        checkpoint()
        shots.removeAll { $0.id == id }
        if selectedShot == id { selectedShot = nil }
    }

    /// Spans on the timeline (edited time).
    var shotSpans: [(start: Double, end: Double, selected: Bool)] {
        shots.map { (preview.trimStart + $0.start, preview.trimStart + $0.start + $0.duration, $0.id == selectedShot) }
    }

    /// Re-renders the look thumbnails (after saving a look).
    func refreshLookImages() { renderLooks() }

    /// Pictures of every look and template on the recording, drawn one by one beside the main
    /// thread: each sets up a renderer, and a desk reads its room, which together would hold up
    /// the window for seconds. The ones there are stay until theirs is drawn.
    func renderLooks() {
        lookPoster = preview.poster
        thumbnailsAsked = true
        var stills: [PresetStill] = []
        for look in Look.all + presets.looks.map(\.look) {
            var s = look.style(from: defaultStyle)
            s.deviceScale = min(s.deviceScale, 0.8)
            stills.append(PresetStill(id: look.id, of: .look, palette: look.colors.map { [$0.0, $0.1] } ?? preview.palette, style: s))
        }
        for template in Template.all {
            // At the shape the template is made for (a wide frame, unless it sets one).
            let shape = template.aspect ?? .landscape
            var base = defaultStyle
            base.deviceSize = style.deviceSize
            base.watchBand = style.watchBand
            base.deviceColor = style.deviceColor
            base.deviceModel = style.deviceModel
            var s = template.style(from: base, aspect: shape, wideDevice: deviceIsWide)
            if let cam = template.choreography?.thumbnailCamera ?? template.still {
                s.cameraYawDeg = cam.yaw
                s.cameraPitchDeg = cam.pitch
                s.cameraDistance = cam.distance
                s.cameraPanY = template.still == nil ? 0.075 : 0
            }
            stills.append(PresetStill(id: template.id, of: shape == .landscape ? .wideTemplate : .tallTemplate,
                                      palette: template.builtInLook?.colors.map { [$0.0, $0.1] } ?? preview.palette, style: s))
        }
        // The desks last: they take the longest.
        presetStills = stills.filter { $0.style.stage == .none } + stills.filter { $0.style.stage != .none }
        draw(presetStills)
    }

    /// Draws the desks among the templates again, now that a room is here.
    func drawDeskTemplates() {
        // Whatever was still to come is drawn too.
        let left = Set(presetStillsLeft.map(\.id))
        draw(presetStills.filter { $0.style.stage != .none || left.contains($0.id) })
    }

    private func draw(_ stills: [PresetStill]) {
        let poster = preview.poster
        let sizes: [PresetStill.Kind: ThumbnailRenderer] = [.look: ThumbnailRenderer(width: 240, height: 160),
                                                            .wideTemplate: ThumbnailRenderer(width: 352, height: 198),
                                                            .tallTemplate: ThumbnailRenderer(width: 112, height: 198)]
        presetStillsLeft = stills
        presetStillsTask?.cancel()
        presetStillsTask = Task { [weak self] in
            for still in stills {
                guard let r = sizes[still.of] else { continue }
                await r.configureAside(poster: poster, palette: still.palette, style: still.style)
                guard !Task.isCancelled, let self else { return }
                let image = r.image(.static, at: 1, cached: false)
                if still.of == .look { self.lookImages[still.id] = image } else { self.templateImages[still.id] = image }
                self.presetStillsLeft.removeFirst()
            }
        }
    }

    /// What the studio tiles show depends on: the device's finish and the recording's picture.
    var studioImageKey: String {
        let s = style
        let poster = preview.poster.map { String(UInt(bitPattern: ObjectIdentifier($0).hashValue)) } ?? "none"
        return "\(s.deviceModel)|\(s.deviceSize)|\(s.watchBand)|\(s.duoPose)|\(s.duoFoldDeg)|\(s.deviceColor)|\(s.flat)|\(s.screenOnly)|\(s.screenCorner)|\(s.clay)|\(s.clayColor)|\(s.cornerRadius)|\(poster)"
    }

    /// Renders the device under each studio light: turned, so its frame and glass catch the
    /// light, on a dark neutral ground. Only when what they show has changed.
    func refreshStudioImages() {
        let key = studioImageKey
        guard key != studioImagesKey else { return }
        studioImagesKey = key
        let renderer = ThumbnailRenderer(width: 168, height: 112)
        var s = style
        s.deviceScale = 1.15
        s.deviceX = 0
        s.deviceY = 0.12
        s.deviceYawDeg = 32
        s.devicePitchDeg = -8
        s.deviceRollDeg = 0
        s.pattern = .none
        s.bloom = 0
        s.lensBlur = 0
        s.reflection = 0
        s.motionBlur = 0
        s.stage = .none
        let ground = [Rgb(r: 0.16, g: 0.16, b: 0.18), Rgb(r: 0.05, g: 0.05, b: 0.06)]
        var images: [Studio: CGImage] = [:]
        for studio in Studio.allCases {
            s.studio = studio
            renderer.configure(poster: preview.poster, palette: ground, style: s)
            images[studio] = renderer.image(.static, at: 1, cached: false)
        }
        studioImages = images
    }

    /// Renders the current device on each 3D desk stage for the Scene inspector's Stage tiles.
    func refreshStageImages() {
        let key = "\(studioImageKey)|\(style.stageProps)"
        guard key != stageImagesKey else { return }
        stageImagesKey = key
        let renderer = ThumbnailRenderer(width: 168, height: 112)
        var s = defaultStyle
        s.deviceSize = style.deviceSize
        s.watchBand = style.watchBand
        s.deviceColor = style.deviceColor
        s.deviceModel = style.deviceModel
        s.duoPose = style.duoPose
        s.duoFoldDeg = style.duoFoldDeg
        s.flat = style.flat
        s.screenOnly = style.screenOnly
        s.screenCorner = style.screenCorner
        s.clay = style.clay
        s.clayColor = style.clayColor
        s.stageProps = style.stageProps
        s.deviceScale = 0.78
        s.cameraYawDeg = -20
        s.cameraPitchDeg = 10
        s.cameraDistance = 1.08
        s.lensBlur = 0.22
        let ground = [Rgb(r: 0.16, g: 0.16, b: 0.18), Rgb(r: 0.05, g: 0.05, b: 0.06)]
        let poster = preview.poster
        stageImagesTask?.cancel()
        stageImagesTask = Task { [weak self] in
            for stage in Stage.allCases where stage != .none {
                s.stage = stage
                s.stageRoom = true
                s.studio = stage == .oak ? .bright : (stage == .obsidian || stage == .midnight) ? .rim : .soft
                s.reflection = (stage == .obsidian || stage == .midnight) ? 0.24 : stage == .concrete ? 0.12 : 0
                s.bloom = (stage == .obsidian || stage == .midnight || stage == .loft) ? 0.26 : stage == .walnut ? 0.22 : 0.16
                await renderer.configureAside(poster: poster, palette: ground, style: s)
                guard !Task.isCancelled, let self else { return }
                self.stageImages[stage] = renderer.image(.static, at: 1, cached: false)
            }
        }
    }

    func pushTitles() { preview.setTitles(liveTitles, cards: cards) }

    /// A title with no background can't be read once the camera zooms in over it: the phone
    /// fills the frame and the words sit on its screen (white on white, for most apps). This is
    /// the first moment that happens to `t`, in output seconds, else nil. The Text inspector
    /// offers a background then; nothing is changed by itself.
    func titleOverZoomedScreen(_ t: Title) -> Double? {
        guard !t.isPicture, t.depth == .front, t.background == .none else { return nil }
        let zooms = shots.filter { shot in
            guard !shot.isDevice else { return false }
            switch shot.kind {
            case .zoomToArea, .pushIn: return true
            case .keyframes: return shot.keys.contains { $0.zoom > 1.15 }
            default: return false
            }
        }
        let frame = aspect.size(.hd1080)
        let size = TitleRenderer.box(t, frame: CGSize(width: frame.width, height: frame.height))
        let box = CGRect(x: CGFloat(t.x) - size.width / 2, y: CGFloat(t.y) - size.height / 2,
                         width: size.width, height: size.height)
        let corners: [(Float, Float)] = [(0, 0), (1, 0), (1, 1), (0, 1)]
        for shot in zooms.sorted(by: { $0.start < $1.start }) {
            let from = max(t.start, shot.start), to = min(t.start + t.duration, shot.start + shot.duration)
            guard to > from else { continue }
            for i in 0...10 {
                let time = from + (to - from) * Double(i) / 10
                let pts = corners.compactMap { preview.framePoint(at: time, x: $0.0, y: $0.1) }
                guard pts.count == 4 else { continue }
                let xs = pts.map(\.x), ys = pts.map(\.y)
                let screen = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
                if screen.intersects(box) { return time }
            }
        }
        return nil
    }

    /// Adds a title at the playhead and selects it.
    func addTitle() {
        guard !refuseLocked(.titles) else { return }
        checkpoint()
        var t = Title()
        // Headlines go above the device: make room the first time.
        if !titles.contains(where: { !$0.isPicture }) && style.deviceScale > 0.64 { style.deviceScale = 0.64 }
        t.y = aspect == .landscape ? 0.09 : 0.1
        t.start = max(0, preview.time - preview.trimStart)
        t.duration = min(3, max(1, preview.trimEnd - preview.trimStart - t.start))
        titles.append(t)
        selectedTitle = t.id
        editingTitle = t.id
        // A title takes a moment to arrive. Paused at its very start there would be nothing to
        // see, so the playhead steps to where the title has landed.
        if !preview.isPlaying { preview.seek(to: preview.trimStart + t.start + min(0.6, t.duration / 2)) }
    }

    /// Asks for a picture and adds it at the playhead, over the middle of the frame, selected:
    /// a logo, a sticker or a screenshot, placed, timed and animated as a title is.
    func addPicture() {
        guard !refuseLocked(.titles), let url = Self.choosePicture(message: "Choose a picture to show on the video") else { return }
        checkpoint()
        var t = Title.picture(url)
        t.start = max(0, preview.time - preview.trimStart)
        t.duration = min(3, max(1, preview.trimEnd - preview.trimStart - t.start))
        titles.append(t)
        selectedTitle = t.id
        showSelectionInInspector()
        if !preview.isPlaying { preview.seek(to: preview.trimStart + t.start + min(0.6, t.duration / 2)) }
    }

    /// Shows another picture in picture layer `id`, keeping its place, height, timing and look.
    func replacePicture(_ id: UUID) {
        guard titles.contains(where: { $0.id == id && $0.isPicture }),
              let url = Self.choosePicture(message: "Choose the picture to show instead") else { return }
        checkpoint()
        guard let i = titles.firstIndex(where: { $0.id == id }) else { return }
        titles[i].image = url
    }

    static func choosePicture(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = TitleRenderer.pictureTypes
        panel.message = message
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        guard TitleRenderer.pictureAspect(url) != nil else {
            let alert = NSAlert()
            alert.messageText = "Couldn't read “\(url.lastPathComponent)”"
            alert.informativeText = "Choose a PNG, JPEG, HEIC, TIFF, GIF or WebP picture."
            alert.runModal()
            return nil
        }
        return url
    }

    /// ⌘B while typing a title on the canvas: bold on or off, as the toolbar's B does.
    func toggleBoldOfEditedTitle() {
        guard let i = titles.firstIndex(where: { $0.id == editingTitle }) else { return }
        let bold = titles[i].weight == .bold || titles[i].weight == .heavy
        titles[i].weight = bold ? .regular : .bold
    }

    func removeTitle(_ id: UUID) {
        checkpoint()
        titles.removeAll { $0.id == id }
        if selectedTitle == id { selectedTitle = nil }
    }

    func chooseLogo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose a logo or app icon"
        if panel.runModal() == .OK, let url = panel.url { cards.logo = url }
    }

    func chooseMusic() { addAudio(lane: .music) }

    func updateSummary() {
        let s = preview.videoSize
        let size = s == .zero ? "" : " · \(Int(s.width))×\(Int(s.height))"
        let length = preview.isStill ? "Screenshot" : formatTime(preview.duration) + (edits == nil ? "" : " edited")
        // (The recording's shape guesses phone or tablet; a laptop is chosen, never guessed.)
        let device = style.screenOnly ? "Screen" : style.deviceSize == .monitor ? "Studio Display" : style.deviceSize == .monitorXdr ? "Studio Display XDR" : style.deviceSize == .imac ? "iMac 24\"" : style.deviceSize == .laptop ? "Laptop" : style.deviceSize == .laptop16 ? "MacBook Pro 16\"" : style.deviceSize == .laptopOled ? "MacBook Pro 14\" OLED" : style.deviceSize == .laptop16Oled ? "MacBook Pro 16\" OLED" : style.deviceSize == .duo ? "iPhone Duo" : style.deviceSize.watchFrameName ?? preview.deviceName
        let devices = deviceTracks.isEmpty ? device : "\(deviceTracks.filter { $0.lane == nil }.count + 1) Devices"
        // (Unsaved changes show as the dot in the window's close button, which keeps up with
        // every change; a word here only did when this summary happened to be rebuilt.)
        // Set only when it changes: a device drag rebuilds it on every step.
        let summary = length + size + " · " + devices
        if videoSummary != summary { videoSummary = summary }
    }

    func usePaletteAsGradient() {
        checkpoint()
        guard preview.palette.count == 2 else { return }
        color1 = color(preview.palette[0])
        color2 = color(preview.palette[1])
        backgroundMode = .gradient
    }

    func pushBackground() {
        let choice = background
        Task { await preview.setBackground(choice) }
    }

    func refreshThumbnails() {
        thumbnailTask?.cancel()
        thumbnailTask = Task {
            try? await Task.sleep(for: .milliseconds(150)) // coalesce slider drags
            guard !Task.isCancelled else { return }
            thumbnails.configure(poster: preview.poster, palette: preview.palette, style: style)
            if !thumbnailsAsked || lookPoster !== preview.poster { renderLooks() }
        }
    }

}

/// Something whose screen can be recorded.
enum RecordingSource: Identifiable {
    case simulator(SimulatorDevice)
    case device(IPhoneDevice)
    case window(MacWindow)

    var id: String {
        switch self {
        case .simulator(let d): return "sim-" + d.id
        case .device(let d): return "dev-" + d.id
        case .window(let w): return "win-\(w.id)"
        }
    }

    var name: String {
        switch self {
        case .simulator(let d): return d.name
        case .device(let d): return d.name
        case .window(let w): return w.name
        }
    }

    /// A Simulator or a device on a cable, not a Mac window.
    var isDevice: Bool { if case .window = self { false } else { true } }

    /// "Simulator", "iPhone", "iPad" or "Window", for labels.
    var kind: String {
        switch self {
        case .simulator: return "Simulator"
        case .device(let d): return d.kind
        case .window: return "Window"
        }
    }
}

/// A look or a template, as its thumbnail is drawn.
struct PresetStill {
    enum Kind { case look, wideTemplate, tallTemplate }
    let id: String
    let of: Kind
    let palette: [Rgb]
    let style: Style
}
