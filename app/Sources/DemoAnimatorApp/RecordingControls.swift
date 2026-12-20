import AnimatorKit
import AppKit
import Carbon.HIToolbox
import os

private let controlsLog = Logger(subsystem: "com.sambulosenda.orbito", category: "recording")

/// While a screen is recorded, a way to stop it from any app: a red timer in the menu bar, whose
/// menu stops and opens the video or cancels it, and ⌘⇧2, which stops from anywhere. Recording a
/// Mac window puts that app in front, so Bezelcut's own Stop button is behind it.
@MainActor
final class RecordingControls: NSObject, NSMenuDelegate {
    static let shared = RecordingControls()

    private final class Watched {
        weak var model: AppModel?
        init(_ model: AppModel) { self.model = model }
    }

    /// The projects recording now (each window can record one screen).
    private var watched: [Watched] = []
    private var item: NSStatusItem?
    private var ticker: Timer?
    private var hotKey: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?

    /// The recordings, the one started first first: it's the one the timer and ⌘⇧2 are for.
    private var recordings: [AppModel] {
        watched.compactMap(\.model)
            .filter { $0.screenRecording != nil }
            .sorted { ($0.recordingStarted ?? .distantFuture) < ($1.recordingStarted ?? .distantFuture) }
    }

    /// Called as `model` starts or stops recording: the timer and the shortcut are there while
    /// anything is being recorded.
    func update(_ model: AppModel) {
        watched.removeAll { $0.model == nil || $0.model === model }
        if model.screenRecording != nil { watched.append(Watched(model)) }
        if recordings.isEmpty { takeDown() } else { putUp() }
    }

    // MARK: Menu bar

    private func putUp() {
        if item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.image = Self.redDot
            item.button?.imagePosition = .imageLeading
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            self.item = item
            // In the common modes, so it goes on counting while its menu is open.
            let ticker = Timer(timeInterval: 1, repeats: true) { _ in
                MainActor.assumeIsolated { RecordingControls.shared.tick() }
            }
            RunLoop.main.add(ticker, forMode: .common)
            self.ticker = ticker
            controlsLog.info("menu bar timer shown")
        }
        registerHotKey()
        tick()
    }

    private func takeDown() {
        ticker?.invalidate()
        ticker = nil
        if let item { NSStatusBar.system.removeStatusItem(item) }
        if item != nil { controlsLog.info("menu bar timer removed") }
        item = nil
        unregisterHotKey()
    }

    private func tick() {
        guard let button = item?.button, let first = recordings.first else { return }
        let elapsed = Self.elapsed(since: first.recordingStarted ?? Date())
        button.attributedTitle = NSAttributedString(string: " " + elapsed, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
        ])
        button.setAccessibilityLabel("Recording, \(elapsed)")
        button.toolTip = "Recording \(first.screenRecording?.deviceName ?? "the screen"). ⌘⇧2 stops it from any app."
    }

    /// "0:42", "12:05", "1:02:03".
    static func elapsed(since start: Date, now: Date = Date()) -> String {
        let s = max(0, Int(now.timeIntervalSince(start)))
        let (h, m, sec) = (s / 3600, s / 60 % 60, s % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    private static let redDot: NSImage = {
        let image = NSImage(size: NSSize(width: 9, height: 9), flipped: false) { rect in
            NSColor.systemRed.setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
        image.isTemplate = false
        return image
    }()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for (i, model) in recordings.enumerated() {
            if i > 0 { menu.addItem(.separator()) }
            let name = model.screenRecording?.deviceName ?? "the screen"
            let heading = NSMenuItem(title: "Recording \(name)", action: nil, keyEquivalent: "")
            heading.isEnabled = false
            menu.addItem(heading)
            if model.screenRecording?.isDuo == true {
                let poseMenu = NSMenu()
                for pose in DuoPose.allCases {
                    let pItem = NSMenuItem(title: "\(pose.title) (\(Int(pose.defaultFoldDeg))°)", action: #selector(triggerDuoPose(_:)), keyEquivalent: "")
                    pItem.representedObject = (model, pose)
                    pItem.target = self
                    poseMenu.addItem(pItem)
                }
                let poseRoot = NSMenuItem(title: "Record Duo Pose", action: nil, keyEquivalent: "")
                poseRoot.submenu = poseMenu
                menu.addItem(poseRoot)
            }
            // ⌘⇧2 is the first recording's, as the shortcut is.
            let stop = NSMenuItem(title: "Stop and Open", action: #selector(stopItem(_:)), keyEquivalent: i == 0 ? "2" : "")
            stop.keyEquivalentModifierMask = [.command, .shift]
            stop.representedObject = model
            stop.target = self
            menu.addItem(stop)
            let cancel = NSMenuItem(title: "Cancel Recording", action: #selector(cancelItem(_:)), keyEquivalent: "")
            cancel.representedObject = model
            cancel.target = self
            menu.addItem(cancel)
        }
    }

    @objc private func triggerDuoPose(_ sender: NSMenuItem) {
        guard let (model, pose) = sender.representedObject as? (AppModel, DuoPose) else { return }
        model.screenRecording?.triggerDuoPose(pose)
    }

    @objc private func stopItem(_ sender: NSMenuItem) {
        guard let model = sender.representedObject as? AppModel else { return }
        stopAndOpen(model, from: "menu bar")
    }

    @objc private func cancelItem(_ sender: NSMenuItem) {
        guard let model = sender.representedObject as? AppModel else { return }
        controlsLog.info("cancel from menu bar")
        model.cancelRecording()
    }

    /// Stops the recording and brings Bezelcut to the front with it open.
    private func stopAndOpen(_ model: AppModel, from place: String) {
        controlsLog.info("stop from \(place, privacy: .public)")
        NSApp.activate(ignoringOtherApps: true)
        model.window?.makeKeyAndOrderFront(nil)
        model.stopRecording()
    }

    // MARK: ⌘⇧2

    /// A system-wide hot key, only while recording: it works whichever app is in front, needs
    /// no permission, and the app in front never sees the keystroke.
    private func registerHotKey() {
        guard hotKey == nil else { return }
        if hotKeyHandler == nil {
            var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { RecordingControls.shared.hotKeyPressed() }
                }
                return noErr
            }, 1, &pressed, nil, &hotKeyHandler)
            if status != noErr { controlsLog.error("hot key handler not installed: \(status)") }
        }
        let id = EventHotKeyID(signature: OSType(0x4F52_4254), id: 1) // "ORBT"
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_2), UInt32(cmdKey | shiftKey), id, GetApplicationEventTarget(), 0, &hotKey)
        if status == noErr {
            controlsLog.info("⌘⇧2 registered")
        } else {
            // Another app has taken ⌘⇧2: the menu bar timer still stops it.
            controlsLog.error("⌘⇧2 not registered: \(status)")
            hotKey = nil
        }
    }

    private func unregisterHotKey() {
        guard let hotKey else { return }
        UnregisterEventHotKey(hotKey)
        self.hotKey = nil
        controlsLog.info("⌘⇧2 unregistered")
    }

    private func hotKeyPressed() {
        guard let first = recordings.first else { return }
        stopAndOpen(first, from: "⌘⇧2")
    }
}
