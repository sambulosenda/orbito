import Foundation

/// An app on a simulator: what's installed, and building, installing, opening and staging one
/// for a take, with Xcode's `simctl` and `xcodebuild`.
public struct SimulatorApp: Equatable, Sendable {
    public let bundleID: String
    public let name: String
    /// Where its .app is on this Mac (inside the simulator's data), when it's installed.
    public let path: String?
}

public enum SimulatorApps {
    /// The apps installed on `device` that aren't Apple's own.
    public static func installed(on device: SimulatorDevice) async throws -> [SimulatorApp] {
        let made = await run("/usr/bin/xcrun", ["simctl", "listapps", device.id], within: 30)
        guard made.status == 0, let data = made.out.data(using: .utf8),
              let all = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: [String: Any]] else {
            throw SimulatorError.failed("\(device.name)'s apps couldn't be listed. Is it still running?")
        }
        return all.compactMap { id, info -> SimulatorApp? in
            guard !id.hasPrefix("com.apple."), info["ApplicationType"] as? String != "System" else { return nil }
            let name = info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String ?? id
            let path = (info["Path"] as? String) ?? (info["Bundle"] as? String).flatMap { URL(string: $0)?.path }
            return SimulatorApp(bundleID: id, name: name, path: path)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Whether `app` asks to use where the device is (it says why in its Info.plist).
    public static func usesLocation(_ app: SimulatorApp) -> Bool {
        guard let path = app.path, let info = NSDictionary(contentsOf: URL(fileURLWithPath: path).appendingPathComponent("Info.plist")) else { return false }
        return ["NSLocationWhenInUseUsageDescription", "NSLocationAlwaysAndWhenInUseUsageDescription", "NSLocationUsageDescription"]
            .contains { info[$0] != nil }
    }

    /// The bundle ID of the .app at `url`.
    public static func bundleID(of url: URL) -> String? {
        Bundle(url: url)?.bundleIdentifier
    }

    /// Builds the app of an Xcode project or workspace for `device`'s simulator and returns its
    /// .app. `scheme` nil takes the project's scheme named like it, else its first. Xcode's log
    /// goes to `log` (its last lines come with a failure).
    public static func build(_ project: URL, scheme: String?, for device: SimulatorDevice, into derived: URL, log: URL) async throws -> URL {
        let kind = project.pathExtension == "xcworkspace" ? "-workspace" : "-project"
        guard ["xcodeproj", "xcworkspace"].contains(project.pathExtension), FileManager.default.fileExists(atPath: project.path) else {
            throw SimulatorError.failed("\(project.path) isn't an Xcode project (.xcodeproj) or workspace (.xcworkspace).")
        }
        let chosen: String
        if let scheme { chosen = scheme } else { chosen = try await defaultScheme(of: project, kind: kind) }
        try? FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        let made = await run("/usr/bin/xcrun", ["xcodebuild", kind, project.path, "-scheme", chosen, "-configuration", "Debug",
                                                "-destination", "id=\(device.id)", "-derivedDataPath", derived.path,
                                                "CODE_SIGNING_ALLOWED=NO", "build"],
                             within: 1800, log: log)
        guard made.status == 0 else {
            let tail = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").filter { $0.contains("error:") }.suffix(6)
            throw SimulatorError.failed("Xcode couldn't build \(chosen)\(tail.isEmpty ? "" : ":\n" + tail.joined(separator: "\n"))\n(Xcode's log: \(log.path))")
        }
        let products = derived.appendingPathComponent("Build/Products/Debug-iphonesimulator")
        let apps = (try? FileManager.default.contentsOfDirectory(at: products, includingPropertiesForKeys: [.contentModificationDateKey]))?
            .filter { $0.pathExtension == "app" } ?? []
        // The one named for the scheme, else the newest.
        guard let app = apps.first(where: { $0.deletingPathExtension().lastPathComponent == chosen })
                ?? apps.max(by: { modified($0) < modified($1) }) else {
            throw SimulatorError.failed("Xcode built \(chosen) but no app came out of it: is it an app's scheme?")
        }
        return app
    }

    private static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    /// The scheme named like the project, else its first.
    static func defaultScheme(of project: URL, kind: String) async throws -> String {
        let made = await run("/usr/bin/xcrun", ["xcodebuild", "-list", "-json", kind, project.path], within: 120)
        guard let data = made.out.data(using: .utf8), let scheme = defaultScheme(listed: data, named: project.deletingPathExtension().lastPathComponent) else {
            // What Xcode said, so the reason is seen: the listing once failed for a project whose
            // schemes list fine (2026-12-18), with nothing to say why.
            let said = made.err.trimmingCharacters(in: .whitespacesAndNewlines).suffix(400)
            let why = made.status == 0 ? "" : " (xcodebuild -list ended with status \(made.status)\(said.isEmpty ? "" : ": \(said)"))"
            throw SimulatorError.failed("\(project.lastPathComponent) has no schemes Xcode could list\(why): name one with scheme.")
        }
        return scheme
    }

    static func defaultScheme(listed data: Data, named name: String) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let inside = (root["project"] ?? root["workspace"]) as? [String: Any]
        let schemes = inside?["schemes"] as? [String] ?? []
        return schemes.first { $0 == name } ?? schemes.first { !$0.hasSuffix("Tests") && !$0.contains("Widget") } ?? schemes.first
    }

