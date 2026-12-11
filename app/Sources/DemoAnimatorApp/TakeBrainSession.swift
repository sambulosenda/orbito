import AnimatorKit
import Foundation

/// Claude answering `TakeBrain`'s questions for one zero-touch run: the user's own Claude Code,
/// run once a move with no tools at all (it can only read a screen in words and answer with a
/// move), the conversation carried from one move to the next.
@MainActor
final class TakeBrainSession {
    private let claude: URL
    private var conversation: String?

    /// Nil when Claude Code isn't installed, or choosing by Claude is turned off
    /// (`defaults write … zeroTouch.rulesOnly -bool YES`): the rules choose then.
    init?() {
        guard !UserDefaults.standard.bool(forKey: "zeroTouch.rulesOnly"), let claude = NoteSession.claude else { return nil }
        self.claude = claude
    }

    /// Claude's answer to one question, a picture of the screen (a PNG) going with it when
    /// there's one; nil if it gave none within a minute.
    func ask(_ question: String, picture: Data? = nil) async -> String? {
        var arguments = ["--restricted", "--strict-mcp-config", "--tools", "", "--disable-slash-commands",
                         "--model", UserDefaults.standard.string(forKey: "zeroTouch.model") ?? "sonnet", "--effort", "low",
                         "--system-prompt", TakeBrain.instructions]
        if let conversation { arguments += ["--resume", conversation] }
        var said: [String: Any]?
        if let picture {
            // A picture can't go on the command line: the message is handed over as a line of
            // JSON instead, and the answer is the last line that comes back.
            let message: [String: Any] = ["type": "user", "message": ["role": "user", "content": [
                ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": picture.base64EncodedString()]],
                ["type": "text", "text": question],
            ]]]
            guard var line = try? JSONSerialization.data(withJSONObject: message) else { return nil }
            line.append(0x0A)
            let out = await Self.run(claude, ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose"] + arguments, input: line, seconds: 75)
            said = out.flatMap { String(decoding: $0, as: UTF8.self).split(separator: "\n").reversed().lazy
                .compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }.first { $0["type"] as? String == "result" } }
        } else {
            let out = await Self.run(claude, ["-p", question, "--output-format", "json"] + arguments, input: nil, seconds: 60)
            said = out.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        }
        guard let said, said["is_error"] as? Bool != true, let answer = said["result"] as? String else { return nil }
        if let id = said["session_id"] as? String { conversation = id }
        return answer
    }

    /// What a program prints, run to its end or stopped after `seconds`; nil if it failed.
    nonisolated private static func run(_ program: URL, _ arguments: [String], input: Data?, seconds: Double) async -> Data? {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = program
                p.arguments = arguments
                // Away from any project: its instructions for coding aren't for this.
                p.currentDirectoryURL = FileManager.default.temporaryDirectory
                var env = ProcessInfo.processInfo.environment
                env["PATH"] = [program.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
                p.environment = env
                let out = Pipe()
                p.standardOutput = out
                p.standardError = FileHandle.nullDevice
                let given = Pipe()
                p.standardInput = input == nil ? FileHandle.nullDevice : given
                guard (try? p.run()) != nil else { done.resume(returning: nil); return }
                if let input {
                    // Written from another thread: a long line would fill the pipe before the
                    // program reads it, and its answer is read on this one.
                    DispatchQueue.global().async {
                        try? given.fileHandleForWriting.write(contentsOf: input)
                        try? given.fileHandleForWriting.close()
                    }
                }
                let late = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: late)
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                late.cancel()
                done.resume(returning: p.terminationStatus == 0 ? data : nil)
            }
        }
    }
}
