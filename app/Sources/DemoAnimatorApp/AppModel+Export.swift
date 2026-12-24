import AVFoundation
import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    // MARK: Export

    func defaultExportURL() -> URL {
        let base = workingFolder
        let (w, h) = outputSize()
        let ext = outputKind == .mp4 ? codec.fileExtension : outputKind.rawValue
        return base.appendingPathComponent("\(fileName) \(w)x\(h).\(ext)")
    }

    func chooseExportURL() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [outputKind == .gif ? .gif : outputKind == .png ? .png : codec == .prores4444 ? .quickTimeMovie : .mpeg4Movie]
        panel.nameFieldStringValue = (exportURL ?? defaultExportURL()).lastPathComponent
        panel.directoryURL = (exportURL ?? defaultExportURL()).deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url {
            exportURL = url
            replaceConfirmed = url // the panel has already asked about a file of that name
        }
    }

    /// Options for the current project, before any per-format overrides.
    /// What a still of the video as it is now is rendered with (a note's before and after).
    func stillOptions() -> ExportOptions { baseOptions() }

    func baseOptions() -> ExportOptions {
        var options = ExportOptions()
        options.preset = quality
        options.aspect = aspect
        options.customSize = aspect == .custom ? customSize : nil
        options.codec = codec
        options.tenBit = tenBit
        options.touches = editedTouches
        options.edits = edits
        options.audio = liveAudio
        options.titles = liveTitles
        options.callouts = liveCallouts
        options.captions = captions
        options.cameraShots = liveShots
        options.crop = crop
        options.censors = censorRegions(censors, edits: edits)
        options.handSpans = handSpans(hands, edits: edits)
        options.typing = Typing.keys(typing, edits: edits)
        options.cards = cards
        options.fps = fps
        options.motion = motion
        options.background = background
        options.environment = environmentImage
        options.screenChrome = screenChrome
        options.scene = scene?.options
        options.style = style
        options.primaryPlacement = primaryPlacement
        options.primaryVisibleEnd = primaryVisibleEnd
        options.rotationMarkers = liveRotations
        options.foldMarkers = liveFolds
        options.outerVideo = liveOuter
        options.outerVideoOffset = outerVideoOffset
        options.extraTracks = extraTracks
        options.start = preview.trimStart
        options.end = preview.trimEnd
        options.kind = outputKind
        options.gifFPS = gifFPS
        options.gifWidth = gifWidth
        if stillAtPlayhead { options.stillTime = preview.outputTime(at: preview.time) }
        if exportRangeEnabled && outputKind != .png { options.window = clampedExportRange }
        if preview.isStill { options.stillDuration = preview.primaryDuration }
        // Also covers an App Store aspect restored from a project or saved settings.
        if aspect.isAppStore { options.codec = .h264; options.fps = 30; options.tenBit = false }
        options.watermark = Licence.shared.marksExports
        return options
    }

    /// The files a batch export writes: one per checked preset, into `exportFolder`.
    var batchJobs: [(url: URL, options: ExportOptions, name: String)] {
        let folder = exportFolder ?? defaultExportURL().deletingLastPathComponent()
        return ExportPresetSpec.all.filter { batchPresets.contains($0.id) }.map { spec in
            var o = baseOptions()
            o.window = nil
            o.customSize = nil
            spec.apply(to: &o)
            let ext = spec.kind == .gif ? "gif" : spec.kind == .png ? "png" : spec.codec.fileExtension
            return (folder.appendingPathComponent("\(fileName) – \(spec.name).\(ext)"), o, spec.name)
        }
    }

    func chooseExportFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = exportFolder ?? defaultExportURL().deletingLastPathComponent()
        if panel.runModal() == .OK { exportFolder = panel.url }
    }

    /// Titles still showing the words they were made with ("Your headline", a template's second
    /// line): stand-ins that were meant to be replaced.
    var standInTitles: [Title] {
        let standIns: Set<String> = [Title().text, Template.secondLine]
        return titles.filter { standIns.contains($0.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// Before exporting with a stand-in title still in the video: offers to go and edit it.
    /// False means don't export. (The screenshot harness exports without asking.)
    func confirmStandInTitles() -> Bool {
        let found = standInTitles
        guard let first = found.first, ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SHOTS"] == nil else { return true }
        let alert = NSAlert()
        alert.messageText = found.count == 1 ? "A title still says “\(first.text)”" : "\(found.count) titles still have their stand-in words"
        alert.informativeText = found.count == 1 ? "It will appear in the video as it is."
                                                 : "“\(found.map(\.text).joined(separator: "” and “"))” will appear in the video as they are."
        alert.addButton(withTitle: found.count == 1 ? "Edit Title" : "Edit Titles")
        alert.addButton(withTitle: "Export Anyway")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            // Open the title in Edit mode's sidebar with the cursor in its text field.
            showExport = false
            switchMode(to: .edit)
            preview.pause()
            preview.seek(to: preview.trimStart + first.start + min(0.6, first.duration / 2))
            selectedTitle = first.id
            showInspector = true
            editingTitle = first.id
            return false
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    /// Before exporting an App Store preview of a length App Store Connect turns away (15 to 30 s
    /// only): offers to leave it out of the batch. `batch` is the batch's IDs, or nil for a single
    /// export. Returns the IDs to leave out; nil means don't export. (Not in the screenshot harness.)
    func confirmPreviewLength(batch: [String]?) -> Set<String>? {
        let length = batch == nil ? exportDuration : preview.outputLength
        guard !OutputAspect.appStorePreviewLengths.contains(length),
              ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SHOTS"] == nil else { return [] }
        var previews: [String] = []
        if let batch {
            previews = ExportPresetSpec.all.filter { batch.contains($0.id) && $0.kind == .mp4 && $0.aspect.isAppStore }.map(\.id)
            guard !previews.isEmpty else { return [] }
        } else {
            guard aspect.isAppStore, outputKind == .mp4 else { return [] }
        }
        let others = (batch?.count ?? 0) > previews.count
        let alert = NSAlert()
        alert.messageText = "App Store previews must be 15 to 30 seconds long"
        alert.informativeText = "This video is \(formatTime(length)), so App Store Connect won't accept the App Store Preview."
        if others { alert.addButton(withTitle: "Leave It Out") }
        alert.addButton(withTitle: "Export Anyway")
        alert.addButton(withTitle: "Cancel")
        switch (others, alert.runModal()) {
        case (true, .alertFirstButtonReturn): return Set(previews)
        case (true, .alertSecondButtonReturn), (false, .alertFirstButtonReturn): return []
        default: return nil
        }
    }

    /// Before exporting over files that are already there: asks first. False means don't export.
    /// (Not for a name just chosen in the save panel, which asked itself; nor in the screenshot harness.)
    func confirmReplacing(_ urls: [URL]) -> Bool {
        let existing = urls.filter { $0 != replaceConfirmed && FileManager.default.fileExists(atPath: $0.path) }
        replaceConfirmed = nil
        guard let first = existing.first, ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SHOTS"] == nil else { return true }
        let folder = first.deletingLastPathComponent().lastPathComponent
        let alert = NSAlert()
        alert.messageText = existing.count == 1 ? "“\(first.lastPathComponent)” already exists. Replace it?"
                                                : "\(existing.count) of these files already exist. Replace them?"
        alert.informativeText = existing.count == 1
            ? "A file with the same name is already in “\(folder)”. Replacing it overwrites what's there now."
            : "“\(existing.map(\.lastPathComponent).joined(separator: "”, “"))” are already in “\(folder)”. Replacing them overwrites what's there now."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Puts the frame under the playhead on the clipboard as a PNG, rendered as an export would
    /// render it (at the project's size, with titles, and watermarked the same way).
    func copySnapshot() {
        guard let footage else { return }
        var options = baseOptions()
        options.kind = .png
        options.stillTime = preview.outputTime(at: preview.time)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Bezelcut Snapshot \(UUID().uuidString).png")
        Task { @MainActor in
            defer { try? FileManager.default.removeItem(at: url) }
            do {
                _ = try await Exporter().export(footage: footage, output: url, options: options)
                let data = try Data(contentsOf: url)
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setData(data, forType: .png)
                let (w, h) = outputSize()
                notify("Snapshot copied (\(w)×\(h) PNG)")
            } catch {
                notify("Couldn't copy the snapshot: \(error.localizedDescription)")
            }
        }
    }

    /// `only`: in a batch, export just these destinations (Try Again after some failed).
    enum AgentExportRefusal: Error {
        case busy
        case standIns([String])
        case previewLength(Double)
        case noVideo
    }

    /// One file exported as an agent asks: the project's own settings (the licence's mark
    /// included), changed by `adjust`, shown in the window's toolbar as any export is, and waited
    /// for. What Export asks the user about (stand-in titles, an App Store preview's length) is
    /// refused instead, for the agent to fix.
    func agentExport(to url: URL, adjust: (inout ExportOptions) -> Void) async throws -> ExportStats {
        guard let footage else { throw AgentExportRefusal.noVideo }
        if case .running = exportState { throw AgentExportRefusal.busy }
        let standIns = standInTitles.map(\.text)
        guard standIns.isEmpty else { throw AgentExportRefusal.standIns(standIns) }
        var options = baseOptions()
        options.window = nil
        options.stillTime = nil
        options.kind = OutputKind(url: url)
        adjust(&options)
        if options.aspect.isAppStore {
            let length = preview.cardTiming.total
            guard OutputAspect.appStorePreviewLengths.contains(length) else { throw AgentExportRefusal.previewLength(length) }
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let exporter = Exporter()
        self.exporter = exporter
        exportedFiles = []
        exportState = .running(progress: 0, remaining: nil)
        showExportResult = false
        let started = Date()
        defer { self.exporter = nil }
        do {
            let stats = try await exporter.export(footage: footage, output: url, options: options) { p in
                Task { @MainActor in
                    guard case .running = self.exportState else { return }
                    let elapsed = Date().timeIntervalSince(started)
                    self.exportState = .running(progress: p, remaining: p > 0.05 ? elapsed / p * (1 - p) : nil)
                }
            }
            exportedFiles = [url]
            exportState = .done(url, seconds: Date().timeIntervalSince(started))
            return stats
        } catch {
            exportState = error is ExportError && "\(error)" == "cancelled" ? .idle : .failed(Self.friendly(error))
            throw error
        }
    }

    func startExport(only: Set<String>? = nil) {
        guard let footage, confirmStandInTitles() else { return }
        // In the order of `batchJobs`.
        let batchIDs = ExportPresetSpec.all.filter { batchPresets.contains($0.id) }.map(\.id)
        let wanted = batchIDs.indices.filter { only?.contains(batchIDs[$0]) ?? true }
        guard let leftOut = confirmPreviewLength(batch: exportMode == .batch ? wanted.map { batchIDs[$0] } : nil) else { return }
        let picked = wanted.filter { !leftOut.contains(batchIDs[$0]) }
        let allBatch = exportMode == .batch ? batchJobs : []
        let jobs: [(url: URL, options: ExportOptions, name: String)] = exportMode == .batch
            ? picked.map { allBatch[$0] }
            : [(exportURL ?? defaultExportURL(), baseOptions(), "")]
        guard !jobs.isEmpty, confirmReplacing(jobs.map(\.url)) else { return }
        saveExportSettings()
        exportJobIDs = exportMode == .batch ? picked.map { batchIDs[$0] } : []
        exportJobIndex = 0
        exportJobProgress = 0
        exportFailedIDs = []
        exportStopRequested = false
        // The jobs above hold a copy of every setting, so editing while this runs doesn't change it.
        exportedFiles = []
        exportState = .running(progress: 0, remaining: nil)
        showExportResult = false
        showExport = false
        ExportNotifier.prepare()
        let started = Date()
        exportTask = Task {
            // One file failing doesn't stop the ones after it: they are tried too, and the
            // message says which didn't make it.
            var failures: [(name: String, reason: String)] = []
            do {
                for (i, job) in jobs.enumerated() {
                    if exportStopRequested { throw ExportError.cancelled }
                    // (The default place, the Orbito folder in Movies, may not be there yet.)
                    try? FileManager.default.createDirectory(at: job.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let exporter = Exporter()
                    self.exporter = exporter
                    exportLabel = jobs.count > 1 ? "\(i + 1) of \(jobs.count) · \(job.name)" : nil
                    exportJobIndex = i
                    exportJobProgress = 0
                    do {
                        _ = try await exporter.export(footage: footage, output: job.url, options: job.options) { p in
                            Task { @MainActor in
                                guard case .running = self.exportState else { return }
                                self.exportJobProgress = p
                                let overall = (Double(i) + p) / Double(jobs.count)
                                let elapsed = Date().timeIntervalSince(started)
                                let remaining = overall > 0.05 ? elapsed / overall * (1 - overall) : nil
                                self.exportState = .running(progress: overall, remaining: remaining)
                            }
                        }
                        exportedFiles.append(job.url)
                    } catch ExportError.cancelled {
                        throw ExportError.cancelled
                    } catch {
                        failures.append((job.name, Self.friendly(error)))
                        if exportJobIDs.indices.contains(i) { exportFailedIDs.insert(exportJobIDs[i]) }
                    }
                }
                exportJobIndex = jobs.count
                exportLabel = nil
                if let first = failures.first {
                    let message: String
                    if jobs.count == 1 {
                        message = first.reason
                    } else {
                        let names = failures.map(\.name).joined(separator: ", ")
                        message = "Saved \(exportedFiles.count) of \(jobs.count). \(names) didn't export: \(first.reason)"
                    }
                    exportState = .failed(message)
                    showExportResult = mode != .share
                    ExportNotifier.failed(message)
                } else {
                    exportState = .done(jobs[0].url, seconds: Date().timeIntervalSince(started))
                    showExportResult = mode != .share
                    ExportNotifier.finished(files: exportedFiles)
                }
            } catch {
                // Stopped: the files finished before then stay.
                exportState = .idle
            }
            exportLabel = nil
            self.exporter = nil
        }
    }

    /// Stops a running export and waits until it has cleared up after itself (for quitting),
    /// but no longer than `seconds`: a writer that never answers must not keep the app from
    /// quitting. What it had written so far is in a temporary folder, not at the destination.
    func stopExportAndWait(atMost seconds: Double) async {
        cancelExport()
        guard let exportTask else { return }
        await finished(within: seconds) { await exportTask.value }
    }

    /// Returns when `work` has finished or `seconds` have passed, whichever is first.
    func finished(within seconds: Double, _ work: @escaping @MainActor () async -> Void) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            var waiting = true
            let finish: @MainActor () -> Void = {
                guard waiting else { return }
                waiting = false
                continuation.resume()
            }
            Task { @MainActor in await work(); finish() }
            Task { @MainActor in try? await Task.sleep(for: .seconds(seconds)); finish() }
        }
    }

    // MARK: Remembered export settings

    func saveExportSettings() {
        let d = UserDefaults.standard
        d.set(codec.rawValue, forKey: "export.codec")
        d.set(quality.rawValue, forKey: "export.quality")
        d.set(fps, forKey: "export.fps")
        d.set(outputKind.rawValue, forKey: "export.kind")
        d.set(tenBit, forKey: "export.tenBit")
        d.set(gifFPS, forKey: "export.gifFPS")
        d.set(gifWidth, forKey: "export.gifWidth")
        d.set(Array(batchPresets), forKey: "export.batch")
        d.set(exportMode == .batch, forKey: "export.batchMode")
    }

    func loadExportSettings() {
        let d = UserDefaults.standard
        if let c = d.string(forKey: "export.codec").flatMap(OutputCodec.init(rawValue:)) { codec = c }
        if let q = d.string(forKey: "export.quality").flatMap(OutputPreset.init(rawValue:)) { quality = q }
        if d.object(forKey: "export.fps") != nil { fps = d.integer(forKey: "export.fps") }
        if let k = d.string(forKey: "export.kind").flatMap(OutputKind.init(rawValue:)) { outputKind = k }
        tenBit = d.bool(forKey: "export.tenBit")
        if d.object(forKey: "export.gifFPS") != nil { gifFPS = d.integer(forKey: "export.gifFPS") }
        if d.object(forKey: "export.gifWidth") != nil { gifWidth = d.integer(forKey: "export.gifWidth") }
        if let b = d.array(forKey: "export.batch") as? [String], !b.isEmpty { batchPresets = Set(b) }
        exportMode = d.bool(forKey: "export.batchMode") ? .batch : .single
        if aspect.isAppStore { codec = .h264; fps = 30; tenBit = false }
    }

    func cancelExport() {
        exportStopRequested = true
        exporter?.cancel()
    }
    func resetExport() {
        guard !isExporting else { return }
        exportState = .idle
        showExportResult = false
    }

    /// Runs the export that failed again: in a batch, only the files that didn't make it.
    func retryExport() {
        let failed = exportFailedIDs
        resetExport()
        startExport(only: exportMode == .batch && !failed.isEmpty ? failed : nil)
    }

    // MARK: Colour helpers

    func rgbColor(_ c: Color) -> Rgb { rgb(c) }

    func rgb(_ c: Color) -> Rgb {
        let n = NSColor(c).usingColorSpace(.sRGB) ?? .white
        return Rgb(r: Float(n.redComponent), g: Float(n.greenComponent), b: Float(n.blueComponent))
    }

    func color(_ c: Rgb) -> Color {
        Color(.sRGB, red: Double(c.r), green: Double(c.g), blue: Double(c.b))
    }
}

extension OutputCodec {
    /// Bits per pixel per frame, for size estimates. ProRes measured: 924 MB for 4 s of 4K60.
    var bitsPerPixel: Double {
        switch self {
        case .hevc: 0.08
        case .h264: 0.14
        case .prores4444: 3.7
        }
    }
}
