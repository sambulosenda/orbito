import Darwin
import Foundation

/// The line between the agent server (bezelcut-mcp) and the running app, which lets an agent work
/// on the projects open in Bezelcut's windows: a Unix socket in a folder only this user can open,
/// carrying one JSON request and its reply per connection, each a line.
///
/// A request is `{"op": …, "args": {…}, "agent": "Claude"}`; a reply `{"ok": true, "result": {…}}`
/// or `{"ok": false, "code": …, "error": …}`.
public enum AgentLink {
    public static let mainBundleID = "com.sambulosenda.orbito"

    /// Where a copy of the app listens: one socket per bundle id, so a test copy keeps to its own.
    /// ORBITO_AGENT_SOCKET names another (the agent server's, to reach a test copy).
    public static func socketURL(bundleID: String = mainBundleID) -> URL {
        if let path = ProcessInfo.processInfo.environment["ORBITO_AGENT_SOCKET"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return folder.appendingPathComponent(bundleID == mainBundleID ? "orbito.sock" : "\(bundleID).sock")
    }

    /// The folder the sockets are in: made readable by this user alone.
    public static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Orbito/Agent", isDirectory: true)
    }

    public enum LinkError: Error, CustomStringConvertible {
        /// Nothing listening: Bezelcut isn't running (or agents may not edit, in Settings).
        case notRunning
        case failed(String)
        /// The app turned the request down: `code` says why (as Matte's codes do), `message` in words.
        case refused(code: String, message: String)

        public var description: String {
            switch self {
            case .notRunning:
                return "Bezelcut isn't running, or agents may not work on open projects (Settings › AI & MCP Server). Open Bezelcut, or use project_path for a saved project."
            case .failed(let m): return m
            case .refused(let code, let m): return "\(code): \(m)"
            }
        }
    }

    // MARK: Client

    /// Sends `op` to the app and waits (up to `timeout` seconds) for its result.
    public static func call(_ op: String, args: [String: Any] = [:], agent: String = "Agent",
                            socket url: URL = socketURL(), timeout: Double = 300) throws -> [String: Any] {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw LinkError.failed("couldn't make a socket") }
        defer { close(fd) }
        var addr = try address(url.path)
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { throw LinkError.notRunning }
        var wait = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        var nosig: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosig, socklen_t(MemoryLayout<Int32>.size))
        let request: [String: Any] = ["op": op, "args": args, "agent": agent]
        guard JSONSerialization.isValidJSONObject(request) else { throw LinkError.failed("the request isn't JSON") }
        try writeLine(fd, JSONSerialization.data(withJSONObject: request))
        guard let line = readLine(fd) else { throw LinkError.failed("Bezelcut didn't answer in \(Int(timeout)) s") }
        guard let reply = try JSONSerialization.jsonObject(with: line) as? [String: Any] else {
            throw LinkError.failed("Bezelcut's answer isn't JSON")
        }
        guard reply["ok"] as? Bool == true else {
            throw LinkError.refused(code: reply["code"] as? String ?? "FAILED", message: reply["error"] as? String ?? "failed")
        }
        return reply["result"] as? [String: Any] ?? [:]
    }

    // MARK: Server

    /// Listens at `url` for requests. Each request's line goes to `handle`, which gives back the
    /// reply's line (on any thread, at any time: the connection waits for it).
    public final class Server: @unchecked Sendable {
        private let url: URL
        private let handle: @Sendable (Data, @escaping @Sendable (Data) -> Void) -> Void
        private var fd: Int32 = -1
        private var source: DispatchSourceRead?
        private let queue = DispatchQueue(label: "orbito.agent-link")
        private let clientQueue = DispatchQueue(label: "orbito.agent-link.client", qos: .userInitiated, attributes: .concurrent)

        public init(url: URL, handle: @escaping @Sendable (Data, @escaping @Sendable (Data) -> Void) -> Void) {
            self.url = url
            self.handle = handle
        }

        public func start() throws {
            let dir = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            // Only this user may reach the socket: its own folder is closed to everyone else
            // (only that folder: a socket put elsewhere leaves its folder as it is).
            if dir.standardizedFileURL == AgentLink.folder.standardizedFileURL { chmod(dir.path, 0o700) }
            unlink(url.path)
            let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
            guard fd >= 0 else { throw LinkError.failed("couldn't make a socket") }
            var addr = try AgentLink.address(url.path)
            let bound = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
            guard bound == 0, listen(fd, 8) == 0 else {
                close(fd)
                throw LinkError.failed("couldn't listen at \(url.path): \(String(cString: strerror(errno)))")
            }
            chmod(url.path, 0o600)
            self.fd = fd
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in self?.accept() }
            source.setCancelHandler { close(fd) }
            source.resume()
            self.source = source
        }

        public func stop() {
            source?.cancel()
            source = nil
            fd = -1
            unlink(url.path)
        }

        private func accept() {
            let client = Darwin.accept(fd, nil, nil)
            guard client >= 0 else { return }
            var nosig: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &nosig, socklen_t(MemoryLayout<Int32>.size))
            let handle = self.handle
            let ioQueue = self.clientQueue
            // Read on the dedicated client queue, then finish asynchronously when `handle`
            // replies—never parking a GCD worker thread on a semaphore while a long tool runs.
            ioQueue.async {
                guard let line = AgentLink.readLine(client) else {
                    close(client)
                    return
                }
                let gate = Once()
                handle(line) { data in
                    guard gate.claim() else { return }
                    ioQueue.async {
                        defer { close(client) }
                        try? AgentLink.writeLine(client, data)
                    }
                }
            }
        }

        private final class Once: @unchecked Sendable {
            private let lock = NSLock()
            private var used = false
            func claim() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                if used { return false }
                used = true
                return true
            }
        }
    }

    // MARK: Lines

    static func address(_ path: String) throws -> sockaddr_un {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let room = MemoryLayout.size(ofValue: addr.sun_path)
        guard bytes.count < room else { throw LinkError.failed("the socket's path is too long: \(path)") }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        return addr
    }

    static func writeLine(_ fd: Int32, _ data: Data) throws {
        var bytes = [UInt8](data)
        bytes.append(UInt8(ascii: "\n"))
        var sent = 0
        while sent < bytes.count {
            let n = bytes[sent...].withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            guard n > 0 else { throw LinkError.failed("the connection closed") }
            sent += n
        }
    }

    /// Maximum bytes accepted for a single IPC message line (16 MiB) to prevent unbounded growth.
    public static let maxLineBytes = 16 * 1024 * 1024

    /// One line (without its newline), or nil if the connection closed, timed out, or exceeded `maxBytes`.
    static func readLine(_ fd: Int32, maxBytes: Int = maxLineBytes) -> Data? {
        var out = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let n = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            guard n > 0 else { return nil }
            if let end = buffer[0..<n].firstIndex(of: UInt8(ascii: "\n")) {
                guard out.count + end <= maxBytes else { return nil }
                out.append(contentsOf: buffer[0..<end])
                return out
            }
            guard out.count + n <= maxBytes else { return nil }
            out.append(contentsOf: buffer[0..<n])
        }
    }
}
