import AppKit
import AVFoundation
import Carbon.HIToolbox
import os
import ScreenCaptureKit

private let recordLog = Logger(subsystem: "com.sambulosenda.orbito", category: "recording")

/// A window on this Mac whose contents can be recorded: an app's, or a website in a browser.
public struct MacWindow: Identifiable, Equatable, Sendable {
    public let id: CGWindowID
    public let appName: String
    public let title: String
    /// Set when this is a whole display, not a window: its id (then `id` is 0).
    public var display: CGDirectDisplayID?

    public init(id: CGWindowID, appName: String, title: String, display: CGDirectDisplayID? = nil) {
        self.id = id
        self.appName = appName
        self.title = title
        self.display = display
    }

    /// A whole display, named as the system names it ("Built-in Retina Display").
    public static func display(_ id: CGDirectDisplayID, name: String) -> MacWindow {
        MacWindow(id: 0, appName: name, title: "", display: id)
    }

    /// "Safari — Apple", or the app's name when the window has no title of its own.
    public var name: String { title.isEmpty || title == appName ? appName : "\(appName) — \(title)" }
}

public enum MacWindowRecorder {
    /// Whether Bezelcut may record the screen. Asks nothing.
    public static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Asks to record the screen: the system's question the first time, nothing after that (the
    /// answer is then changed in System Settings). True if allowed now; a newly given permission
    /// usually counts only after Bezelcut is reopened.
    @discardableResult
    public static func requestAccess() -> Bool { CGRequestScreenCaptureAccess() }

    /// The windows open on screen that are worth recording: other apps' ordinary windows, not
    /// Bezelcut's own, nor menus, panels or the Dock. Empty when recording isn't allowed.
    public static func windows() async -> [MacWindow] {
        guard allowed,
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return [] }
        let me = Bundle.main.bundleIdentifier
        let found = content.windows
            .filter { w in
                guard let app = w.owningApplication, app.bundleIdentifier != me, !app.applicationName.isEmpty else { return false }
                return w.windowLayer == 0 && w.isOnScreen && w.frame.width >= 200 && w.frame.height >= 150
            }
            .map { (MacWindow(id: $0.windowID, appName: $0.owningApplication?.applicationName ?? "", title: $0.title ?? ""),
                    $0.frame.width * $0.frame.height) }
        return listed(found).sorted { ($0.appName, $0.title) < ($1.appName, $1.title) }
    }

    /// The windows a person would tell apart: an app's untitled windows are left out when it has
    /// a titled one (they're its helpers and backdrops), and of several untitled ones only the
    /// largest is kept.
    static func listed(_ windows: [(window: MacWindow, area: CGFloat)]) -> [MacWindow] {
        Dictionary(grouping: windows, by: \.window.appName).values.flatMap { app -> [MacWindow] in
            let titled = app.filter { !$0.window.title.isEmpty }
            if !titled.isEmpty { return titled.map(\.window) }
            return app.max { $0.area < $1.area }.map { [$0.window] } ?? []
        }
    }
}

