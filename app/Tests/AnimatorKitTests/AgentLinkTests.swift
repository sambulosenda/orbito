@testable import AnimatorKit
import XCTest

/// The line between the agent server and the app (AgentLink): a request goes over, its reply
/// comes back, refusals arrive as refusals, and nothing listening says so.
final class AgentLinkTests: XCTestCase {
    private func socket() -> URL {
        // Short: a socket's path has to fit in 104 bytes.
        URL(fileURLWithPath: "/tmp/orbito-link-\(UUID().uuidString.prefix(8)).sock")
    }

    func testARequestGetsItsReply() throws {
        let url = socket()
        let server = AgentLink.Server(url: url) { line, reply in
            let request = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] ?? [:]
            let args = request["args"] as? [String: Any] ?? [:]
            let result: [String: Any] = ["op": request["op"] ?? "", "agent": request["agent"] ?? "", "echo": args["word"] ?? ""]
            reply(try! JSONSerialization.data(withJSONObject: ["ok": true, "result": result]))
        }
        try server.start()
        defer { server.stop() }
        let r = try AgentLink.call("status", args: ["word": String(repeating: "long ", count: 30_000)], agent: "Claude", socket: url)
        XCTAssertEqual(r["op"] as? String, "status")
        XCTAssertEqual(r["agent"] as? String, "Claude")
        XCTAssertEqual((r["echo"] as? String)?.count, 150_000, "a reply longer than one read comes back whole")
        // Only this user can reach it.
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
    }

    func testARefusalComesBackAsOne() throws {
        let url = socket()
        let server = AgentLink.Server(url: url) { _, reply in
            reply(Data(#"{"ok":false,"code":"USER_EDITED_SINCE","error":"theirs"}"#.utf8))
        }
        try server.start()
        defer { server.stop() }
        XCTAssertThrowsError(try AgentLink.call("undo", socket: url)) { error in
            guard case AgentLink.LinkError.refused(let code, let message) = error else { return XCTFail("\(error)") }
            XCTAssertEqual(code, "USER_EDITED_SINCE")
            XCTAssertEqual(message, "theirs")
        }
    }

    func testNothingListeningMeansNotRunning() {
        XCTAssertThrowsError(try AgentLink.call("status", socket: socket())) { error in
            guard case AgentLink.LinkError.notRunning = error else { return XCTFail("\(error)") }
        }
    }

    /// Requests one after another, each answered later on another thread, as the app answers.
    func testRequestsAnsweredLaterOnAnotherThread() throws {
        let url = socket()
        let server = AgentLink.Server(url: url) { line, reply in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) {
                let request = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] ?? [:]
                reply(try! JSONSerialization.data(withJSONObject: ["ok": true, "result": ["n": (request["args"] as? [String: Any])?["n"] ?? 0]]))
            }
        }
        try server.start()
        defer { server.stop() }
        for n in 0..<5 {
            XCTAssertEqual((try AgentLink.call("x", args: ["n": n], socket: url)["n"] as? Int), n)
        }
    }

    /// Concurrent slow requests all complete without blocking each other or exhausting GCD threads.
    func testConcurrentSlowRequestsDoNotDeadlock() throws {
        let url = socket()
        let server = AgentLink.Server(url: url) { line, reply in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.04) {
                let request = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] ?? [:]
                let n = (request["args"] as? [String: Any])?["n"] ?? -1
                reply(try! JSONSerialization.data(withJSONObject: ["ok": true, "result": ["n": n]]))
            }
        }
        try server.start()
        defer { server.stop() }

        let group = DispatchGroup()
        let lock = NSLock()
        var results: [Int: Int] = [:]
        var errors: [Error] = []

        for n in 0..<8 {
            group.enter()
            DispatchQueue.global().async {
                defer { group.leave() }
                do {
                    let r = try AgentLink.call("concurrent", args: ["n": n], socket: url)
                    lock.lock()
                    results[n] = r["n"] as? Int
                    lock.unlock()
                } catch {
                    lock.lock()
                    errors.append(error)
                    lock.unlock()
                }
            }
        }
        XCTAssertEqual(group.wait(timeout: .now() + 5), .success)
        XCTAssertTrue(errors.isEmpty, "unexpected errors: \(errors)")
        for n in 0..<8 {
            XCTAssertEqual(results[n], n)
        }
    }

    /// Oversized lines are rejected instead of growing memory without bound.
    func testReadLineRejectsPayloadOverLimit() throws {
        var fds: [Int32] = [0, 0]
        XCTAssertEqual(pipe(&fds), 0)
        defer { close(fds[0]); close(fds[1]) }

        let payload = Data(repeating: UInt8(ascii: "a"), count: 256) + Data([UInt8(ascii: "\n")])
        payload.withUnsafeBytes { raw in
            _ = Darwin.write(fds[1], raw.baseAddress, raw.count)
        }
        XCTAssertNil(AgentLink.readLine(fds[0], maxBytes: 128))
    }
}
