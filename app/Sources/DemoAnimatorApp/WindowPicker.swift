import AnimatorKit
import AppKit
import os
import SwiftUI

private let pickerLog = Logger(subsystem: "com.sambulosenda.orbito", category: "recording")

/// Picks what to record by pointing at it: viewfinder brackets snap to the window under the
/// pointer, with a tag naming it and its size in pixels; Space switches to the whole display, D
/// hides the desktop icons from a display's movie, Esc gives up. One click counts down as the
/// brackets close in on it (a click or Esc then calls it off), then they turn red and stay round
/// it while it records. Nothing is dimmed, and the brackets are never in the movie.
@MainActor
final class WindowPicker {
    private static var current: WindowPicker?

    /// What was recorded last, for Record Again.
    private(set) static var last: MacWindow?

    /// Shows the picker over every screen, for `model` to record what's picked.
    static func present(for model: AppModel) {
        guard current == nil, model.screenRecording == nil, !model.startingRecording else { return }
        let picker = WindowPicker(model: model)
        current = picker
        picker.show()
    }

    /// Records the last window (or display) again: straight to the countdown, no picking. When
    /// that window has closed, the picker opens instead.
    static func recordAgain(for model: AppModel) {
        guard current == nil, model.screenRecording == nil, !model.startingRecording else { return }
        let picker = WindowPicker(model: model)
        current = picker
        picker.show()
        if let again = picker.target(for: last) {
            picker.state.target = again
            picker.startCountdown()
        }
    }

    /// Where `window` is now, if it's still open.
    private func target(for window: MacWindow?) -> Target? {
        guard let window else { return nil }
        if let id = window.display {
            guard let screen = NSScreen.screens.first(where: { $0.displayID == id }) else { return nil }
            let rect = CGDisplayBounds(id)
            return Target(rect: rect, name: screen.localizedName, pid: nil, pixels: Self.pixels(rect.size, on: screen), window: window)
        }
        guard let hit = windows.first(where: { $0.id == window.id }) else { return nil }
        let on = NSScreen.screens.first { Self.topLeftRect(of: $0).contains(CGPoint(x: hit.frame.midX, y: hit.frame.midY)) }
        return Target(rect: hit.frame, name: hit.owner, pid: hit.pid, pixels: Self.pixels(hit.frame.size, on: on), window: window)
    }

    private weak var model: AppModel?
    private let state = PickerState()
    private var panels: [PickerPanel] = []
    /// On-screen windows, front to back: (id, owner pid, owner, frame in top-left points).
    private var windows: [(id: CGWindowID, pid: pid_t, owner: String, frame: CGRect)] = []
    private var listed = Date()
    private var monitor: Any?
    private var ticker: Timer?
    private var countdown: Timer?
    private var picked: MacWindow?
    private var recordingBegan = false
    /// Bezelcut's own windows, put away while picking and recording so they never cover what's
    /// picked or end up in a screen's movie; back when the picker goes.
    private var hidden: [NSWindow] = []
    /// The REC chip with its Stop button, beside what's recorded: a panel of its own, as the
    /// overlay lets clicks through while recording.
    private var chip: NSPanel?

    private init(model: AppModel) { self.model = model }

