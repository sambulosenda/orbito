import Foundation

/// A running iOS Simulator whose screen can be recorded.
public struct SimulatorDevice: Identifiable, Equatable, Sendable {
    /// The Simulator's UDID.
    public let id: String
    public let name: String
}

public enum SimulatorError: Error, CustomStringConvertible {
    case noTools
    case failed(String)

    public var description: String {
        switch self {
        case .noTools: return "Recording a Simulator needs Xcode's command line tools."
        case .failed(let why): return why
        }
    }
}

/// A recording of a Simulator's screen in progress, made with Xcode's `simctl io recordVideo`
/// (what the Simulator's own Record Screen uses). Stopping it finishes the file.
public final class SimulatorRecording: @unchecked Sendable {
    public let device: SimulatorDevice
    public let url: URL
    private let process: Process

    private init(device: SimulatorDevice, url: URL, process: Process) {
        self.device = device
        self.url = url
        self.process = process
    }

    private static let xcrun = URL(fileURLWithPath: "/usr/bin/xcrun")

    /// The Simulators that are running now.
    public static func booted() async -> [SimulatorDevice] {
        await Task.detached(priority: .userInitiated) { () -> [SimulatorDevice] in
            let p = Process()
            p.executableURL = xcrun
            p.arguments = ["simctl", "list", "devices", "booted", "-j"]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = Pipe()
            guard (try? p.run()) != nil else { return [] }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let runtimes = json["devices"] as? [String: [[String: Any]]] else { return [] }
            return runtimes.values.joined().compactMap { d in
                guard d["state"] as? String == "Booted", let id = d["udid"] as? String, let name = d["name"] as? String else { return nil }
                return SimulatorDevice(id: id, name: name)
            }
            .sorted { $0.name < $1.name }
        }.value
    }

    /// Starts recording `device` to `url` (a .mov or .mp4), and returns once frames are being written.
    public static func start(_ device: SimulatorDevice, to url: URL) async throws -> SimulatorRecording {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = xcrun
        // H.264: it opens everywhere, and App Store previews need it.
        p.arguments = ["simctl", "io", device.id, "recordVideo", "--codec=h264", "--force", url.path]
        let err = Pipe()
        p.standardError = err
        p.standardOutput = Pipe()
        // simctl says "Recording started" on its error stream once the first frame is in.
        let said = Said()
        err.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { said.add(String(decoding: data, as: UTF8.self)) }
        }
        do { try p.run() } catch { throw SimulatorError.noTools }
        let deadline = Date().addingTimeInterval(10)
        while !said.text.contains("Recording started") {
            if !p.isRunning {
                let why = said.text.trimmingCharacters(in: .whitespacesAndNewlines)
                throw SimulatorError.failed(why.isEmpty ? "The Simulator couldn't be recorded." : why)
            }
            if Date() > deadline {
                p.terminate()
                throw SimulatorError.failed("The Simulator didn't start recording. Is it still open?")
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        return SimulatorRecording(device: device, url: url, process: p)
    }

    /// Stops recording and returns the finished file.
    public func stop() async throws -> URL {
        if process.isRunning {
            // Interrupt, as ⌃C does in Terminal: simctl then finishes the movie and exits.
            process.interrupt()
            let process = process
            await Task.detached { process.waitUntilExit() }.value
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        guard size > 0 else { throw SimulatorError.failed("Nothing was recorded. Was the Simulator closed?") }
        return url
    }

    /// Abandons the recording and its file.
    public func cancel() {
        let process = process, url = url
        guard process.isRunning else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        // Interrupted as stopping is, then deleted: terminated, simctl leaves its temporary
        // "….mov.sb-…" file behind.
        process.interrupt()
        Task.detached {
            process.waitUntilExit()
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// What a process has written so far, read from another thread.
    private final class Said: @unchecked Sendable {
        private let lock = NSLock()
        private var value = ""
        var text: String { lock.withLock { value } }
        func add(_ s: String) { lock.withLock { value += s } }
    }
}
