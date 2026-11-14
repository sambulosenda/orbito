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
        return SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }()

    /// Starts the updater (and its daily checks). Called once the app has launched.
    static func start() { _ = controller }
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
