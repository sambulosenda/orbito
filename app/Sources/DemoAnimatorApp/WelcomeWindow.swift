import AnimatorKit
import AppKit
import SwiftUI

/// "Welcome to Bezelcut": the small window a launch opens with, as Xcode and Matte do. The ways to
/// start on the left (Bezelcut making the videos of an app open on a Simulator first), the projects
/// and recordings opened lately on the right. It goes away once a project is open.
@MainActor
final class WelcomeWindow: NSObject, NSWindowDelegate {
    static let shared = WelcomeWindow()
    private var window: NSWindow?
    private var observer: NSObjectProtocol?

    var isVisible: Bool { window?.isVisible == true }

    func show() {
        if window == nil {
            let made = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 460),
                                styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            made.titlebarAppearsTransparent = true
            made.titleVisibility = .hidden
            made.title = "Welcome to \(AppInfo.name)"
            made.isMovableByWindowBackground = true
            made.isReleasedWhenClosed = false
            made.isRestorable = false
            made.standardWindowButton(.miniaturizeButton)?.isHidden = true
            made.standardWindowButton(.zoomButton)?.isHidden = true
            made.appearance = NSAppearance(named: .darkAqua)
            let host = NSHostingView(rootView: WelcomeView().environment(ZeroTouchRun.shared))
            // The window's size is set here; the view fills it, under the title bar too.
            host.sizingOptions = []
            made.contentView = host
            made.setContentSize(NSSize(width: 740, height: 460))
            made.delegate = self
            made.center()
            window = made
        }
        ZeroTouchRun.shared.look()
        window?.makeKeyAndOrderFront(nil)
        // A project window coming to the front (opened, recorded, dropped on the Dock) closes it,
        // unless Bezelcut is busy making videos from here.
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    guard let other = note.object as? NSWindow, other !== self.window,
                          other.windowController?.document is ProjectDocument, !ZeroTouchRun.shared.busy else { return }
                    self.close()
                }
            }
        }
    }

    func close() {
        window?.orderOut(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // Closing it with nothing else open leaves an empty project to drop a recording on.
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if ProjectDocumentController.current.projects.isEmpty, !ZeroTouchRun.shared.busy, NSApp.isActive {
                    ProjectDocumentController.current.ensureWindow()
                }
            }
        }
    }
}

/// An app open on a Simulator that Bezelcut could make videos of by itself.
struct SpottedApp: Equatable {
    let app: SimulatorApp
    let device: SimulatorDevice
}

/// Bezelcut playing an app on a Simulator and making its videos (zero touch), started from the
/// welcome window or an empty project, and what came of it.
@MainActor
@Observable
final class ZeroTouchRun {
    static let shared = ZeroTouchRun()

    /// The apps (not Apple's) open on the running Simulators, one per Simulator.
    private(set) var choices: [SpottedApp] = []
    /// The one Make Videos plays: the only one, else the one chosen. With several open and none
    /// chosen, none: Bezelcut never guesses whose Simulator to drive.
    var spotted: SpottedApp? {
        choices.count == 1 ? choices[0] : choices.first { $0.device.id == chosenDevice }
    }
    /// The Simulator chosen from several, by its ID (the list is read again each time Bezelcut
    /// comes to the front).
    var chosenDevice: String?
    private(set) var busy = false
    /// The last run's outcome, to say beside the button.
    private(set) var status: String?
    private(set) var failed = false

    /// Looks for an app (not Apple's) open on a running Simulator.
    func look() {
        Task {
            var found: [SpottedApp] = []
            for device in await SimulatorRecording.booted() {
                let running = Set(await SimulatorApps.running(on: device))
                guard !running.isEmpty, let apps = try? await SimulatorApps.installed(on: device) else { continue }
                if let app = apps.first(where: { running.contains($0.bundleID) }) { found.append(SpottedApp(app: app, device: device)) }
            }
            if found != choices { choices = found }
        }
    }