    private func show() {
        hidden = NSApp.windows.filter { $0.isVisible && $0.level == .normal && !($0 is PickerPanel) }
        hidden.forEach { $0.orderOut(nil) }
        windows = Self.onScreenWindows()
        for screen in NSScreen.screens {
            let panel = PickerPanel(screen: screen)
            panel.contentView = NSHostingView(rootView: PickerOverlay(state: state, screenRect: Self.topLeftRect(of: screen)))
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        NSApp.activate(ignoringOtherApps: true)
        panels.first { $0.screen == NSScreen.main }?.makeKey()
        NSCursor.crosshair.push()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event) ? nil : event
        }
        let ticker = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in
            MainActor.assumeIsolated { WindowPicker.current?.tick() }
        }
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker
        tick()
        pickerLog.info("picker shown: \(self.windows.count) windows, \(self.panels.count) screens")
    }

    private func dismiss() {
        ticker?.invalidate()
        countdown?.invalidate()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if state.phase != .recording { NSCursor.pop() }
        panels.forEach { $0.orderOut(nil) }
        panels = []
        chip?.orderOut(nil)
        chip = nil
        for window in hidden where !window.isVisible { window.orderFront(nil) }
        hidden = []
        Self.current = nil
    }

    // MARK: Events

    /// True when the event was the picker's.
    private func handle(_ event: NSEvent) -> Bool {
        switch event.type {
        case .keyDown:
            switch event.keyCode {
            case 53: // Esc
                pickerLog.info("picker cancelled in \(String(describing: self.state.phase), privacy: .public)")
                dismiss()
            case 36 where state.phase == .picking, 76 where state.phase == .picking: // Return, Enter: what's under the pointer
                click()
            case 49 where state.phase == .picking: // Space
                state.wholeDisplay.toggle()
                tick()
            case 2 where state.phase == .picking: // D
                state.hideDesktopIcons.toggle()
            default: break
            }
            return true
        case .leftMouseDown:
            if state.phase == .picking {
                click()
            } else if state.phase.isCountdown {
                // A click while it counts down calls it off: back to pointing.
                pickerLog.info("countdown called off")
                countdown?.invalidate()
                countdown = nil
                state.phase = .picking
                tick()
            }
            return true
        case .rightMouseDown:
            if state.phase != .recording { dismiss() }
            return true
        default:
            return false
        }
    }

    // MARK: Hover

    private func tick() {
        switch state.phase {
        case .picking:
            // Windows move and come forward while the picker is up: look again now and then.
            if Date().timeIntervalSince(listed) > 0.4 {
                windows = Self.onScreenWindows()
                listed = Date()
            }
            set(hitTarget())
        case .countdown: break
        case .recording: follow()
        }
    }

    /// The window (or display) under the pointer.
    private func hitTarget() -> Target? {
        let p = NSEvent.mouseLocation
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let point = CGPoint(x: p.x, y: top - p.y)
        let screen = NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main
        state.pointerScreen = screen.map(Self.topLeftRect(of:))
        if state.wholeDisplay, let screen, let id = screen.displayID {
            let rect = CGDisplayBounds(id)
            return Target(rect: rect, name: screen.localizedName, pid: nil, pixels: Self.pixels(rect.size, on: screen),
                          window: .display(id, name: screen.localizedName))
        }
        // The topmost window under the pointer; Bezelcut's own hide what's beneath them.
        guard let hit = windows.first(where: { $0.frame.contains(point) }), hit.pid != ProcessInfo.processInfo.processIdentifier else {
            return nil
        }
        let on = NSScreen.screens.first { Self.topLeftRect(of: $0).contains(CGPoint(x: hit.frame.midX, y: hit.frame.midY)) } ?? screen
        return Target(rect: hit.frame, name: hit.owner, pid: hit.pid, pixels: Self.pixels(hit.frame.size, on: on),
                      window: MacWindow(id: hit.id, appName: hit.owner, title: ""))
    }

    private func set(_ target: Target?) {
        guard state.target?.window != target?.window || state.target?.rect != target?.rect else { return }
        if state.target?.window != target?.window { pickerLog.info("hover \(target?.name ?? "nothing", privacy: .public)") }
        state.target = target
    }

    // MARK: Countdown and recording

    /// A click records what's under the pointer, after the countdown; on the hint bar it works
    /// its switches.
    private func click() {
        let p = NSEvent.mouseLocation
        let point = CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y)
        if let area = state.hitAreas.first(where: { $0.value.contains(point) })?.key {
            switch area {
            case "window": state.wholeDisplay = false
            case "screen": state.wholeDisplay = true
            case "icons": state.hideDesktopIcons.toggle()
            default: break
            }
            tick()
            return
        }
        if state.hintsRect?.contains(point) == true { return }
        guard let hit = hitTarget() else { return }
        state.target = hit
        startCountdown()
    }

    private func startCountdown() {
        guard let target = state.target else { return }
        picked = target.window
        pickerLog.info("picked \(target.window.display == nil ? "window" : "display", privacy: .public) of \(target.name, privacy: .public)")
        state.phase = .countdown(2)
        NSSound(named: "Tink")?.play()
        let timer = Timer(timeInterval: 1.0, repeats: true) { _ in
            MainActor.assumeIsolated { WindowPicker.current?.count() }
        }
        RunLoop.main.add(timer, forMode: .common)
        countdown = timer
    }

    private func count() {
        guard case .countdown(let n) = state.phase else { return }
        if n > 1 {
            state.phase = .countdown(n - 1)
            NSSound(named: "Tink")?.play()
            return
        }
        countdown?.invalidate()
        countdown = nil
        NSCursor.pop()
        state.phase = .recording
        panels.forEach { $0.ignoresMouseEvents = true }
        guard let model, let picked else { dismiss(); return }
        Self.last = picked
        // Esc still stops it until the recording's own controls (menu bar, ⌘⇧2) take over.
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panels.forEach { $0.resignKey() }
        let chip = Self.makeChip(state: state) { [weak self] in self?.stopFromChip() }
        self.chip = chip
        let ids = (panels + [chip]).map { CGWindowID($0.windowNumber) }
        model.recordPicked(picked, excluding: ids, hideDesktopIcons: state.hideDesktopIcons)
    }

    /// While it records, the red brackets follow the window (it can move) and go when it stops.
    private func follow() {
        guard let model else { dismiss(); return }
        if model.screenRecording != nil, !recordingBegan {
            recordingBegan = true
            state.recordingSince = model.recordingStarted ?? Date()
            NSSound(named: "Pop")?.play()
            pickerLog.info("recording frame live")
        }
        if (recordingBegan || !model.startingRecording) && model.screenRecording == nil {
            dismiss()
            return
        }
        placeChip()
        guard let picked, picked.display == nil, var target = state.target,
              let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], picked.id) as? [[String: Any]])?.first,
              let dict = info[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: dict), rect != target.rect else { return }
        target.rect = rect
        state.target = target
    }

    /// The chip just above the window's top-left corner (inside it when there's no room), or
    /// top-centre of a recorded screen.
    private func placeChip() {
        guard let chip, let target = state.target, let content = chip.contentView else { return }
        let size = content.fittingSize
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let rect = target.rect
        let screen = NSScreen.screens.first { Self.topLeftRect(of: $0).intersects(rect) }.map(Self.topLeftRect(of:)) ?? rect
        var center: CGPoint
        if target.window.display != nil {
            center = CGPoint(x: rect.midX, y: rect.minY + 44)
        } else {
            let above = rect.minY - size.height / 2 - 8
            center = CGPoint(x: rect.minX + size.width / 2, y: above - size.height / 2 > screen.minY + 30 ? above : rect.minY + size.height / 2 + 10)
        }
        center.x = min(max(center.x, screen.minX + size.width / 2 + 8), screen.maxX - size.width / 2 - 8)
        let frame = NSRect(x: center.x - size.width / 2, y: top - center.y - size.height / 2, width: size.width, height: size.height)
        if chip.frame != frame { chip.setFrame(frame, display: true) }
        if !chip.isVisible { chip.orderFrontRegardless() }
    }

    /// Stop on the chip: stops, and brings Bezelcut back with the take open.
    private func stopFromChip() {
        guard let model else { return }
        pickerLog.info("stop from chip")
        for window in hidden where !window.isVisible { window.orderFront(nil) }
        hidden = []
        NSApp.activate(ignoringOtherApps: true)
        model.window?.makeKeyAndOrderFront(nil)
        model.stopRecording()
    }

    private static func makeChip(state: PickerState, stop: @escaping () -> Void) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 36),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.sharingType = .none
        panel.contentView = FirstClickHostingView(rootView: RecChip(state: state, stop: stop))
        return panel
    }

    // MARK: Geometry

    /// The windows a person could point at, front to back.
    private static func onScreenWindows() -> [(id: CGWindowID, pid: pid_t, owner: String, frame: CGRect)] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: dict),
                  frame.width >= 200, frame.height >= 150 else { return nil }
            let owner = info[kCGWindowOwnerName as String] as? String ?? ""
            return (id, pid, owner, frame)
        }
    }

    /// A screen's frame in global top-left-origin points, as window bounds are given.
    static func topLeftRect(of screen: NSScreen) -> CGRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: screen.frame.minX, y: top - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
    }

    /// "1512×982": a size in points as the pixels it records at on `screen`.
    private static func pixels(_ size: CGSize, on screen: NSScreen?) -> String {
        let scale = screen?.backingScaleFactor ?? 2
        return "\(Int((size.width * scale).rounded()))×\(Int((size.height * scale).rounded()))"
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }
}

