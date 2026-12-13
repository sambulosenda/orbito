import AppKit
import SwiftUI

/// Settings section (⌘,) for connecting Bezelcut's built-in MCP server (`bezelcut-mcp`) to Claude
/// Desktop, Claude Code, Cursor, ChatGPT and VS Code with one click.
struct MCPSettings: View {
    @State private var status = ""
    @AppStorage(AgentBridge.enabledKey) private var agentsWork = true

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
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("AI & MCP Server", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                Text(Self.isBundled ? "Ready" : "App Bundle Needed")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Self.isBundled ? .green : .secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill((Self.isBundled ? Color.green : Color.secondary).opacity(0.14)))
            }
            Text("Let Claude, Cursor, or ChatGPT inspect recordings, run on-device tap/privacy/caption analysis, build .orbito projects, and render 3D demos directly on your Mac.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("Let agents work on open projects", isOn: $agentsWork)
                .onChange(of: agentsWork) { AgentBridge.shared.update() }
                .disabled(FileAccess.sandboxed)
                .help("An agent can change the project in a window, as you would: each change is a step in Edit › Undo, named for the agent")

            HStack(spacing: 8) {
                Button("Install for Claude Desktop") {
                    installConfig(at: FileManager.default.homeDirectoryForCurrentUser
                        .appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json"),
                        appName: "Claude Desktop")
                }
                Button("Install for Cursor") {
                    installConfig(at: FileManager.default.homeDirectoryForCurrentUser
                        .appendingPathComponent(".cursor/mcp.json"),
                        appName: "Cursor")
                }
            }
            .disabled(FileAccess.sandboxed)

            HStack(spacing: 8) {
                Button("Copy Claude Code Command") {
                    copyToPasteboard(Self.claudeCodeCommand, note: "Copied `claude mcp add` command.")
                }
                Button("Copy JSON Config") {
                    copyToPasteboard(Self.configJSON, note: "Copied MCP JSON config for ChatGPT / VS Code.")
                }
            }

            if !status.isEmpty {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func copyToPasteboard(_ text: String, note: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        status = note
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
                        status = "\(url.lastPathComponent) isn't plain JSON Bezelcut can safely change (it may have comments or a trailing comma), so it was left alone. Use Copy JSON Config and add Bezelcut by hand."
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
            status = "Installed Bezelcut MCP in \(appName). Restart \(appName) to connect."
        } catch {
            status = "Couldn't write \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }
}