    /// Plays `spotted` and makes its videos; Finder shows them when they're made.
    func start() {
        guard let spotted, !busy else { return }
        NSLog("Zero touch: %@ on %@ (%@)", spotted.app.bundleID, spotted.device.name, spotted.device.id)
        busy = true
        failed = false
        status = "Playing \(spotted.app.name) on \(spotted.device.name)…"
        Task {
            defer { busy = false }
            do {
                let made = try await AgentBridge.shared.makeForApp(["bundle_id": spotted.app.bundleID, "source": spotted.device.id], agent: AppInfo.name) { [weak self] step in
                    self?.status = step + "…"
                }
                let files = (made["exported"] as? [String] ?? []).map { URL(fileURLWithPath: $0) }
                // Each destination that made nothing, with why (the App Store's 15 s minimum…).
                let missed = (made["videos"] as? [[String: Any]] ?? []).filter { ($0["exported"] as? [String])?.isEmpty ?? true }
                    .compactMap { v -> String? in
                        guard let d = (v["destination"] as? String).flatMap(Destination.init(rawValue:)) else { return nil }
                        // Why, as Make Video said it ("an App Store preview is 15–30 s, and this is 9.0 s").
                        let why = (v["notes"] as? [String])?.first.map { ": " + $0.replacingOccurrences(of: #"^Not exported in [^:]*: "#, with: "", options: .regularExpression) } ?? ""
                        return "no \(d.title)" + why
                    }
                status = files.isEmpty ? "The take is open, but no video came out of it." : "Made \(files.count) video\(files.count == 1 ? "" : "s") of \(spotted.app.name)" + (missed.isEmpty ? "." : "; " + missed.joined(separator: "; ") + ".")
                if !files.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(files) }
            } catch let refusal as AgentBridge.Refusal {
                failed = true
                status = refusal.message
            } catch {
                failed = true
                status = error.localizedDescription
            }
        }
    }
}

struct WelcomeView: View {
    @Environment(ZeroTouchRun.self) private var run

    private var recents: [URL] {
        Array(AppWide.shared.recentFiles.filter { FileManager.default.fileExists(atPath: $0.path) }.prefix(7))
    }

    var body: some View {
        HStack(spacing: 0) {
            start
                .frame(width: 430)
                .background(Color(white: 0.12))
            recent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(white: 0.19))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in run.look() }
    }

    private var start: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
                .padding(.top, 34)
            Text("WELCOME TO")
                .font(.system(size: 11, weight: .semibold))
                .tracking(1.8)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
            Text(AppInfo.name)
                .font(.system(size: 34, weight: .bold))
                .tracking(-0.6)
            VStack(spacing: 6) {
                makeRow
                WelcomeRow(symbol: "record.circle", title: "Record New Video",
                           detail: FileAccess.sandboxed ? "Use Screen Recording, then open the video" : "A Simulator, an iPhone or a Mac window",
                           shortcut: nil) { record() }
                    .disabled(FileAccess.sandboxed)
                WelcomeRow(symbol: "folder", title: "Open…", detail: "A video, screenshot or project",
                           shortcut: "⌘O") {
                    if let url = AppModel.chooseFile() { ProjectDocumentController.current.openFile(url) }
                }
            }
            .padding(.top, 20)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")")
                if let sample = AppModel.sampleURL {
                    Text("·")
                    Button("Sample project") { ProjectDocumentController.current.openFile(sample) }
                        .buttonStyle(.link)
                }
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 30)
    }

    /// Make Videos of My App: the app open on a Simulator, else how to get one there.
    @ViewBuilder private var makeRow: some View {
        // With several apps open the line under the title is the menu that picks one, laid over it
        // (a menu inside the row's button wouldn't open), and what the run says goes under the row.
        let picking = run.choices.count > 1
        let detail: String = {
            if picking { return " " }
            if let status = run.status { return status }
            if let spotted = run.spotted { return "\(spotted.app.name) is open on \(spotted.device.name)" }
            return "Open your app on a Simulator: Bezelcut plays it and makes the videos"
        }()
        VStack(alignment: .leading, spacing: 4) {
            WelcomeRow(symbol: "wand.and.stars", title: run.busy ? "Making Videos…" : "Make Videos of My App", detail: detail,
                       shortcut: nil, prominent: true, busy: run.busy, warning: run.failed && !run.busy, beta: true) { run.start() }
                .disabled(run.spotted == nil || run.busy || FileAccess.sandboxed)
                .overlay(alignment: .bottomLeading) { if picking { SpottedMenu().disabled(run.busy).padding(.leading, 54).padding(.bottom, 7) } }
                .help(run.spotted.map { "Bezelcut plays \($0.app.name) by itself (it never buys, signs in, deletes or saves), records it and makes a reel, an App Store preview and a website video." }
                      ?? (picking ? "Several Simulators have an app open: choose one first." : "Run your app on a Simulator from Xcode first."))
            if picking, let status = run.status {
                Text(status)
                    .font(.system(size: 11.5))
                    .foregroundStyle(run.failed ? Color.orange : .secondary)
                    .lineLimit(2)
                    .padding(.horizontal, 12)
            }
        }
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Recent Projects")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 10)
                .padding(.bottom, 8)
            if recents.isEmpty {
                Text("What you open or record shows here.")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 10)
            }
            ForEach(recents, id: \.self) { url in
                WelcomeRecentRow(url: url)
            }
        }
        .padding(.top, 40)
        .padding(.horizontal, 12)
    }

    /// A new project that starts recording the one source there is; with several, the new
    /// project's Record menu picks.
    private func record() {
        guard let document = try? ProjectDocumentController.current.openUntitledDocumentAndDisplay(true) as? ProjectDocument else { return }
        let model = document.model
        Task {
            let sims = await SimulatorRecording.booted()
            if sims.count == 1 { model.recordSimulator(sims[0]) }
        }
    }
}