/// A borderless, see-through panel over a whole screen, above everything, on every Space.
private final class PickerPanel: NSPanel {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        sharingType = .none
        // Said outright: left unset, a see-through window lets clicks fall through to what's below.
        ignoresMouseEvents = false
    }

    override var canBecomeKey: Bool { true }
}

// MARK: State

struct Target: Equatable {
    /// Global top-left-origin points.
    var rect: CGRect
    var name: String
    var pid: pid_t?
    var pixels: String
    var window: MacWindow
}

@MainActor @Observable
final class PickerState {
    enum Phase: Equatable {
        case picking, countdown(Int), recording
        var isCountdown: Bool { if case .countdown = self { true } else { false } }
    }

    var target: Target?
    var phase: Phase = .picking
    var wholeDisplay = false
    /// Kept out of a display's movie (D in the picker); remembered.
    var hideDesktopIcons = UserDefaults.standard.bool(forKey: "recordHideDesktopIcons") {
        didSet { UserDefaults.standard.set(hideDesktopIcons, forKey: "recordHideDesktopIcons") }
    }
    /// The screen the pointer is on, for the hints.
    var pointerScreen: CGRect?
    /// When the movie's first frame came: the chip turns from Starting… to a running timer.
    var recordingSince: Date?
    /// The hint bar and its switches, in global top-left points, for clicks to find.
    var hintsRect: CGRect?
    var hitAreas: [String: CGRect] = [:]
}