/// A recording of one window in progress, written to a movie as it goes, with every click and
/// drag inside the window noted (they become the recording's taps, for ripples and zooms) and the
/// pointer's path recorded beside it: the movie leaves the system's pointer out, and Bezelcut draws
/// its own along the path (smoothed, larger, fading when still). The window is recorded on its
/// own: what covers it isn't, and it can move.
public final class MacWindowRecording: NSObject, ScreenRecording, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    public let window: MacWindow
    public let url: URL
    public var deviceName: String { window.appName }

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "com.sambulosenda.orbito.window-recording")
    private let lock = NSLock()
    /// The first frame's time on the host clock (which `NSEvent.timestamp` also counts in).
    private var first: CMTime?
    private var last: CMTime?
    private var finished = false
    private var streamError: Error?
    private var started: CheckedContinuation<Void, Error>?
    /// Clicks and drags inside the window: seconds from the first frame, 0..1 of the window.
    private var points: [(t: Double, x: Float, y: Float, phase: String)] = []
    private var pressInside = false
    @MainActor private var monitor: Any?
    /// The pointer's tip, about 60 times a second while it moves (and now and then while it
    /// doesn't): seconds from the first frame, 0..1 of the window (beyond, outside it).
    private var pointer: [(t: Double, x: Float, y: Float)] = []
    /// How far the fingers have scrolled so far, right and down, in the window's widths and heights.
    private var scroll: [(t: Double, x: Float, y: Float)] = []
    @MainActor private var scrollMonitor: Any?
    /// The window's height in points, for the pointer's size.
    private var windowHeight: CGFloat = 0
    @MainActor private var pointerTimer: Timer?
    /// Shortcuts pressed in the recorded app, and about when something was typed (Keystrokes: never what), as each is on.
    private var keys: [Keystroke] = []
    @MainActor private var keyMonitor: Any?
    /// The recorded window's app, which keys count in only while it's in front.
    private var ownerPID: pid_t?

    /// Whether shortcuts are recorded (Mac › Record › Show Keyboard Shortcuts); they also need
    /// Bezelcut to be allowed to use Accessibility, which seeing keys pressed in another app takes.
    public static var recordsShortcuts: Bool {
        get { UserDefaults.standard.bool(forKey: "recordKeyboardShortcuts") }
        set { UserDefaults.standard.set(newValue, forKey: "recordKeyboardShortcuts") }
    }

    /// Whether it's noted that something was typed (Mac › Record › Let Hands Type Along); a choice
    /// of its own, off until made.
    public static var recordsTyping: Bool { UserDefaults.standard.bool(forKey: "recordTypingTimes") }

    @MainActor private var bounds: (rect: CGRect, top: CGFloat, at: Double)?

    private init(window: MacWindow, url: URL, writer: AVAssetWriter, input: AVAssetWriterInput) {
        self.window = window
        self.url = url
        self.writer = writer
        self.input = input
    }

    /// Starts recording `window` to `url` (a .mov), brings its app to the front, and returns
    /// once the first frame is written.
    ///
    /// A display (`window.display`) is recorded whole, less `excluding` (Bezelcut's own overlay
    /// windows) and, with `hideDesktopIcons`, the icons on the desktop: they're left out of the
    /// movie only, the desktop itself is never touched.
    public static func start(_ window: MacWindow, to url: URL, excluding: [CGWindowID] = [],
                             hideDesktopIcons: Bool = false) async throws -> MacWindowRecording {
        guard MacWindowRecorder.allowed else {
            throw SimulatorError.failed("Bezelcut isn't allowed to record the screen. Turn it on under Screen & System Audio Recording in System Settings › Privacy & Security, then quit and reopen Bezelcut.")
        }
        let content = try await SCShareableContent.excludingDesktopWindows(window.display == nil, onScreenWindowsOnly: false)
        let filter: SCContentFilter
        var owner: SCRunningApplication?
        if let displayID = window.display {
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                throw SimulatorError.failed("“\(window.name)” isn't connected any more.")
            }
            let iconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
            let left = content.windows.filter { w in
                excluding.contains(w.windowID)
                    || (hideDesktopIcons && w.owningApplication?.bundleIdentifier == "com.apple.finder" && w.windowLayer == iconLevel)
            }
            filter = SCContentFilter(display: display, excludingWindows: left)
            recordLog.info("display \(displayID): \(left.count) windows left out, desktop icons \(hideDesktopIcons ? "hidden" : "shown", privacy: .public)")
        } else {
            guard let scWindow = content.windows.first(where: { $0.windowID == window.id }) else {
                throw SimulatorError.failed("“\(window.name)” isn't open any more.")
            }
            filter = SCContentFilter(desktopIndependentWindow: scWindow)
            owner = scWindow.owningApplication
        }
        let scale = CGFloat(filter.pointPixelScale)
        // Even sizes, as encoders want; at most 5K wide.
        let fit = min(1, 5120 / max(1, filter.contentRect.width * scale))
        let width = max(2, Int((filter.contentRect.width * scale * fit / 2).rounded()) * 2)
        let height = max(2, Int((filter.contentRect.height * scale * fit / 2).rounded()) * 2)

        let config = SCStreamConfiguration()
        config.width = width
        config.height = height
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        // Bezelcut draws the pointer itself, along the path recorded below.
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.queueDepth = 6

        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        // H.264: it opens everywhere, and App Store previews need it. Screen text needs a generous
        // rate to stay sharp; a still screen costs almost nothing whatever the rate.
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: max(8_000_000, Int(Double(width * height) * 60 * 0.08)),
                AVVideoExpectedSourceFrameRateKey: 60,
                AVVideoMaxKeyFrameIntervalKey: 120,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { throw SimulatorError.failed("“\(window.name)” couldn't be recorded at \(width)×\(height).") }
        writer.add(input)

        let recording = MacWindowRecording(window: window, url: url, writer: writer, input: input)
        let stream = SCStream(filter: filter, configuration: config, delegate: recording)
        try stream.addStreamOutput(recording, type: .screen, sampleHandlerQueue: recording.queue)
        recording.stream = stream
        // The app is named; the window's title (a document, an email subject) stays out of the log.
        recordLog.info("window \(window.id) of \(window.appName, privacy: .public) \(window.title, privacy: .private): \(width)×\(height) at scale \(scale)")
        do {
            try await stream.startCapture()
            try await recording.firstFrame()
        } catch {
            recording.cancel()
            throw error
        }
        recording.ownerPID = owner?.processID
        await recording.watchClicks()
        if let pid = owner?.processID {
            await MainActor.run { _ = NSRunningApplication(processIdentifier: pid)?.activate() }
        }
        return recording
    }

    /// Waits for the first frame; a window that shows nothing (minimized, on another Space) never sends one.
    private func firstFrame() async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            let done = lock.withLock { () -> Bool in
                if first != nil { return true }
                started = c
                return false
            }
            if done { c.resume() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { [weak self] in
                self?.resumeStarted(SimulatorError.failed("“\(self?.window.name ?? "The window")” didn't show anything to record. Make sure it's on screen and not minimized, then try again."))
            }
        }
    }

    private func resumeStarted(_ error: Error?) {
        let c = lock.withLock { () -> CheckedContinuation<Void, Error>? in defer { started = nil }; return started }
        if let error { c?.resume(throwing: error) } else { c?.resume() }
    }

    // MARK: Frames

    public func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
        let time = sampleBuffer.presentationTimeStamp
        let isFirst = lock.withLock { () -> Bool? in
            guard !finished else { return nil }
            if first == nil { first = time; return true }
            return false
        }
        guard let isFirst else { return }
        if isFirst {
            guard writer.startWriting() else {
                resumeStarted(writer.error ?? SimulatorError.failed("The recording couldn't be written."))
                return
            }
            writer.startSession(atSourceTime: time)
            resumeStarted(nil)
        }
        if input.isReadyForMoreMediaData, input.append(sampleBuffer) {
            lock.withLock { last = time }
        }
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        // The window was closed, or recording was turned off in System Settings: what's
        // recorded so far is kept, and stopping finishes it.
        recordLog.error("stream stopped: \(error.localizedDescription, privacy: .public)")
        lock.withLock { streamError = error }
        resumeStarted(error)
    }

    // MARK: Clicks

    @MainActor private func watchClicks() {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            self?.note(event)
        }
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
            self?.noteScroll(event)
        }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.samplePointer() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pointerTimer = timer
        if Self.recordsShortcuts || Self.recordsTyping, AXIsProcessTrusted() {
            keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
                self?.noteKey(event)
            }
        }
    }

    /// Notes a shortcut pressed in the recorded app (a key held down counts once).
    @MainActor private func noteKey(_ event: NSEvent) {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // (a password field has secure input on)
        guard !event.isARepeat, !IsSecureEventInputEnabled(), let start = lock.withLock({ first }),
              window.display == nil ? front == ownerPID : front != ProcessInfo.processInfo.processIdentifier else { return }
        let flags = event.modifierFlags
        let shown = Keystrokes.shortcut(characters: event.charactersIgnoringModifiers, keyCode: event.keyCode,
                                        command: flags.contains(.command), control: flags.contains(.control),
                                        option: flags.contains(.option), shift: flags.contains(.shift))
        let t = event.timestamp - start.seconds
        guard t >= 0 else { return }
        lock.withLock {
            if let shown {
                if Self.recordsShortcuts { keys.append(Keystroke(t: t, keys: shown)) }
            } else if Self.recordsTyping {
                Keystrokes.noteTyping(at: t, in: &keys)
            }
        }
    }

    public var recordedKeys: [Keystroke] { lock.withLock { keys } }

    /// Where the window is (it may have moved), in the top-left-origin points the pointer is
    /// measured in, and the main screen's top; looked up at most every quarter second.
    @MainActor private func windowBounds(now: Double) -> (rect: CGRect, top: CGFloat)? {
        if let b = bounds, now - b.at < 0.25 { return (b.rect, b.top) }
        guard let rect = currentRect(), let top = NSScreen.screens.first?.frame.maxY else { return nil }
        bounds = (rect, top, now)
        return (rect, top)
    }

    /// The window's frame now, or the display's, in global top-left-origin points.
    @MainActor private func currentRect() -> CGRect? {
        if let display = window.display {
            let rect = CGDisplayBounds(display)
            return rect.width > 0 ? rect : nil
        }
        guard let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], window.id) as? [[String: Any]])?.first,
              let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: boundsDict), rect.width > 0, rect.height > 0 else { return nil }
        return rect
    }

    /// Notes where the pointer is, when it has moved (or a quarter second has passed).
    @MainActor private func samplePointer() {
        guard let start = lock.withLock({ first }) else { return }
        let now = CMClockGetTime(CMClockGetHostTimeClock()).seconds
        guard let (rect, top) = windowBounds(now: now) else { return }
        let p = NSEvent.mouseLocation
        let x = Float((p.x - rect.minX) / rect.width), y = Float((top - p.y - rect.minY) / rect.height)
        let t = now - start.seconds
        guard t >= 0 else { return }
        lock.withLock {
            windowHeight = rect.height
            if let last = pointer.last, abs(last.x - x) < 0.0005, abs(last.y - y) < 0.0005, t - last.t < 0.25 { return }
            pointer.append((t, x, y))
        }
    }

    /// Notes a scroll over the window, while the fingers make it (a page runs on by itself after).
    @MainActor private func noteScroll(_ event: NSEvent) {
        guard event.momentumPhase.isEmpty, let start = lock.withLock({ first }) else { return }
        let t = event.timestamp - start.seconds
        guard t >= 0, let (rect, top) = windowBounds(now: event.timestamp) else { return }
        let p = NSEvent.mouseLocation
        guard rect.contains(CGPoint(x: p.x, y: top - p.y)) else { return }
        // A wheel counts in lines. With natural scrolling the page goes the way the fingers do.
        let by = (event.hasPreciseScrollingDeltas ? 1 : 10) * (event.isDirectionInvertedFromDevice ? 1 : -1) as CGFloat
        let dx = Float(event.scrollingDeltaX * by / rect.width), dy = Float(event.scrollingDeltaY * by / rect.height)
        lock.withLock { Self.addScroll(&scroll, t: t, dx: dx, dy: dy) }
    }

    /// Adds to what is scrolled so far, about a point a frame, with one where each scroll starts.
    static func addScroll(_ scroll: inout [(t: Double, x: Float, y: Float)], t: Double, dx: Float, dy: Float) {
        guard dx != 0 || dy != 0 else { return }
        let (x, y) = scroll.last.map { ($0.x, $0.y) } ?? (0, 0)
        if let last = scroll.last, t - last.t < 1.0 / 60, scroll.count > 1 {
            scroll[scroll.count - 1] = (last.t, x + dx, y + dy)
            return
        }
        if scroll.last.map({ t - $0.t > 0.1 }) ?? true { scroll.append((max(0, t - 1.0 / 60), x, y)) }
        scroll.append((t, x + dx, y + dy))
    }

    @MainActor private func note(_ event: NSEvent) {
        guard let start = lock.withLock({ first }) else { return }
        // Where the window is now (it may have moved), in the same top-left-origin points as the pointer.
        guard let bounds = currentRect(), let top = NSScreen.screens.first?.frame.maxY else { return }
        let p = NSEvent.mouseLocation
        let x = (p.x - bounds.minX) / bounds.width, y = (top - p.y - bounds.minY) / bounds.height
        let inside = (0...1).contains(x) && (0...1).contains(y)
        let t = event.timestamp - start.seconds
        guard t >= 0 else { return }
        let phase: String
        switch event.type {
        case .leftMouseDown:
            pressInside = inside
            guard inside else { return }
            phase = "began"
        case .leftMouseDragged:
            guard pressInside else { return }
            phase = "moved"
        default:
            guard pressInside else { return }
            pressInside = false
            phase = "ended"
        }
        let point = (t, Float(min(max(x, 0), 1)), Float(min(max(y, 0), 1)), phase)
        lock.withLock { points.append(point) }
    }

    /// The clicks and drags made inside the window while it was recorded, as taps, and the
    /// pointer's path.
    public var recordedTouches: TouchSet? {
        var set = Self.touches(lock.withLock { self.points })
        let (path, height, scroll) = lock.withLock { (self.pointer, self.windowHeight, self.scroll) }
        if !path.isEmpty, height > 0 {
            set.pointer = PointerPath(path: TouchTrack(points: path.map { TouchPoint(t: Float($0.t), x: $0.x, y: $0.y) }),
                                      height: Float(Self.pointerHeight / height),
                                      scroll: scroll.isEmpty ? nil : TouchTrack(points: scroll.map { TouchPoint(t: Float($0.t), x: $0.x, y: $0.y) }))
        }
        return set
    }

    /// The system's arrow pointer from its tip to the end of its tail, in points.
    static let pointerHeight: CGFloat = 21

    /// Pointer events (seconds, 0..1 of the window, began, moved or ended) as taps and drags.
    static func touches(_ points: [(t: Double, x: Float, y: Float, phase: String)]) -> TouchSet {
        var tracks: [TouchTrack] = []
        var open: [TouchPoint] = []
        for p in points {
            let point = TouchPoint(t: Float(p.t), x: p.x, y: p.y)
            switch p.phase {
            case "began":
                if !open.isEmpty { tracks.append(TouchTrack(points: open)) }
                open = [point]
            case "moved":
                // A drag sends a point every few milliseconds: keep about one a frame.
                if let prev = open.last, point.t - prev.t < 1.0 / 60 { continue }
                open.append(point)
            default:
                open.append(point)
                tracks.append(TouchTrack(points: open))
                open = []
            }
        }
        if !open.isEmpty { tracks.append(TouchTrack(points: open)) }
        return TouchSet(tracks: tracks, indicatorRadius: 0, source: .imported)
    }

    // MARK: Stopping

    public func stop() async throws -> URL {
        await MainActor.run { stopWatching() }
        try? await stream?.stopCapture()
        stream = nil
        // The host clock's now: a screen that stayed still at the end is kept until the stop.
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        let (first, last, error) = queue.sync { lock.withLock { () -> (CMTime?, CMTime?, Error?) in
            finished = true
            return (self.first, self.last, streamError)
        } }
        guard let first, let last, writer.status == .writing else {
            cancel()
            throw SimulatorError.failed(error.map { "“\(window.name)” wasn't recorded: \($0.localizedDescription)" }
                                        ?? "Nothing was recorded. Was “\(window.name)” closed or minimized?")
        }
        // Up to now, unless the clocks disagree (then a frame past the last).
        let held = now - last
        let end = held.seconds > 0 && held.seconds < 3600 ? now : last + CMTime(value: 1, timescale: 60)
        input.markAsFinished()
        writer.endSession(atSourceTime: max(end, first + CMTime(value: 1, timescale: 60)))
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw SimulatorError.failed("“\(window.name)” wasn't recorded: \(writer.error?.localizedDescription ?? "the movie couldn't be finished").")
        }
        recordLog.info("finished \(self.url.lastPathComponent, privacy: .public): \((end - first).seconds) s, \(self.points.count) click events, \(self.pointer.count) pointer samples, \(self.scroll.count) scroll samples")
        return url
    }

    @MainActor private func stopWatching() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
        pointerTimer?.invalidate()
        pointerTimer = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    public func cancel() {
        Task { @MainActor in self.stopWatching() }
        let stream = stream
        self.stream = nil
        Task { try? await stream?.stopCapture() }
        lock.withLock { finished = true }
        if writer.status == .writing { writer.cancelWriting() }
        try? FileManager.default.removeItem(at: url)
    }
}
