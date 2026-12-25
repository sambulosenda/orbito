import AnimatorBindings
import CryptoKit
import XCTest
@testable import AnimatorKit

final class RoomTests: XCTestCase {
    private func point(_ name: String, at value: String) {
        let was = ProcessInfo.processInfo.environment[name]
        setenv(name, value, 1)
        addTeardownBlock { if let was { setenv(name, was, 1) } else { unsetenv(name) } }
    }

    private func file(_ name: String, _ text: String, in folder: URL) throws -> PackFile {
        let data = Data(text.utf8)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent(name))
        return PackFile(name: name, bytes: data.count, sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
    }

    /// A name no room has, so the test neither uses nor leaves anything of the rooms on this Mac.
    private func made() -> String {
        let room = "test-\(UUID().uuidString.prefix(8).lowercased())"
        addTeardownBlock { try? FileManager.default.removeItem(at: Rooms.folder.appendingPathComponent(room)) }
        return room
    }

    func testARoomIsDownloadedOnceWholeAndChecked() async throws {
        let (site, room) = (try scratchFolder(self), made())
        point("ORBITO_ROOMS_URL", at: site.absoluteString)
        let files = [try file("stage.bin", "mesh", in: site.appendingPathComponent(room)), try file("atlas_0.jpg", "light", in: site.appendingPathComponent(room))]

        // One that isn't what the app's list says is turned away, with nothing left behind.
        let wrong = [files[0], PackFile(name: "atlas_0.jpg", bytes: 5, sha256: String(repeating: "0", count: 64))]
        do {
            try await Rooms.fetch(room, files: wrong)
            XCTFail("a damaged file was accepted")
        } catch { XCTAssertTrue("\(error)".contains("damaged"), "\(error)") }
        XCTAssertFalse(Rooms.isInstalled(room))
        let left = try FileManager.default.contentsOfDirectory(atPath: Rooms.folder.path).filter { $0.hasPrefix(".incoming") }
        XCTAssertEqual(left, [])

        // Two that want it at once both get it.
        async let one: Void = Rooms.fetch(room, files: files)
        async let two: Void = Rooms.fetch(room, files: files)
        _ = try await (one, two)
        XCTAssertTrue(Rooms.isInstalled(room))
        // Here already, it isn't asked for again.
        try FileManager.default.removeItem(at: site.appendingPathComponent(room))
        try await Rooms.fetch(room, files: files)
    }

    /// Another process (the command line tool) can get the same room here first, and be reading it.
    func testARoomSomeoneElseBroughtMeanwhileIsLeftAlone() async throws {
        let site = try scratchFolder(self), root = try scratchFolder(self)
        let files = [try file("stage.bin", "mesh", in: site)]
        let there = root.appendingPathComponent("room")
        func number() throws -> Int? { try FileManager.default.attributesOfItem(atPath: there.path)[.systemFileNumber] as? Int }
        func fetch() async throws { try await PackDownload.fetch(files, from: site, to: there, in: root, session: .shared, progress: nil) }
        _ = try file("stage.bin", "mesh", in: there)
        let first = try number()
        try await fetch()
        XCTAssertEqual(try number(), first)
        // A damaged one is replaced.
        _ = try file("stage.bin", "mush", in: there)
        try await fetch()
        XCTAssertNotEqual(try number(), first)
        XCTAssertEqual(try String(contentsOf: there.appendingPathComponent("stage.bin"), encoding: .utf8), "mesh")
    }

    func testARoomThatCantComeSaysWhatToDo() async throws {
        point("ORBITO_ROOMS_URL", at: try scratchFolder(self).appendingPathComponent("nowhere").absoluteString)
        do {
            try await Rooms.fetch(made(), files: [PackFile(name: "stage.bin", bytes: 4, sha256: "")])
            XCTFail("it came from nowhere")
        } catch { XCTAssertTrue("\(error)".contains("turn off Photoreal Room"), "\(error)") }
    }

    func testEveryDeskHasItsTwoRooms() {
        for stage in Stage.allCases where stage != .none {
            for kind in ["phone", "desk"] {
                let files = Rooms.files["\(stage.id)-\(kind)"] ?? []
                XCTAssertTrue(files.contains { $0.name == "stage.bin" } && files.contains { $0.name == "env.hdr" }, "\(stage.id)-\(kind)")
                XCTAssertTrue(files.allSatisfy { PackDownload.isFileName($0.name) && $0.sha256.count == 64 && $0.bytes > 0 })
            }
        }
        XCTAssertEqual(Rooms.files.count, 12)
    }

    /// A project made before the rooms keeps its drawn desk; a new one keeps its room; one with no
    /// desk gets the room when it's given one.
    func testAnOlderProjectsDeskStaysAsItWas() throws {
        var s = defaultStyle
        XCTAssertTrue(s.stageRoom)
        s.stage = .oak
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any])
        func read() throws -> Style { try JSONDecoder().decode(Style.self, from: JSONSerialization.data(withJSONObject: json)) }
        XCTAssertTrue(try read().stageRoom)
        json["stageRoom"] = nil
        XCTAssertFalse(try read().stageRoom)
        XCTAssertFalse(try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(read())).stageRoom, "and once saved again")
        json["stage"] = nil
        XCTAssertTrue(try read().stageRoom)
    }

    /// The renderer says which room it's missing, and only when it wants one.
    func testTheRendererNamesTheRoomItIsMissing() throws {
        DeviceModels.configure()
        var settings = defaultRenderSettings(width: 64, height: 64, screenAspect: 0.46)
        settings.style.stage = .oak
        settings.style.deviceSize = .pro
        let r = try FrameRenderer(settings: settings)
        try XCTSkipIf(Rooms.isInstalled("oak-phone"), "the room is on this Mac")
        XCTAssertEqual(r.missingRoom(), "oak-phone")
        settings.style.stageRoom = false
        r.setStyle(style: settings.style)
        XCTAssertNil(r.missingRoom())
    }

    /// A video is never drawn with another desk in place of a room that can't be had.
    func testAnExportWithoutItsRoomStopsAndSaysSo() async throws {
        try XCTSkipIf(Rooms.isInstalled("oak-phone"), "the room is on this Mac")
        let folder = try scratchFolder(self)
        point("ORBITO_ROOMS_URL", at: folder.appendingPathComponent("nowhere").absoluteString)
        let (still, out) = (folder.appendingPathComponent("a.png"), folder.appendingPathComponent("o.png"))
        try writePNG(testImage(width: 390, height: 844), to: still)
        var options = ExportOptions()
        options.style.stage = .oak
        options.style.deviceSize = .pro
        do {
            _ = try await Exporter().export(input: still, output: out, options: options)
            XCTFail("exported without the room")
        } catch { XCTAssertTrue("\(error)".contains("Photoreal Room"), "\(error)") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: out.path))
        options.style.stageRoom = false
        _ = try await Exporter().export(input: still, output: out, options: options)
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.path))
    }
}
