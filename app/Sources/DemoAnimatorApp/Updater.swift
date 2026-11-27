#if canImport(Sparkle)
import Combine
import Sparkle
import SwiftUI

/// Updates for the copy downloaded directly, through Sparkle. It reads where to look and the key
/// that updates must be signed with from Info.plist (SUFeedURL, SUPublicEDKey: written by
/// scripts/bundle-app.sh). On the second launch Sparkle asks whether to check automatically;
/// after that it checks about once a day. The App Store's copy is built without Sparkle.
@MainActor
enum Updater {
    /// Nil where updating doesn't apply: a build without the signing key (the key isn't set up
    /// yet, or the bare binary SwiftPM runs, which has no bundle), the sandboxed copy, and the
    /// screenshot harness.
    static let controller: SPUStandardUpdaterController? = {
        let info = Bundle.main.infoDictionary ?? [:]
        guard info["SUFeedURL"] != nil, info["SUPublicEDKey"] != nil, !FileAccess.sandboxed,
              ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SHOTS"] == nil else { return nil }
        return SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    }()

    private static var launchObserver: NSObjectProtocol?

    /// Starts the updater (and its daily checks) once the app's window is up. Sparkle's question
    /// on the second launch ("Check for updates automatically?") is modal: started while the app
    /// was still launching, it was put up before the window existed and held it back, so the
    /// second launch was that question alone on the screen with no app behind it.
    static func start() {
        guard let controller else { return }
        if NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
            controller.startUpdater()
            return
        }
        launchObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                if let observer = launchObserver {
                    NotificationCenter.default.removeObserver(observer)
                    launchObserver = nil
                }
                // After this turn of the run loop: the window is on screen before anything modal.
                DispatchQueue.main.async { MainActor.assumeIsolated { controller.startUpdater() } }
            }
        }
    }
}

/// Follows whether a check can be started now (not while one is already running).
@MainActor
private final class UpdateAvailability: ObservableObject {
    @Published var canCheck = false
    init(_ updater: SPUUpdater) { updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck) }
}

/// "Check for Updates…" in the app menu.
struct CheckForUpdatesButton: View {
    let updater: SPUUpdater
    @StateObject private var availability: UpdateAvailability

    init(updater: SPUUpdater) {
        self.updater = updater
        _availability = StateObject(wrappedValue: UpdateAvailability(updater))
    }

    var body: some View {
        Button("Check for Updates…", action: updater.checkForUpdates)
            .disabled(!availability.canCheck)
    }
}
#endif