    /// Installs the .app at `url` on `device`, returning its bundle ID.
    @discardableResult
    public static func install(_ url: URL, on device: SimulatorDevice) async throws -> String {
        guard let id = bundleID(of: url) else { throw SimulatorError.failed("\(url.path) isn't an app (.app).") }
        let made = await run("/usr/bin/xcrun", ["simctl", "install", device.id, url.path], within: 300)
        guard made.status == 0 else {
            throw SimulatorError.failed("\(url.lastPathComponent) couldn't be installed on \(device.name): \(made.err.trimmingCharacters(in: .whitespacesAndNewlines)) (is it built for the simulator?)")
        }
        return id
    }

    /// Opens `bundleID` on `device` from its start: closed first if it's open. With `fresh`, its
    /// data is wiped first (it's reinstalled from its own .app), so it opens as on first launch.
    public static func launch(_ bundleID: String, on device: SimulatorDevice, fresh: Bool = false) async throws {
        if fresh {
            let container = await run("/usr/bin/xcrun", ["simctl", "get_app_container", device.id, bundleID, "app"], within: 30)
            let path = container.out.trimmingCharacters(in: .whitespacesAndNewlines)
            guard container.status == 0, !path.isEmpty else { throw SimulatorError.failed("\(bundleID) isn't installed on \(device.name).") }
            // A copy of the app, kept while it's taken off and put back.
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("orbito-fresh-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: copy) }
            let app = copy.appendingPathComponent(URL(fileURLWithPath: path).lastPathComponent)
            try FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: app)
            _ = await run("/usr/bin/xcrun", ["simctl", "uninstall", device.id, bundleID], within: 60)
            try await install(app, on: device)
        }
        _ = await run("/usr/bin/xcrun", ["simctl", "terminate", device.id, bundleID], within: 30)
        let made = await run("/usr/bin/xcrun", ["simctl", "launch", device.id, bundleID], within: 60)
        guard made.status == 0 else {
            throw SimulatorError.failed("\(bundleID) couldn't be opened on \(device.name): \(made.err.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }

    // MARK: An app's data, kept and put back

    /// An app's own data (its data container on the simulator) as it was at one moment, copied
    /// aside. Playing an app changes it: a puzzle part solved, an item added, a tip dismissed.
    /// Put back before the app is opened again, every opening starts from the same place, so
    /// what was found exploring is what the take records, and the app is left as it was found.
    public struct KeptData: Sendable {
        /// Each folder of the app's (its data container, and those it shares with its own
        /// widgets and extensions: an app group is where many keep what they save), and its copy.
        let folders: [(container: URL, copy: URL)]
    }

    /// The app's folders on the simulator that hold what it saves: its data container and its
    /// app groups'.
    static func dataFolders(of bundleID: String, on device: SimulatorDevice) async -> [URL] {
        var paths: [String] = []
        let data = await run("/usr/bin/xcrun", ["simctl", "get_app_container", device.id, bundleID, "data"], within: 30)
        if data.status == 0 { paths.append(data.out.trimmingCharacters(in: .whitespacesAndNewlines)) }
        // "group.com.example.app<tab>/path" a line.
        let groups = await run("/usr/bin/xcrun", ["simctl", "get_app_container", device.id, bundleID, "groups"], within: 30)
        if groups.status == 0 {
            paths += groups.out.split(separator: "\n").compactMap { $0.split(separator: "\t").last.map { $0.trimmingCharacters(in: .whitespaces) } }
        }
        return paths.filter { path in
            var isFolder: ObjCBool = false
            return path.hasPrefix("/") && FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
        }.map { URL(fileURLWithPath: $0) }
    }

    /// Copies `bundleID`'s data aside. Nil when it has none to find, or more than `megabytes` of
    /// it (a library of downloads isn't copied for every opening).
    public static func keepData(of bundleID: String, on device: SimulatorDevice, atMost megabytes: Int = 400) async -> KeptData? {
        let folders = await dataFolders(of: bundleID, on: device)
        guard !folders.isEmpty else { return nil }
        // Closed first, and a moment given: an open app's stores and settings are part in
        // memory, and a copy of the files alone would be of some earlier, mixed state.
        _ = await run("/usr/bin/xcrun", ["simctl", "terminate", device.id, bundleID], within: 30)
        try? await Task.sleep(for: .seconds(1.5))
        let size = await run("/usr/bin/du", ["-sk"] + folders.map(\.path), within: 30)
        let kilobytes = size.out.split(separator: "\n").compactMap { Int($0.split(whereSeparator: \.isWhitespace).first ?? "") }.reduce(0, +)
        guard size.status == 0, kilobytes / 1024 <= megabytes else { return nil }
        let aside = FileManager.default.temporaryDirectory.appendingPathComponent("orbito-kept-\(UUID().uuidString)")
        var kept: [(container: URL, copy: URL)] = []
        for (i, folder) in folders.enumerated() {
            let copy = aside.appendingPathComponent("\(i)")
            guard await run("/usr/bin/ditto", [folder.path, copy.path], within: 180).status == 0 else {
                try? FileManager.default.removeItem(at: aside)
                return nil
            }
            kept.append((folder, copy))
        }
        return KeptData(folders: kept)
    }

    /// Puts kept data back, the app closed first: each folder emptied and filled from its copy.
    /// The simulator's preferences daemon is restarted too, or it would hand the app the
    /// settings it remembers rather than the ones put back. False if a copy couldn't be made.
    @discardableResult
    public static func restore(_ kept: KeptData, of bundleID: String, on device: SimulatorDevice) async -> Bool {
        _ = await run("/usr/bin/xcrun", ["simctl", "terminate", device.id, bundleID], within: 30)
        let files = FileManager.default
        var whole = true
        for (container, copy) in kept.folders {
            guard files.fileExists(atPath: copy.path) else { whole = false; continue }
            for item in (try? files.contentsOfDirectory(at: container, includingPropertiesForKeys: nil)) ?? [] {
                try? files.removeItem(at: item)
            }
            if await run("/usr/bin/ditto", [copy.path, container.path], within: 180).status != 0 { whole = false }
        }
        // This simulator's own daemon, by its process number there (another simulator's is left alone).
        let listed = await run("/usr/bin/xcrun", ["simctl", "spawn", device.id, "launchctl", "list"], within: 30)
        for line in listed.out.split(separator: "\n") where line.contains("com.apple.cfprefsd") {
            if let pid = Int32(line.split(whereSeparator: \.isWhitespace).first ?? ""), pid > 1 { kill(pid, SIGKILL) }
        }
        // A moment for it to come back before the app is opened and asks it for its settings.
        try? await Task.sleep(for: .seconds(0.8))
        return whole
    }

    /// Throws the copy away.
    public static func discard(_ kept: KeptData) {
        if let aside = kept.folders.first?.copy.deletingLastPathComponent() { try? FileManager.default.removeItem(at: aside) }
    }

    /// Readies `device` for a take of `bundleID`: the status bar as Apple's own pictures show it
    /// (9:41, full signal and battery, no carrier), and the app given the permissions it asks
    /// for (`grant`), so no permission alert comes up in the middle of the video; and where the
    /// simulator is, for an app that shows it (`location`: latitude, longitude).
    public static func stage(_ device: SimulatorDevice, for bundleID: String?, grant: Bool = true, location: (Double, Double)? = nil) async {
        if let (lat, lon) = location {
            _ = await run("/usr/bin/xcrun", ["simctl", "location", device.id, "set", String(format: "%.6f,%.6f", lat, lon)], within: 30)
        }
        _ = await run("/usr/bin/xcrun", ["simctl", "status_bar", device.id, "override", "--time", "9:41", "--dataNetwork", "wifi",
                                         "--wifiMode", "active", "--wifiBars", "3", "--cellularMode", "active", "--cellularBars", "4",
                                         "--operatorName", "", "--batteryState", "discharging", "--batteryLevel", "100"], within: 30)
        if grant, let bundleID {
            // Granting closes the app: one that was open is opened again.
            let open = await isRunning(bundleID, on: device)
            _ = await run("/usr/bin/xcrun", ["simctl", "privacy", device.id, "grant", "all", bundleID], within: 30)
            if open {
                _ = await run("/usr/bin/xcrun", ["simctl", "launch", device.id, bundleID], within: 60)
                // (Its opening animation, before it's in front to be read or touched.)
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// Whether `bundleID` is running on `device`.
    public static func isRunning(_ bundleID: String, on device: SimulatorDevice) async -> Bool {
        let listed = await run("/usr/bin/xcrun", ["simctl", "spawn", device.id, "launchctl", "list"], within: 30)
        return listed.out.contains("UIKitApplication:\(bundleID)[")
    }

    /// The bundle IDs of the apps running on `device`, as launchd lists them.
    public static func running(on device: SimulatorDevice) async -> [String] {
        let listed = await run("/usr/bin/xcrun", ["simctl", "spawn", device.id, "launchctl", "list"], within: 30)
        return runningIDs(listed: listed.out)
    }

    /// "… UIKitApplication:com.example.app[1a2b][rb-legacy]" → "com.example.app".
    static func runningIDs(listed: String) -> [String] {
        listed.split(separator: "\n").compactMap { line -> String? in
            guard let start = line.range(of: "UIKitApplication:") else { return nil }
            let rest = line[start.upperBound...]
            guard let end = rest.firstIndex(of: "[") else { return nil }
            return String(rest[..<end])
        }
    }

    /// Puts `device`'s status bar back as the simulator shows it.
    public static func unstage(_ device: SimulatorDevice) async {
        _ = await run("/usr/bin/xcrun", ["simctl", "status_bar", device.id, "clear"], within: 30)
    }

    // MARK: -

    struct Ran { var status: Int32; var out: String; var err: String }

    /// Runs a program, waiting at most `seconds`; its output goes to `log` when one's given.
    static func run(_ program: String, _ args: [String], within seconds: Double, log: URL? = nil) async -> Ran {
        await Task.detached(priority: .userInitiated) { () -> Ran in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: program)
            p.arguments = args
            p.standardInput = FileHandle.nullDevice
            let out = Pipe(), err = Pipe()
            var logHandle: FileHandle?
            if let log {
                FileManager.default.createFile(atPath: log.path, contents: nil)
                logHandle = try? FileHandle(forWritingTo: log)
            }
            p.standardOutput = logHandle ?? out
            p.standardError = logHandle ?? err
            let heard = Heard()
            if logHandle == nil {
                out.fileHandleForReading.readabilityHandler = { h in heard.add(h.availableData, err: false) }
                err.fileHandleForReading.readabilityHandler = { h in heard.add(h.availableData, err: true) }
            }
            guard (try? p.run()) != nil else { return Ran(status: -1, out: "", err: "\(program) couldn't be started") }
            let until = Date().addingTimeInterval(seconds)
            while p.isRunning, Date() < until { usleep(50_000) }
            if p.isRunning { p.terminate(); p.waitUntilExit() }
            out.fileHandleForReading.readabilityHandler = nil
            err.fileHandleForReading.readabilityHandler = nil
            if logHandle == nil {
                heard.add(out.fileHandleForReading.readDataToEndOfFile(), err: false)
                heard.add(err.fileHandleForReading.readDataToEndOfFile(), err: true)
            }
            try? logHandle?.close()
            let (o, e) = heard.both
            return Ran(status: p.terminationStatus, out: String(decoding: o, as: UTF8.self), err: String(decoding: e, as: UTF8.self))
        }.value
    }

    /// A program's output as it comes, from either pipe's thread.
    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var out = Data(), err = Data()
        func add(_ data: Data, err isErr: Bool) { lock.withLock { if isErr { err += data } else { out += data } } }
        var both: (Data, Data) { lock.withLock { (out, err) } }
    }
}