// MARK: Drawing

/// One screen's share of the picker: the brackets and tag where they fall on it, and the hints
/// on the screen the pointer is on.
private struct PickerOverlay: View {
    let state: PickerState
    /// This screen, in global top-left-origin points.
    let screenRect: CGRect

    static let blue = Color(red: 0x2B / 255, green: 0x36 / 255, blue: 0xF0 / 255)

    var body: some View {
        ZStack {
            // Not quite clear: the window server sends clicks on fully clear pixels to the window beneath.
            Color.black.opacity(state.phase != .recording ? 0.004 : 0)
            if let target = state.target, target.rect.intersects(screenRect) {
                let local = target.rect.offsetBy(dx: -screenRect.minX, dy: -screenRect.minY)
                let outset = outset(for: target)
                let frame = local.insetBy(dx: -outset, dy: -outset)
                if state.phase == .recording {
                    let edge = target.window.display == nil ? local.insetBy(dx: -3, dy: -3) : local.insetBy(dx: 2, dy: 2)
                    Rectangle()
                        .strokeBorder(Color.red, lineWidth: 2.5)
                        .frame(width: edge.width, height: edge.height)
                        .position(x: edge.midX, y: edge.midY)
                    if state.recordingSince != nil {
                        FlashOnce()
                            .frame(width: local.width, height: local.height)
                            .position(x: local.midX, y: local.midY)
                    }
                }
                Brackets(arm: min(40, frame.width / 5, frame.height / 5))
                    .stroke(tint, style: StrokeStyle(lineWidth: state.phase == .picking ? 4 : 6, lineCap: .round, lineJoin: .round))
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                if case .countdown(let n) = state.phase {
                    Text("\(n)")
                        .font(.system(size: 84, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .frame(width: 150, height: 150)
                        .floatingGlass(in: Circle())
                        .materialEdge(Circle())
                        .position(visibleCenter(of: local))
                }
                if state.phase == .picking {
                    Rectangle().fill(Self.blue.opacity(0.06))
                        .frame(width: local.width, height: local.height)
                        .position(x: local.midX, y: local.midY)
                        .allowsHitTesting(false)
                }
                if state.phase != .recording {
                    tag(for: target)
                        .position(tagPoint(below: local, display: target.window.display != nil))
                }
            }
            if state.phase == .picking, state.pointerScreen == screenRect {
                hints.position(x: screenRect.width / 2, y: screenRect.height - 70)
            }
        }
        .frame(width: screenRect.width, height: screenRect.height)
        .animation(.spring(response: 0.26, dampingFraction: 0.82), value: state.target?.rect)
        .animation(.spring(response: 0.42, dampingFraction: 0.7), value: state.phase)
        .animation(.easeOut(duration: 0.15), value: state.wholeDisplay)
    }

    private var tint: Color { state.phase == .recording ? .red : Self.blue }

    /// How far outside the window the brackets stand: they close in as the count runs down.
    private func outset(for target: Target) -> CGFloat {
        let base: CGFloat = target.window.display == nil ? 8 : -14
        switch state.phase {
        case .picking: return base
        case .countdown(let n): return base + CGFloat(n) * 16
        case .recording: return base
        }
    }

    @ViewBuilder
    private func tag(for target: Target) -> some View {
        HStack(spacing: 8) {
            if state.phase.isCountdown {
                Circle().fill(.red).frame(width: 8, height: 8)
                Text("Recording \(target.name) · click or esc to cancel").font(.system(size: 13, weight: .semibold))
            } else {
                if let pid = target.pid, let icon = NSRunningApplication(processIdentifier: pid)?.icon {
                    Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                } else {
                    Image(systemName: "display").font(.system(size: 14, weight: .medium))
                }
                Text(target.name).font(.system(size: 13, weight: .semibold))
                Text(target.pixels)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .floatingGlass(in: Capsule())
        .materialEdge(Capsule())
        .fixedSize()
    }

    /// Under the window, or inside its bottom edge when there's no room below; mid-screen for a display.
    private func tagPoint(below rect: CGRect, display: Bool) -> CGPoint {
        if display { return CGPoint(x: rect.midX, y: rect.midY) }
        let below = rect.maxY + 34 + (state.phase.isCountdown ? 48 : 0)
        // Under the window if there's room, else inside its bottom edge, never off the screen (nor
        // under the hints along the bottom).
        let y = below < screenRect.height - 120 ? below : min(rect.maxY - 30, screenRect.height - 130)
        return CGPoint(x: min(max(rect.midX, 220), screenRect.width - 220), y: max(y, 40))
    }

    /// The middle of the part of `rect` on this screen.
    private func visibleCenter(of rect: CGRect) -> CGPoint {
        let seen = rect.intersection(CGRect(origin: .zero, size: screenRect.size))
        return seen.isNull ? CGPoint(x: rect.midX, y: rect.midY) : CGPoint(x: seen.midX, y: seen.midY)
    }

    private var hints: some View {
        HStack(spacing: 14) {
            HStack(spacing: 2) {
                segment("Window", "macwindow", on: !state.wholeDisplay, area: "window")
                segment("Screen", "display", on: state.wholeDisplay, area: "screen")
            }
            .padding(3)
            .background(.primary.opacity(0.08), in: Capsule())
            Text(state.wholeDisplay ? "Click to record this screen" : "Click a window to record it")
                .font(.system(size: 13, weight: .semibold))
            if state.wholeDisplay {
                Button {} label: {
                    Label(state.hideDesktopIcons ? "Desktop icons hidden" : "Desktop icons shown",
                          systemImage: state.hideDesktopIcons ? "checkmark.square.fill" : "square")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.plain)
                .area("icons", in: state, screen: screenRect)
            }
            hint("esc", "Cancel")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .floatingGlass(in: Capsule())
        .materialEdge(Capsule())
        .fixedSize()
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in
            state.hintsRect = rect.offsetBy(dx: screenRect.minX, dy: screenRect.minY)
        }
    }

    private func segment(_ title: String, _ symbol: String, on: Bool, area: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .foregroundStyle(on ? Color.white : Color.primary)
            .background(on ? Self.blue : Color.clear, in: Capsule())
            .contentShape(Capsule())
            .area(area, in: state, screen: screenRect)
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 6) {
            Text(key)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}

/// "● REC 0:12  ■ Stop" beside what's recorded ("Starting…" until the first frame).
private struct RecChip: View {
    let state: PickerState
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Circle().fill(.white).frame(width: 8, height: 8)
                if let since = state.recordingSince {
                    Text("REC").font(.system(size: 12, weight: .bold))
                    Text(since, style: .timer).font(.system(size: 12, weight: .semibold).monospacedDigit())
                } else {
                    Text("Starting…").font(.system(size: 12, weight: .semibold))
                }
            }
            if state.recordingSince != nil {
                Button(action: stop) {
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2).frame(width: 9, height: 9)
                        Text("Stop").font(.system(size: 12, weight: .bold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.22), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Stop recording and open the take (⌘⇧2)")
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 12)
        .padding(.trailing, state.recordingSince != nil ? 5 : 12)
        .padding(.vertical, 5)
        .background(Color.red, in: Capsule())
        .fixedSize()
        .padding(4)
    }
}

/// Takes the first click, so Stop works while another app is in front.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private extension View {
    /// Notes where this is, in global top-left points, as a place in the hint bar clicks can find.
    func area(_ name: String, in state: PickerState, screen: CGRect) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in
            state.hitAreas[name] = rect.offsetBy(dx: screen.minX, dy: screen.minY)
        }
    }
}

/// A red flash that fades, as the recording starts.
private struct FlashOnce: View {
    @State private var on = true

    var body: some View {
        Rectangle().fill(Color.red.opacity(on ? 0.22 : 0))
            .allowsHitTesting(false)
            .onAppear { withAnimation(.easeOut(duration: 0.7)) { on = false } }
    }
}

/// Four viewfinder corners.
private struct Brackets: Shape {
    var arm: CGFloat

    func path(in r: CGRect) -> Path {
        var p = Path()
        let a = max(8, arm)
        for (corner, dx, dy) in [(CGPoint(x: r.minX, y: r.minY), 1.0, 1.0), (CGPoint(x: r.maxX, y: r.minY), -1.0, 1.0),
                                 (CGPoint(x: r.minX, y: r.maxY), 1.0, -1.0), (CGPoint(x: r.maxX, y: r.maxY), -1.0, -1.0)] {
            p.move(to: CGPoint(x: corner.x + a * dx, y: corner.y))
            p.addLine(to: corner)
            p.addLine(to: CGPoint(x: corner.x, y: corner.y + a * dy))
        }
        return p
    }
}
