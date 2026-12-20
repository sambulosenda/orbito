import AppKit
import SwiftUI

/// Settings › AI & MCP: connects Bezelcut's built-in MCP server (`bezelcut-mcp`) to Claude
/// Desktop, Claude Code, Cursor, ChatGPT, and VS Code.
struct MCPSettings: View {
    private enum CopiedKind { case claudeCode, json }

    @State private var status = ""
    @State private var statusIsError = false
    @State private var copied: CopiedKind?
    @State private var claudeDesktopInstalled = false
    @State private var cursorInstalled = false
    @AppStorage(AgentBridge.enabledKey) private var agentsWork = true

    private static var claudeDesktopConfigURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
    }

    private static var cursorConfigURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cursor/mcp.json")
    }

    /// Where the bundled `bezelcut-mcp` binary lives.
    static var serverPath: String {
        if let sibling = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("bezelcut-mcp"),
           FileManager.default.fileExists(atPath: sibling.path) {
            return sibling.path
        }
        return "/Applications/Bezelcut.app/Contents/MacOS/bezelcut-mcp"
    }

    static var isBundled: Bool {
        if let sibling = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("bezelcut-mcp") {
            return FileManager.default.fileExists(atPath: sibling.path)
        }
        return false
    }

    static var configJSON: String {
        """
        {
          "mcpServers": {
            "bezelcut": {
              "command": "\(serverPath)"
            }
          }
        }
        """
    }

    static var claudeCodeCommand: String {
        "claude mcp add bezelcut -- \"\(serverPath)\""
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    SettingsIconBadge(
                        systemImage: "sparkles",
                        tint: Self.isBundled ? .green : .secondary,
                        size: 32
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AI & MCP Server")
                            .font(.headline)
                        Text("Inspect recordings, run on-device analysis, and render 3D demos locally from AI clients.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    SettingsStatusPill(
                        title: Self.isBundled ? "Ready" : "Bundle Needed",
                        tint: Self.isBundled ? .green : .secondary,
                        showDot: Self.isBundled
                    )
                }
                .padding(.vertical, 2)

                Toggle(isOn: $agentsWork) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Let agents work on open projects")
                        Text("Agents can edit the active window directly; each change is a named step in Edit › Undo.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .onChange(of: agentsWork) { AgentBridge.shared.update() }
                .disabled(FileAccess.sandboxed)
            }

            Section("Connect a Client") {
                clientRow(
                    title: "Claude Desktop",
                    subtitle: "claude_desktop_config.json",
                    icon: "bubble.left.and.text.bubble.right",
                    tint: .orange,
                    installed: claudeDesktopInstalled
                ) {
                    Button(claudeDesktopInstalled ? "Reinstall" : "Install") {
                        installConfig(at: Self.claudeDesktopConfigURL, appName: "Claude Desktop")
                    }
                    .disabled(FileAccess.sandboxed)
                }

                clientRow(
                    title: "Cursor",
                    subtitle: "~/.cursor/mcp.json",
                    icon: "chevron.left.forwardslash.chevron.right",
                    tint: .blue,
                    installed: cursorInstalled
                ) {
                    Button(cursorInstalled ? "Reinstall" : "Install") {
                        installConfig(at: Self.cursorConfigURL, appName: "Cursor")
                    }
                    .disabled(FileAccess.sandboxed)
                }

                clientRow(
                    title: "Claude Code",
                    subtitle: "Terminal CLI via claude mcp add",
                    icon: "terminal",
                    tint: .purple
                ) {
                    copyButton(title: "Copy Command", kind: .claudeCode) {
                        copyToPasteboard(Self.claudeCodeCommand, kind: .claudeCode, note: "Copied `claude mcp add` command.")
                    }
                }

                clientRow(
                    title: "ChatGPT, VS Code & Others",
                    subtitle: "Standard mcpServers JSON snippet",
                    icon: "curlybraces",
                    tint: .teal
                ) {
                    copyButton(title: "Copy JSON", kind: .json) {
                        copyToPasteboard(Self.configJSON, kind: .json, note: "Copied MCP JSON config for ChatGPT / VS Code.")
                    }
                }
            }

            if !status.isEmpty {
                Section {
                    SettingsFeedbackRow(message: status, isError: statusIsError)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { refreshInstalledStates() }
    }

    @ViewBuilder
    private func clientRow<Action: View>(
        title: String,
        subtitle: String,
        icon: String,
        tint: Color,
        installed: Bool = false,
        @ViewBuilder action: () -> Action
    ) -> some View {
        HStack(spacing: 10) {
            SettingsIconBadge(systemImage: icon, tint: tint, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                    if installed {
                        Text("Installed")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.green.opacity(0.14)))
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            action()
        }
    }

    @ViewBuilder
    private func copyButton(title: String, kind: CopiedKind, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if copied == kind {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                    Text("Copied")
                }
                .foregroundStyle(.green)
            } else {
                Text(title)
            }
        }
    }

    private func refreshInstalledStates() {
        guard !FileAccess.sandboxed else { return }
        claudeDesktopInstalled = Self.hasBezelcutEntry(at: Self.claudeDesktopConfigURL)
        cursorInstalled = Self.hasBezelcutEntry(at: Self.cursorConfigURL)
    }

    private static func hasBezelcutEntry(at url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let servers = root["mcpServers"] as? [String: Any],
              let entry = servers["bezelcut"] as? [String: Any],
              let cmd = entry["command"] as? String else { return false }
        return cmd.hasSuffix("/bezelcut-mcp")
    }

    private func copyToPasteboard(_ text: String, kind: CopiedKind, note: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        statusIsError = false
        status = note
        copied = kind
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if copied == kind { copied = nil }
        }
    }

    /// Safely merges `"bezelcut": { "command": serverPath }` into a client's `mcpServers` JSON file,
    /// in place of an `"orbito"` entry that ran this server under its old name (so the tools aren't
    /// there twice).
    /// A file it can't read as a JSON object (comments, a trailing comma) is left as it is, since
    /// writing it back would lose the client's other servers and settings.
    private func installConfig(at url: URL, appName: String) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            var root: [String: Any] = [:]
            if FileManager.default.fileExists(atPath: url.path) {
                let data = try Data(contentsOf: url)
                if !String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          obj["mcpServers"] == nil || obj["mcpServers"] is [String: Any] else {
                        statusIsError = true
                        status = "\(url.lastPathComponent) isn't plain JSON Bezelcut can safely change (it may have comments or a trailing comma), so it was left alone. Use Copy JSON and add Bezelcut by hand."
                        return
                    }
                    root = obj
                }
            }
            var servers = (root["mcpServers"] as? [String: Any]) ?? [:]
            if let old = servers["orbito"] as? [String: Any], let command = old["command"] as? String,
               command.hasSuffix("/orbito-mcp") || command.hasSuffix("/bezelcut-mcp") {
                servers["orbito"] = nil
            }
            servers["bezelcut"] = ["command": Self.serverPath]
            root["mcpServers"] = servers
            let encoded = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
            try encoded.write(to: url, options: .atomic)
            statusIsError = false
            status = "Installed Bezelcut MCP in \(appName). Restart \(appName) to connect."
            refreshInstalledStates()
        } catch {
            statusIsError = true
            status = "Couldn't write \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }
}
