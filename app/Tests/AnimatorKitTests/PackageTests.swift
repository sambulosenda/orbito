import AnimatorKit
import XCTest

/// `.orbito` packages: Project.json and copies of the media, found again wherever the package goes.
final class PackageTests: XCTestCase {
    func testAPackageFindsItsCopiesAfterItMoves() throws {
        let folder = try scratchFolder(self)
        let recording = folder.appendingPathComponent("Take.mov")
        try Data("not really a movie".utf8).write(to: recording)

        let project = folder.appendingPathComponent("Demo.orbito")
        let json = Data(#"{"video": "\#(recording.path)"}"#.utf8)
        try ProjectPackage.write(json: json, copies: [.init(from: recording, name: "Take.mov")], to: project)
        XCTAssertTrue(ProjectPackage.isPackage(project))
        XCTAssertEqual(ProjectPackage.jsonURL(for: project).lastPathComponent, "Project.json")
        XCTAssertEqual(try Data(contentsOf: project.appendingPathComponent("Media/Take.mov")), try Data(contentsOf: recording))

        // Moved to another folder, with the original recording gone: the copy is what's found.
        let elsewhere = folder.appendingPathComponent("Sent", isDirectory: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        let moved = elsewhere.appendingPathComponent("Demo.orbito")
        try FileManager.default.moveItem(at: project, to: moved)
        try FileManager.default.removeItem(at: recording)
        let found = ProjectPackage.packagedURLs([recording.path: "Media/Take.mov"], in: moved)
        XCTAssertEqual(found[recording.path]?.path, moved.appendingPathComponent("Media/Take.mov").standardizedFileURL.path)
        XCTAssertTrue(ProjectPackage.isInsidePackage(found[recording.path]!))
        XCTAssertFalse(ProjectPackage.isInsidePackage(recording))
    }

    func testAPackageNeverPointsOutsideItself() throws {
        let folder = try scratchFolder(self)
        let secret = folder.appendingPathComponent("secret.txt")
        try Data("x".utf8).write(to: secret)
        let project = folder.appendingPathComponent("Demo.orbito")
        try ProjectPackage.write(json: Data("{}".utf8), copies: [], to: project)
        XCTAssertTrue(ProjectPackage.packagedURLs(["/a.mov": "../secret.txt"], in: project).isEmpty)
    }

    func testAProjectFromBeforePackagesIsItsOwnJSON() throws {
        let folder = try scratchFolder(self)
        let old = folder.appendingPathComponent("Old.orbito")
        try Data("{}".utf8).write(to: old)
        XCTAssertFalse(ProjectPackage.isPackage(old))
        XCTAssertEqual(ProjectPackage.jsonURL(for: old), old)
    }

    func testTwoFilesOfTheSameNameGetTwoNames() {
        var used = Set<String>()
        XCTAssertEqual(ProjectPackage.uniqueName("Take.mov", used: &used), "Take.mov")
        XCTAssertEqual(ProjectPackage.uniqueName("take.mov", used: &used), "take 2.mov")
        XCTAssertEqual(ProjectPackage.uniqueName("Take.mov", used: &used), "Take 3.mov")
        XCTAssertEqual(ProjectPackage.uniqueName("Logo", used: &used), "Logo")
    }
}
