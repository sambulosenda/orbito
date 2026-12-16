import AppKit
import Observation
import SwiftUI
#if canImport(Sparkle)
import Sparkle
#endif

/// Top-level tabs in the macOS Settings window (⌘,).
enum SettingsTab: String, Hashable, CaseIterable {
    case general
    case frames
    case mcp
    case licence
}

/// Coordinates programmatic deep-linking into a specific Settings tab (for example, clicking
/// "Remove It…" on the watermark notice opens straight to Licence, and Notes opens to AI & MCP).
@MainActor
@Observable
final class SettingsNavigation {
    static let shared = SettingsNavigation()
    var selectedTab: SettingsTab = .general

    private init() {}

    func open(_ tab: SettingsTab, using openSettings: OpenSettingsAction) {
        selectedTab = tab
        openSettings()
    }
}

/// Settings (⌘,): native macOS toolbar-tabbed preferences window.
struct SettingsView: View {
    var body: some View {
        @Bindable var nav = SettingsNavigation.shared
        Group {
            if #available(macOS 15.0, *) {
                TabView(selection: $nav.selectedTab) {
                    Tab("General", systemImage: "gearshape", value: SettingsTab.general) {
                        GeneralSettings()
                    }
                    Tab("Device Frames", systemImage: "iphone.gen3", value: SettingsTab.frames) {
                        BezelSettings()
                    }
                    #if !APP_STORE
                    Tab("AI & MCP", systemImage: "sparkles", value: SettingsTab.mcp) {
                        MCPSettings()
                    }
                    #endif
                    if Licence.offered {
                        Tab("Licence", systemImage: "checkmark.seal", value: SettingsTab.licence) {
                            LicenceSettings()
                        }
                    }
                }
            } else {
                TabView(selection: $nav.selectedTab) {
                    GeneralSettings()
                        .tabItem { Label("General", systemImage: "gearshape") }
                        .tag(SettingsTab.general)
                    BezelSettings()
                        .tabItem { Label("Device Frames", systemImage: "iphone.gen3") }
                        .tag(SettingsTab.frames)
                    #if !APP_STORE
                    MCPSettings()
                        .tabItem { Label("AI & MCP", systemImage: "sparkles") }
                        .tag(SettingsTab.mcp)
                    #endif
                    if Licence.offered {
                        LicenceSettings()
                            .tabItem { Label("Licence", systemImage: "checkmark.seal") }
                            .tag(SettingsTab.licence)
                    }
                }
            }
        }
        .frame(width: 520)
        .onAppear { ensureValidTab() }
    }

    private func ensureValidTab() {
        let nav = SettingsNavigation.shared
        #if APP_STORE
        if nav.selectedTab == .mcp { nav.selectedTab = .general }
        #endif
        if !Licence.offered && nav.selectedTab == .licence {
            nav.selectedTab = .general
        }
    }
}

/// General tab: recording automation, canvas helpers, and app updates/version.
struct GeneralSettings: View {
    @AppStorage(AppModel.firstPassSetting) private var firstPass = true
    @AppStorage("showDeviceHandles") private var showDeviceHandles = false

    private static var versionText: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String
        let build = info["CFBundleVersion"] as? String
        switch (short, build) {
        case let (s?, b?) where !s.isEmpty && !b.isEmpty && s != b:
            return "\(s) (\(b))"
        case let (s?, _) where !s.isEmpty:
            return s
        default:
            return "Development Build"
        }
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $firstPass) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Edit new recordings automatically")
                        Text("Shortens long pauses, adds zooms where activity happens, and animates an outro. Press ⌘Z to revert.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("New Recordings")
            } footer: {
                Text("Saved projects always reopen exactly as you left them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("Canvas") {
                Toggle(isOn: $showDeviceHandles) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Always show device handles")
                        Text("Keep the 3D move and rotate handles visible without hovering over the device.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            #if canImport(Sparkle)
            if let updater = Updater.controller?.updater {
                Section("Software Update") {
                    AutomaticUpdatesToggle(updater: updater)
                    LabeledContent {
                        CheckForUpdatesButton(updater: updater)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(AppInfo.name)
                            Text("Version \(Self.versionText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                aboutSection
            }
            #else
            aboutSection
            #endif
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var aboutSection: some View {
        Section("About") {
            LabeledContent("Version") {
                Text(Self.versionText)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }
}

#if canImport(Sparkle)
private struct AutomaticUpdatesToggle: View {
    let updater: SPUUpdater
    @State private var checksAutomatically: Bool

    init(updater: SPUUpdater) {
        self.updater = updater
        _checksAutomatically = State(initialValue: updater.automaticallyChecksForUpdates)
    }

    var body: some View {
        Toggle(isOn: $checksAutomatically) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Check for updates automatically")
                Text("Downloads new Bezelcut releases in the background when available.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: checksAutomatically) { _, newValue in
            updater.automaticallyChecksForUpdates = newValue
        }
    }
}
#endif

// MARK: - Shared Settings Components

/// Compact capsule pill for section & connection state (Ready, Active, Built-in Only, Installed).
struct SettingsStatusPill: View {
    let title: String
    let tint: Color
    var showDot = false

    var body: some View {
        HStack(spacing: 5) {
            if showDot {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
            }
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(tint.opacity(0.14)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.22), lineWidth: 0.5))
    }
}

/// Tinted squircle icon tile used across Settings headers and client rows.
struct SettingsIconBadge: View {
    let systemImage: String
    let tint: Color
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                    .fill(tint.opacity(0.14))
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                    .strokeBorder(tint.opacity(0.22), lineWidth: 0.5)
            )
    }
}

/// Consistent inline feedback row for confirmations and recoverable errors inside Settings forms.
struct SettingsFeedbackRow: View {
    let message: String
    var isError = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .orange : .green)
                .font(.caption)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}