/// "Beta", small, beside a feature that's new and still learning.
struct BetaTag: View {
    var body: some View {
        Text("Beta")
            .font(.system(size: 9, weight: .semibold))
            .textCase(.uppercase)
            .kerning(0.4)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .overlay(Capsule().strokeBorder(.secondary.opacity(0.6), lineWidth: 0.8))
            .help("Zero touch is new: it plays the app by itself, never buys, signs in, deletes or saves, and stops and says why when it can't go on.")
    }
}

/// A way to start, as Matte's welcome window lists them: an icon, a title and a line under it.
private struct WelcomeRow: View {
    let symbol: String
    let title: String
    let detail: String
    let shortcut: String?
    var prominent = false
    var busy = false
    var warning = false
    /// A small "Beta" tag after the title: a way in that still learns.
    var beta = false
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    if prominent {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.orange)
                    }
                    if busy {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: prominent ? 15 : 19, weight: prominent ? .semibold : .regular))
                            .foregroundStyle(prominent ? Color.black.opacity(0.85) : .secondary)
                    }
                }
                .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(title).font(.system(size: 14, weight: .semibold))
                        if beta { BetaTag() }
                    }
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(warning ? Color.orange : prominent && enabled ? Color(red: 0.72, green: 0.73, blue: 0.91) : .secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if let shortcut {
                    Text(shortcut).font(.system(size: 12)).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.white.opacity(hovering && enabled ? 0.11 : 0.07))
            }
            .overlay {
                if prominent && enabled {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color(red: 0.33, green: 0.35, blue: 0.9), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
            .opacity(enabled || busy ? 1 : 0.55)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// A project or recording opened lately: its picture, name, and when.
private struct WelcomeRecentRow: View {
    let url: URL
    @State private var hovering = false
    @State private var thumb: NSImage?

    private var detail: String {
        let folder = url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        guard let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { return folder }
        return date.formatted(.relative(presentation: .named)).capitalizedFirst + " · " + folder
    }

    /// "Unwalked 2026-12-06 at 20.43.01" → "Unwalked": when it was is said under it.
    static func shortName(_ url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        let short = name.replacingOccurrences(of: #" \d{4}-\d{2}-\d{2} at \d{1,2}\.\d{2}(\.\d{2})?"#, with: "", options: .regularExpression)
        return short.isEmpty ? name : short
    }

    var body: some View {
        Button {
            ProjectDocumentController.current.openFile(url)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(0.3))
                    if let thumb {
                        Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: AppModel.isProject(url) ? "cube.transparent" : "film")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 60, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75) }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.shortName(url))
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(hovering ? 0.09 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(url.path)
        .task(id: url) { thumb = await RecentThumbCache.load(url) }
    }
}

/// Which open app Make Videos plays, when several Simulators have one: "Unwalked on iPhone 18 ⌄".
struct SpottedMenu: View {
    @Environment(ZeroTouchRun.self) private var run
    var body: some View {
        Menu {
            ForEach(run.choices, id: \.device.id) { choice in
                Button("\(choice.app.name) on \(choice.device.name)") { run.chosenDevice = choice.device.id }
            }
        } label: {
            Text(run.spotted.map { "\($0.app.name) on \($0.device.name)" } ?? "Choose which app…").font(.system(size: 12))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Several Simulators have an app open: choose the one to make videos of")
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
