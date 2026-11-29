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

    func testALinkInMediaToAFileElsewhereIsNotFollowed() throws {
        let folder = try scratchFolder(self)
        let private_ = folder.appendingPathComponent("Private.mov")
        try Data("someone else's".utf8).write(to: private_)
        let project = folder.appendingPathComponent("Sent.orbito")
        try ProjectPackage.write(json: Data("{}".utf8), copies: [], to: project)
        let media = project.appendingPathComponent("Media")
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: media.appendingPathComponent("Take.mov"), withDestinationURL: private_)
        XCTAssertTrue(ProjectPackage.packagedURLs(["/x/Take.mov": "Media/Take.mov"], in: project).isEmpty)
        XCTAssertFalse(ProjectPackage.isEmbeddable(media.appendingPathComponent("Take.mov")))
    }

    func testOnlyItsOwnPackageIsInside() throws {
        let folder = try scratchFolder(self)
        let movies = folder.appendingPathComponent("Movies", isDirectory: true)
        try FileManager.default.createDirectory(at: movies, withIntermediateDirectories: true)
        let private_ = movies.appendingPathComponent("Private.mov")
        try Data("x".utf8).write(to: private_)
        let mine = folder.appendingPathComponent("Mine.orbito")
        try ProjectPackage.write(json: Data("{}".utf8), copies: [.init(from: private_, name: "Take.mov")], to: mine)
        XCTAssertTrue(ProjectPackage.isInside(mine.appendingPathComponent("Media/Take.mov"), package: mine))

        // Another of your packages isn't this one's.
        let received = folder.appendingPathComponent("Received.orbito")
        try ProjectPackage.write(json: Data("{}".utf8), copies: [], to: received)
        XCTAssertFalse(ProjectPackage.isInside(mine.appendingPathComponent("Media/Take.mov"), package: received))

        // A Media folder that links to a folder elsewhere isn't inside, though its path says so.
        try FileManager.default.createSymbolicLink(at: received.appendingPathComponent("Media"), withDestinationURL: movies)
        let throughLink = received.appendingPathComponent("Media/Private.mov")
        XCTAssertTrue(ProjectPackage.isInsidePackage(throughLink))
        XCTAssertFalse(ProjectPackage.isInside(throughLink, package: received))
    }

    func testOnlyRecordingsSoundsAndPicturesAreCopiedIn() throws {
        let folder = try scratchFolder(self)
        let movie = folder.appendingPathComponent("Take.mov"), picture = folder.appendingPathComponent("Logo.png")
        let sound = folder.appendingPathComponent("Song.m4a"), key = folder.appendingPathComponent("id_rsa")
        let notes = folder.appendingPathComponent("Notes.txt")
        for url in [movie, picture, sound, key, notes] { try Data("x".utf8).write(to: url) }
        XCTAssertTrue(ProjectPackage.isEmbeddable(movie))
        XCTAssertTrue(ProjectPackage.isEmbeddable(picture))
        XCTAssertTrue(ProjectPackage.isEmbeddable(sound))
        XCTAssertFalse(ProjectPackage.isEmbeddable(key))
        XCTAssertFalse(ProjectPackage.isEmbeddable(notes))
        XCTAssertFalse(ProjectPackage.isEmbeddable(folder))

        let project = folder.appendingPathComponent("Demo.orbito")
        try ProjectPackage.write(json: Data("{}".utf8), copies: [.init(from: movie, name: "Take.mov"), .init(from: key, name: "id_rsa")], to: project)
        let copied = try FileManager.default.contentsOfDirectory(atPath: project.appendingPathComponent("Media").path)
        XCTAssertEqual(copied, ["Take.mov"])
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
