import AnimatorKit
@testable import DemoAnimatorApp
import XCTest

/// Whole scenes saved as templates, and the templates with lights and a camera of their own.
@MainActor
final class TemplateTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")
    private var mine: [SavedTemplate] = []

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("templates-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        setenv("DEMO_ANIMATOR_PRESETS_FILE", folder.appendingPathComponent("Presets.json").path, 1)
        mine = AppWide.shared.templates
        AppWide.shared.templates = []
    }

    override func tearDown() async throws {
        AppWide.shared.templates = mine
        unsetenv("DEMO_ANIMATOR_PRESETS_FILE")
        try? FileManager.default.removeItem(at: folder)
    }

    private func picture(_ name: String, _ width: Int, _ height: Int) throws -> URL {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = ThumbnailRenderer.placeholderScreen()
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let url = folder.appendingPathComponent(name + ".png")
        try XCTUnwrap(NSBitmapImageRep(cgImage: XCTUnwrap(ctx.makeImage())).representation(using: .png, properties: [:])).write(to: url)
        return url
    }

    private func project(_ seconds: Double, _ width: Int = 390, _ height: Int = 844) async throws -> AppModel {
        let model = AppModel()
        let footage = Footage.single(try picture(UUID().uuidString, width, height), duration: seconds)
        model.footage = footage
        model.sourceDuration = seconds
        model.preview.stillDuration = seconds
        let loaded = await model.preview.load(footage)
        XCTAssertTrue(loaded, model.preview.error ?? "")
        model.resetHistory()
        return model
    }

    func testATestCopyKeepsItsPresetsOutOfTheUsers() {
        let folder = URL(fileURLWithPath: "/a")
        for id in [nil, "com.sambulosenda.orbito"] { XCTAssertEqual(PresetLibrary.url(in: folder, bundleID: id).path, "/a/Presets.json") }
        XCTAssertEqual(PresetLibrary.url(in: folder, bundleID: "com.sambulosenda.orbito.qa").path, "/a/com.sambulosenda.orbito.qa/Presets.json")
    }

    func testALightIsWhereItsDotIs() {
        for (yaw, pitch) in [(-50, 35), (0, 0), (40, -20), (120, 30), (-90, 0), (0, 80)] as [(Float, Float)] {
            let back = LightPad.angles(at: LightPad.point(yaw: yaw, pitch: pitch))
            XCTAssertEqual(back.yaw, yaw, accuracy: 0.1)
            XCTAssertEqual(back.pitch, pitch, accuracy: 0.1)
        }
        let left = LightPad.point(yaw: -50, pitch: 35)
        XCTAssertTrue(left.x < 0 && left.y > 0)
        // Inside the ring a light never ends up behind, wherever it is dragged from.
        for a in stride(from: 0.0, to: 2 * .pi, by: 0.3) {
            let at = LightPad.angles(at: CGPoint(x: cos(a) * 0.5, y: sin(a) * 0.5))
            XCTAssertLessThan(abs(at.yaw), 90)
        }
    }

    func testANewLightIsPutInFrontOnTheEmptierSide() {
        XCTAssertEqual(SceneLight.across(from: []), 40)
        XCTAssertEqual(SceneLight.across(from: LightSetup.blinds.lights), 40)
        XCTAssertEqual(SceneLight.across(from: LightSetup.threePoint.lights), -40)
    }

    func testAWideDeviceGoesMostOfTheWayAcrossATallFrame() throws {
        let reel = try XCTUnwrap(Template.all.first { $0.name == "Night Reel" })
        XCTAssertEqual(reel.style(from: defaultStyle, aspect: .portrait).deviceScale, 0.64)
        XCTAssertEqual(reel.style(from: defaultStyle, aspect: .portrait, wideDevice: true).deviceScale, Template.wideInTall)
    }

    func testTimesKeepTheirDistanceFromTheNearerEnd() {
        XCTAssertEqual(SavedTemplate.fit(1, from: 10, to: 20), 1)
        XCTAssertEqual(SavedTemplate.fit(9, from: 10, to: 20), 19)
        XCTAssertEqual(SavedTemplate.fit(5, from: 10, to: 20), 10, accuracy: 1e-9)
        for (old, new) in [(10.0, 3.0), (3, 30), (0.5, 8), (12, 12)] {
            let times = stride(from: 0.0, through: 1, by: 0.05).map { SavedTemplate.fit($0 * old, from: old, to: new) }
            XCTAssertEqual(times.first ?? -1, 0, accuracy: 1e-9)
            XCTAssertEqual(times.last ?? -1, new, accuracy: 1e-9)
            XCTAssertTrue(zip(times, times.dropFirst()).allSatisfy { $0 < $1 }, "\(old) to \(new)")
        }
    }

    func testAWholeSceneGoesOnAnotherRecordingInOneStep() async throws {
        let from = try await project(10)
        from.style.lights = LightSetup.neon.lights
        from.style.realShadows = true
        from.style.stage = .none
        from.motion = .riseUp
        from.aspect = .portrait
        let backdrop = try picture("backdrop", 64, 64), logo = try picture("logo", 32, 32)
        (from.backgroundImage, from.backgroundMode) = (backdrop, .image)
        var a = Title(), again = Title(), sticker = Title()
        (a.text, a.start, a.duration, a.size) = ("Meet Acme", 0.5, 2, 0.11)
        (again.text, again.start, again.duration) = ("Meet Acme", 8, 2)
        (sticker.image, sticker.start, sticker.duration) = (logo, 1, 9)
        from.titles = [a, again, sticker]
        (from.cards.intro, from.cards.name, from.cards.tagline) = (true, "Acme", "Anvils")
        var push = CameraShot(kind: .keyframes, start: 6, duration: 4)
        push.hold = true
        from.shots = [push]
        from.setExit(.slide)

        let saved = try await from.saveTemplate(named: "Launch Film")
        let template = try XCTUnwrap(saved)
        XCTAssertEqual(AppWide.shared.templates, [template])
        XCTAssertTrue(FileManager.default.fileExists(atPath: TemplateStore.picture(of: template.id).path))
        // It has copies: the originals can go.
        try FileManager.default.removeItem(at: backdrop)
        try FileManager.default.removeItem(at: logo)
        func bare(_ t: SavedTemplate) -> SavedTemplate { var t = t; t.changeFiles { URL(fileURLWithPath: "/" + $0.lastPathComponent) }; return t }
        XCTAssertEqual(TemplateStore.load().map(bare), [bare(template)])

        let to = try await project(20)
        var words = Title()
        words.text = "Hello Bolt"
        to.titles = [words]
        to.cards.name = "Bolt"
        to.resetHistory()
        let before = to.snapshot
        to.apply(template)
        XCTAssertEqual(to.style.lights, from.style.lights)
        XCTAssertTrue(to.style.realShadows)
        XCTAssertEqual(to.motion, .riseUp)
        XCTAssertEqual(to.aspect, .portrait)
        XCTAssertEqual(to.backgroundMode, .image)
        XCTAssertTrue(FileManager.default.fileExists(atPath: to.backgroundImage?.path ?? ""))
        XCTAssertEqual(to.titles.filter { !$0.isPicture }.map(\.text), ["Hello Bolt", "Hello Bolt"])
        XCTAssertEqual(to.titles[0].size, 0.11)
        XCTAssertEqual(to.titles[1].start, 18, accuracy: 0.01)
        XCTAssertEqual(to.titles.filter(\.isPicture).count, 1)
        XCTAssertEqual([to.cards.name, to.cards.tagline], ["Bolt", "Anvils"])
        XCTAssertEqual(to.shots.count, 1)
        XCTAssertEqual(to.shots[0].start + to.shots[0].duration, 20, accuracy: 0.01)
        XCTAssertEqual(to.exitMove, .slide)
        // Again: nothing is doubled.
        to.apply(template)
        XCTAssertEqual(to.titles.count, 3)
        to.undo()
        to.undo()
        XCTAssertEqual(to.snapshot, before)

        // A phone's scene on a computer's recording leaves the computer.
        let mac = try await project(6, 1512, 982)
        mac.style.deviceSize = .laptop
        mac.apply(template)
        XCTAssertEqual(mac.style.deviceSize, .laptop)
        XCTAssertEqual(mac.style.lights, from.style.lights)
    }

    func testATemplateSentHasItsFilesInItAndReadsNoOthers() async throws {
        let from = try await project(8)
        (from.backgroundImage, from.backgroundMode) = (try picture("backdrop", 64, 64), .image)
        from.screenChrome.menuBar = true
        from.screenChrome.screenBackdropImage = try picture("desktop", 64, 40).path
        let made = try await from.saveTemplate(named: "Mine")
        let saved = try XCTUnwrap(made)
        let sent = try JSONEncoder().encode(PackedTemplate(saved))
        XCTAssertFalse(String(decoding: sent, as: UTF8.self).contains(NSUserName()), "a path of this Mac's went with it")
        try TemplateStore.delete(saved.id)
        let got = try JSONDecoder().decode(PackedTemplate.self, from: sent).unpack()
        XCTAssertNotEqual(got.id, saved.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(got.backgroundImage).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: TemplateStore.picture(of: got.id).path))
        XCTAssertTrue(try XCTUnwrap(got.screenChrome?.screenBackdropImage).hasPrefix(TemplateStore.folder(of: got.id).path))

        var sly = try JSONDecoder().decode(PackedTemplate.self, from: sent)
        sly.template.backgroundImage = URL(fileURLWithPath: "/etc/hosts")
        sly.template.style.deviceModel = "../../etc/hosts"
        sly.template.screenChrome?.screenBackdropImage = "/etc/hosts"
        sly.template.scene = SceneChoice(id: "../..")
        let safe = try sly.unpack()
        XCTAssertNil(safe.backgroundImage)
        XCTAssertEqual(safe.style.deviceModel, "")
        XCTAssertNil(safe.screenChrome?.screenBackdropImage)
        XCTAssertNil(safe.scene)

        // A name that climbs out of the folder it is unpacked in.
        for name in ["../../x.png", "..", "/", "", "a.b/../../c", "x.p/g", "x.\0", "x.averylongextension", "x"] {
            XCTAssertEqual(PackedTemplate.nameHere(name, number: 2), name == "../../x.png" ? "file-2.png" : "file-2", name)
        }
        XCTAssertEqual(PackedTemplate.nameHere("Song one.M4A", number: 1), "file-1.M4A")
        let climbs = try XCTUnwrap(URL(string: "file:///a/..%2F..%2Fx.png"))
        sly.template.backgroundImage = climbs
        sly.files[climbs.lastPathComponent] = try XCTUnwrap(sly.files.values.first)
        let image = try XCTUnwrap(try sly.unpack().backgroundImage)
        XCTAssertEqual(image.deletingLastPathComponent().lastPathComponent.count, 36, "in the template's own folder")
        XCTAssertEqual(image.pathExtension, "png")
        XCTAssertTrue(FileManager.default.fileExists(atPath: image.path))
    }

    func testATemplateWithWildNumbersDoesNoHarm() async throws {
        let from = try await project(8)
        from.shots = [CameraShot(kind: .zoomToArea, start: 1)]
        from.titles = [Title()]
        let made = try await from.saveTemplate(named: "Wild")
        var sent = PackedTemplate(try XCTUnwrap(made))
        sent.template.shots[0].rect = []
        sent.template.shots[0].duration = 1e300
        sent.template.titles[0].start = 1e300
        sent.template.length = -5
        let got = try JSONDecoder().decode(PackedTemplate.self, from: JSONEncoder().encode(sent)).unpack()
        XCTAssertEqual(got.shots[0].rect.count, 4)
        XCTAssertLessThanOrEqual(got.shots[0].duration, 86_400)
        XCTAssertLessThanOrEqual(got.titles[0].start, 86_400)
        XCTAssertGreaterThan(got.length, 0)
        let to = try await project(6)
        to.previewTemplate(got)
        to.previewTemplate(nil)
        to.apply(got)
        XCTAssertNotNil(try? JSONEncoder().encode(XCTUnwrap(to.projectFile(savedIn: nil))))
    }

    func testTheThumbnailsAreDrawnWithoutHoldingUpTheWindow() async throws {
        let model = try await project(6)
        model.presetStillsTask?.cancel()
        (model.templateImages, model.lookImages) = ([:], [:])
        let asked = ContinuousClock.now
        model.renderLooks()
        XCTAssertTrue(model.templateImages.isEmpty && model.lookImages.isEmpty, "they come after")
        XCTAssertLessThan(ContinuousClock.now - asked, .seconds(1))
        await model.presetStillsTask?.value
        XCTAssertEqual(Set(model.templateImages.keys), Set(Template.all.map(\.id)))
        XCTAssertTrue(Set(Look.all.map(\.id)).isSubset(of: model.lookImages.keys))
        // Drawn again, they keep their pictures until the new ones are there.
        model.renderLooks()
        XCTAssertEqual(model.templateImages.count, Template.all.count)
        model.presetStillsTask?.cancel()
    }

    func testAPictureKeptOutOfAProjectStaysOutOfItsCodeClipsMovieToo() async throws {
        let model = try await project(6)
        let (secret, movie) = (try picture("private", 40, 40), folder.appendingPathComponent("drawn.mov"))
        try FileManager.default.copyItem(at: try picture("frame", 40, 80), to: movie)
        let clip = CodeClip(name: "Card", source: "<img src=a.png>", controls: [], width: 80, height: 160, scale: 2, images: ["a.png": secret])
        model.codeClips[movie.lastPathComponent] = clip
        model.extraTracks = [DeviceTrack(url: movie, duration: 2, start: 0)]
        func paths(_ keep: Set<String>, _ current: URL? = nil) throws -> (copied: [String], kept: [String]) {
            let c = try model.packageContents(savedIn: nil, embedOthers: true, current: current, keepOutside: keep)
            return (c.copies.map(\.from.lastPathComponent), try ProjectFile.decode(c.json).keepOutside ?? [])
        }
        XCTAssertTrue(try paths([]).copied.contains("drawn.mov"))
        let out = try paths([secret.standardizedFileURL.path])
        XCTAssertFalse(out.copied.contains("drawn.mov") || out.copied.contains("private.png"), "\(out.copied)")
        XCTAssertTrue(out.kept.contains(movie.standardizedFileURL.path))
        // A movie that came in the package stays in it.
        XCTAssertTrue(try paths([secret.standardizedFileURL.path], folder).copied.contains("drawn.mov"))
    }

    func testAPictureAProjectNamesButDoesNotShowIsAskedAbout() async throws {
        let model = try await project(6)
        let (backdrop, logo) = (try picture("backdrop", 64, 64), try picture("logo", 64, 64))
        (model.backgroundImage, model.backgroundMode, model.cards.logo) = (backdrop, .gradient, logo)
        let file = try XCTUnwrap(model.projectFile(savedIn: nil))
        XCTAssertFalse(file.filesInUse.contains(backdrop) || file.filesInUse.contains(logo), "a save leaves them out")
        XCTAssertTrue(Set([backdrop, logo]).isSubset(of: model.filesNamed), "but either could be switched on")
    }

    func testDeletingATemplateLeavesItsPicturesToTheProjectsUsingIt() async throws {
        let from = try await project(8)
        (from.backgroundImage, from.backgroundMode) = (try picture("backdrop", 64, 64), .image)
        let made = try await from.saveTemplate(named: "Used")
        let saved = try XCTUnwrap(made)
        let to = try await project(6)
        to.apply(saved)
        try TemplateStore.delete(saved.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(to.backgroundImage).path))
        XCTAssertFalse(TemplateStore.load().contains { $0.id == saved.id })
        // One with nothing of its own goes altogether.
        from.backgroundMode = .auto
        let again = try await from.saveTemplate(named: "Plain")
        let plain = try XCTUnwrap(again)
        try TemplateStore.delete(plain.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: TemplateStore.folder(of: plain.id).path))
    }

    func testAWindowsTemplateKeepsAPhoneAndThePhonesKeepsTheWindow() async throws {
        let window = try await project(6, 1512, 982), phone = try await project(6)
        (window.style.deviceSize, window.style.screenOnly) = (.laptop, true)
        phone.style.deviceSize = .pro
        phone.style.screenOnly = false
        let a = window.template(named: "Window"), b = phone.template(named: "Phone")
        phone.apply(a)
        XCTAssertEqual(phone.style.deviceSize, .pro)
        XCTAssertFalse(phone.style.screenOnly)
        window.apply(b)
        XCTAssertEqual(window.style.deviceSize, .laptop)
        XCTAssertTrue(window.style.screenOnly)
        // A laptop's scene leaves a window a window too.
        let laptop = try await project(6, 1512, 982)
        (laptop.style.deviceSize, laptop.style.screenOnly) = (.laptop, false)
        window.apply(laptop.template(named: "Laptop"))
        XCTAssertTrue(window.style.screenOnly)
    }

    private func pair(_ layout: MultiDeviceLayout) async throws -> AppModel {
        let model = try await project(8)
        model.extraTracks = [DeviceTrack(url: try picture(UUID().uuidString, 390, 844), duration: 5, start: 0)]
        model.applyMultiDeviceLayout(layout)
        return model
    }

    func testASequencesTemplateStaysASequenceAndAPairsAPair() async throws {
        let sequence = try await pair(.sequence), together = try await pair(.sideBySide)
        let a = sequence.template(named: "Sequence"), b = together.template(named: "Pair")
        XCTAssertEqual(a.inSequence, true)
        XCTAssertNil(b.inSequence)
        let one = try await pair(.sideBySide)
        one.apply(a)
        XCTAssertGreaterThan(one.extraTracks[0].start, 0, "one after the other, not both in one place")
        XCTAssertNotNil(one.primaryVisibleEnd)
        let two = try await pair(.sequence)
        two.apply(b)
        XCTAssertEqual(two.extraTracks[0].start, 0)
        XCTAssertNil(two.primaryVisibleEnd)
        XCTAssertNotEqual(two.extraTracks[0].posX, 0)
    }

    func testADevicesClipsKeepTogetherInASequence() async throws {
        let model = try await project(8)
        var (a, b, c) = (DeviceTrack(url: try picture("a", 390, 844), duration: 3, start: 0),
                         DeviceTrack(url: try picture("b", 390, 844), duration: 3, start: 3),
                         DeviceTrack(url: try picture("c", 390, 844), duration: 4, start: 0))
        (b.lane, a.name, b.name, c.name) = (a.id, "a", "b", "c")
        model.extraTracks = [a, b, c]
        model.applyMultiDeviceLayout(.sequence)
        XCTAssertEqual(model.extraTracks.map(\.start), [8, 11, 14])
        XCTAssertEqual(model.extraTracks.map(\.duration), [3, 3, 4])
        XCTAssertEqual(model.extraTracks.map(\.enter), [.slide, nil, .slide])
        XCTAssertEqual(model.extraTracks.map(\.leave), [nil, .slide, nil])
        model.applyMultiDeviceLayout(.sideBySide)
        XCTAssertEqual(model.extraTracks.map(\.start), [0, 3, 0])
        // Another shape leaves the times of all of them alone.
        for i in 0..<2 { model.extraTracks[i].start += 2 }
        model.aspect = .portrait
        XCTAssertEqual(model.extraTracks.map(\.start), [2, 5, 0])
    }

    func testTheLayoutDevicesStandInIsFoundWhateverWasAskedForLast() async throws {
        let model = try await pair(.sideBySide)
        model.applyMultiDeviceLayout(.fan)
        model.undo()
        XCTAssertEqual(model.standingLayout(in: .landscape), .sideBySide)
        // On a desk, a size set by hand is the user's.
        let desk = try await pair(.ecosystemDesk)
        XCTAssertNotNil(desk.standingLayout(in: .landscape))
        desk.style.deviceScale *= 0.8
        XCTAssertNil(desk.standingLayout(in: .landscape))
    }

    func testATemplateDoneAgainIsStillTheTemplates() async throws {
        let model = try await project(8)
        let clay = try XCTUnwrap(Template.all.first { $0.style(from: defaultStyle, aspect: .landscape, wideDevice: false).clay })
        model.checkpoint()
        model.apply(clay)
        XCTAssertTrue(model.style.clay)
        model.undo()
        XCTAssertFalse(model.style.clay)
        model.redo()
        XCTAssertTrue(model.style.clay)
        XCTAssertFalse(model.styleBeforeTemplate.clay, "the next template takes it off again")
    }

    func testChangingACodeClipKeepsTheTrimAndNeverReplacesANewerOne() async throws {
        let model = try await project(8)
        func version(_ title: String) throws -> (clip: CodeClip, movie: URL) {
            var clip = first
            clip.values = ["title": .string(title)]
            let movie = folder.appendingPathComponent(clip.fileName)
            try FileManager.default.copyItem(at: try picture(UUID().uuidString, 390, 844), to: movie)
            return (clip, movie)
        }
        let control = CodeClip.Control(id: "title", type: .text, label: "Title", defaultValue: .string("One"))
        let first = CodeClip(name: "Card", source: "<p></p>", controls: [control], width: 390, height: 844, scale: 2, duration: 8)
        let (one, two, three) = (try version("a"), try version("b"), try version("c"))
        for v in [one, two, three] { model.register(v.clip) }
        await model.replaceFootageClips([FootageClip(url: one.movie, duration: 8)], keepingEdits: true)
        model.preview.setTrim(start: 1, end: 5)
        let changed = await model.changeCodeClip(one.clip, to: two.clip, movie: two.movie)
        XCTAssertTrue(changed)
        XCTAssertEqual(model.footage?.clips.map(\.url), [two.movie])
        XCTAssertEqual(model.preview.trimStart, 1, accuracy: 0.01)
        XCTAssertEqual(model.preview.trimEnd, 5, accuracy: 0.01)
        // Filmed from the first, it comes after the second is in: that one stays.
        let late = await model.changeCodeClip(one.clip, to: three.clip, movie: three.movie)
        XCTAssertFalse(late)
        XCTAssertEqual(model.footage?.clips.map(\.url), [two.movie])
    }

    func testASavedCodeClipWhosePictureChangedIsStillFound() async throws {
        let art = try picture("art", 40, 40)
        let clip = CodeClip(name: "Card", source: "<body><img src=a.png></body>", controls: [], width: 80, height: 160, scale: 2,
                            duration: 0.2, images: ["a.png": art])
        let movie = folder.appendingPathComponent(clip.fileName)
        try FileManager.default.copyItem(at: try picture("frame", 80, 160), to: movie)
        let saved = try await project(6)
        saved.register(clip)
        saved.extraTracks = [DeviceTrack(url: movie, duration: 0.2, start: 0)]
        let kept = try XCTUnwrap(saved.projectFile(savedIn: nil))
        XCTAssertEqual(kept.codeClips?.map(\.id), [clip.id])

        try FileManager.default.removeItem(at: art)
        _ = try picture("art", 60, 20)
        XCTAssertNotEqual(clip.fileName, movie.lastPathComponent, "another picture, another name")

        // Its movie is there: played as it is, and known for the clip it is, so it can be changed.
        var file = kept
        let model = try await project(6)
        await model.refilmCodeClips(&file, receivedFrom: nil)
        XCTAssertTrue(file.files.contains { $0.lastPathComponent == movie.lastPathComponent })
        XCTAssertEqual(model.codeClip(for: movie)?.id, clip.id)

        // Its movie is gone: filmed again, with the picture as it is now.
        try FileManager.default.removeItem(at: movie)
        defer {
            try? FileManager.default.removeItem(at: clip.movieURL)
            try? FileManager.default.removeItem(at: CodeClip.sidecarURL(forMovieNamed: clip.fileName))
        }
        file = kept
        let later = try await project(6)
        await later.refilmCodeClips(&file, receivedFrom: nil)
        XCTAssertFalse(file.files.contains { $0.lastPathComponent == movie.lastPathComponent })
        XCTAssertTrue(file.files.contains { $0.lastPathComponent == clip.fileName })
        XCTAssertTrue(FileManager.default.fileExists(atPath: clip.movieURL.path))
    }

    func testThePlayersTimeIsOfTheTrimmedVideo() async throws {
        let model = try await project(5)
        model.preview.setTrim(start: 1, end: 4)
        func reads(_ output: Bool) -> String? { TimeReadoutView(preview: model.preview, output: output).accessibilityValue() as? String }
        model.preview.seek(to: 2)
        XCTAssertEqual(reads(true), "\(formatTime(1)) of \(formatTime(3))")
        XCTAssertEqual(reads(true), ScrubberView(preview: model.preview).accessibilityValue() as? String)
        XCTAssertEqual(reads(false), "\(formatTime(2)) of \(formatTime(5))", "the ruler's, with the trimmed ends")
        model.preview.seek(to: 4.8)
        XCTAssertEqual(reads(true), "\(formatTime(3)) of \(formatTime(3))")
    }

    func testANewShapeKeepsWhenADeviceShowsAndItsTurn() async throws {
        let model = try await pair(.angledPair)
        XCTAssertNotNil(model.standingLayout(in: .landscape))
        model.extraTracks[0].start = 3
        model.extraTracks[0].enter = .slide
        model.extraTracks[0].linked = false
        model.extraTracks[0].yawDeg = 40
        let (x, y, scale) = (model.extraTracks[0].posX, model.extraTracks[0].posY, model.extraTracks[0].scale)
        let own = model.style.deviceYawDeg
        model.aspect = .portrait
        let t = model.extraTracks[0]
        XCTAssertEqual(t.start, 3)
        XCTAssertEqual(t.enter, .slide)
        XCTAssertFalse(t.linked)
        XCTAssertEqual(t.yawDeg, 40)
        XCTAssertFalse((t.posX, t.posY, t.scale) == (x, y, scale), "arranged again for the new shape")
        // One left as it was is what the layout makes of the new shape.
        let plain = try await pair(.angledPair)
        XCTAssertEqual(plain.style.deviceYawDeg, own)
        plain.aspect = .portrait
        let fresh = try await pair(.angledPair)
        fresh.aspect = .portrait
        fresh.applyMultiDeviceLayout(.angledPair)
        XCTAssertEqual(plain.extraTracks[0].yawDeg, fresh.extraTracks[0].yawDeg, accuracy: 0.01)
    }

    func testAHandPutOnAfterUndoingATemplateIsTheUsers() async throws {
        let model = try await project(8)
        func use(_ name: String) throws { model.apply(try XCTUnwrap(Template.all.first { $0.name == name })) }
        model.checkpoint()
        try use("In Hand")
        let hand = model.style.hand
        try XCTSkipIf(hand == 0, "the hand's files aren't built (tools/hands)")
        model.undo()
        XCTAssertEqual(model.style.hand, 0)
        model.style.hand = hand
        XCTAssertEqual(model.styleBeforeTemplate.hand, hand)
    }

    func testBuiltInTemplatesWithACameraFillTheVideo() {
        XCTAssertGreaterThanOrEqual(Template.all.count, 29)
        XCTAssertEqual(Set(Template.all.map(\.name)).count, Template.all.count)
        for template in Template.all where template.moves != nil {
            for length in [0.4, 2, 3.9, 6, 15, 60] {
                for computer in [false, true] {
                    let shots = template.shots(from: [], length: length, computer: computer)
                    var end = 0.0
                    for shot in shots {
                        XCTAssertEqual(shot.start, end, accuracy: 1e-6, template.name)
                        XCTAssertEqual(shot.keys.first?.at, 0)
                        XCTAssertEqual(shot.keys.last?.at, 1)
                        XCTAssertEqual(shot.keys.map(\.at), shot.keys.map(\.at).sorted())
                        end += shot.duration
                    }
                    XCTAssertEqual(end, length, accuracy: 1e-6, template.name)
                    XCTAssertEqual(Set(shots.flatMap(\.keys).map(\.id)).count, shots.flatMap(\.keys).count)
                }
            }
        }
    }

    func testOneTemplatesLightsHandAndClayDontStayForTheNext() async throws {
        let model = try await project(8)
        func use(_ name: String) throws { model.apply(try XCTUnwrap(Template.all.first { $0.name == name })) }
        try use("Neon")
        XCTAssertEqual(model.style.lights.count, 2)
        try use("Clay")
        XCTAssertTrue(model.style.clay)
        XCTAssertEqual(model.style.lights.count, 1)
        try use("In Hand")
        XCTAssertNotEqual(model.style.hand, 0)
        XCTAssertFalse(model.style.clay)
        try use("Showcase")
        XCTAssertEqual(model.style.hand, 0)
        XCTAssertTrue(model.style.lights.isEmpty)
        XCTAssertFalse(model.style.realShadows)
        // A hand of the user's own does.
        model.style.hand = Hands.Skin.dark.rawValue
        try use("In Hand")
        try use("Showcase")
        XCTAssertEqual(model.style.hand, Hands.Skin.dark.rawValue)
    }

    @MainActor
    func testACardsPictureShowsALaptopOpen() throws {
        var style = defaultStyle
        style.deviceSize = .laptopOled
        style.hand = Hands.Skin.medium.rawValue
        func picture(_ opens: Bool) throws -> Data {
            style.lidIntro = opens
            let r = ThumbnailRenderer(width: 120, height: 80)
            r.configure(poster: nil, palette: [], style: style)
            return try XCTUnwrap(r.image(.tiltSlide, at: 0.62)?.dataProvider?.data as Data?)
        }
        XCTAssertEqual(try picture(true), try picture(false))
    }

    func testTypingHasABarThatMovesAndSetsItsSpeed() async throws {
        let model = try await project(20)
        model.style.deviceSize = .laptopOled
        model.style.hand = Hands.Skin.medium.rawValue
        model.typing = [TypedText(text: "Hello there", start: 2)]
        let id = model.typing[0].id
        func bar() throws -> TimelineEvent {
            try XCTUnwrap(EventTrack.events(model, preview: model.preview).first { $0.kind == .typing })
        }
        let first = try bar()
        XCTAssertEqual(first.label, "Hello there")
        XCTAssertEqual(first.start, 2, accuracy: 1e-6)
        XCTAssertEqual(first.end, model.typing[0].end + TypedText.settle, accuracy: 1e-6)
        let long = first.end - first.start
        // Moved: later, as fast.
        EventTrack.setSpan(first, start: 5, end: 5 + long, model: model, preview: model.preview)
        XCTAssertEqual(model.typing[0].start, 5, accuracy: 1e-6)
        XCTAssertEqual(model.typing[0].rate, TypedText.defaultRate, accuracy: 1e-6)
        // Drawn out: slower, and it fills the bar.
        EventTrack.setSpan(try bar(), start: 5, end: 5 + long * 1.8, model: model, preview: model.preview)
        XCTAssertLessThan(model.typing[0].rate, TypedText.defaultRate)
        XCTAssertEqual(try bar().end, 5 + long * 1.8, accuracy: 1e-3)
        // Further than a hand types: it stays.
        let rate = model.typing[0].rate
        EventTrack.setSpan(try bar(), start: 5, end: 5 + long * 12, model: model, preview: model.preview)
        XCTAssertEqual(model.typing[0].rate, rate)
        XCTAssertEqual(model.typing[0].start, 5, accuracy: 1e-6)
        // A cut through it: still one bar as long as its typing, to move and to draw out.
        model.typing[0] = TypedText(text: "Hello there", start: 2)
        model.typing[0].id = id
        var cut = EditList(duration: 20)
        cut.cut(from: 2.5, to: 4)
        model.edits = cut
        XCTAssertEqual(try bar().end - bar().start, long, accuracy: 1e-6)
        XCTAssertTrue(try bar().movable)
        EventTrack.setSpan(try bar(), start: 2, end: 2 + long * 1.8, model: model, preview: model.preview)
        XCTAssertEqual(try bar().start, 2, accuracy: 1e-6)
        XCTAssertEqual(try bar().end, 2 + long * 1.8, accuracy: 1e-3)
        EventTrack.setSpan(try bar(), start: 6, end: 6 + long * 1.8, model: model, preview: model.preview)
        XCTAssertEqual(model.typing[0].start, 7.5, accuracy: 1e-6, "the recording's second, past the cut")
        model.edits = nil
        // What was typed in a recording stays where it was.
        model.typing.append(TypedText(recorded: [Keystroke(t: 12, keys: "⌘K")]))
        let recorded = try XCTUnwrap(EventTrack.events(model, preview: model.preview).last { $0.kind == .typing })
        XCTAssertFalse(recorded.movable)
        EventTrack.setSpan(recorded, start: 1, end: 2, model: model, preview: model.preview)
        XCTAssertEqual(model.typing[1].start, 12)
        model.select(.typing(id))
        XCTAssertEqual(model.lane(of: .typing(id)), .hand)
        model.deleteSelection()
        XCTAssertEqual(model.typing.count, 1)
        XCTAssertNil(model.selection)
        // No bar on a phone, where nothing is typed.
        model.style.deviceSize = .pro
        XCTAssertFalse(EventTrack.events(model, preview: model.preview).contains { $0.kind == .typing })
    }

    func testASavedTemplateBringsItsMusic() async throws {
        let song = FileManager.default.temporaryDirectory.appendingPathComponent("song-\(UUID().uuidString).m4a")
        try Data("song".utf8).write(to: song)
        defer { try? FileManager.default.removeItem(at: song) }
        let model = try await project(8)
        var clip = AudioClip(url: song)
        (clip.duration, clip.fadeOut) = (8, 1)
        model.audio.clips = [clip, AudioClip(url: song, lane: .voice)]
        let made = try await model.saveTemplate(named: "Scored")
        let saved = try XCTUnwrap(made)
        let kept = try XCTUnwrap(saved.music?.first)
        XCTAssertEqual(saved.music?.count, 1)
        XCTAssertNotEqual(kept.url, song)
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.url.path))
        // A longer video: the music goes to its end.
        let other = try await project(20)
        other.apply(saved)
        XCTAssertEqual(other.audio.clips.map(\.lane), [.music])
        XCTAssertEqual(other.audio.clips[0].duration ?? 0, 20, accuracy: 0.01)
        XCTAssertEqual(other.audio.clips[0].fadeOut, 1)
        // Its own music stays.
        other.audio.clips[0].url = song
        other.apply(saved)
        XCTAssertEqual(other.audio.clips.map(\.url), [song])
        // Sent to someone, it takes the music along.
        let there = try PackedTemplate(saved).unpack()
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(there.music?.first).url), Data("song".utf8))
        // One saved before music was kept still opens.
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
        old["music"] = nil
        XCTAssertNil(try JSONDecoder().decode(SavedTemplate.self, from: JSONSerialization.data(withJSONObject: old)).music)
    }

    func testASavedTemplatesHandGoesWithIt() async throws {
        let model = try await project(8)
        func use(_ name: String) throws { model.apply(try XCTUnwrap(Template.all.first { $0.name == name })) }
        try use("In Hand")
        let made = try await model.saveTemplate(named: "Held")
        let saved = try XCTUnwrap(made)
        // Neither while another is shown on the way past, nor once it is chosen.
        XCTAssertEqual(model.styleBeforeTemplate.hand, 0)
        try use("Showcase")
        model.lastTemplate = nil
        model.apply(saved)
        XCTAssertNotEqual(model.style.hand, 0)
        XCTAssertEqual(model.styleBeforeTemplate.hand, 0)
        try use("Neon")
        XCTAssertEqual(model.style.hand, 0)
        // Undone, and chosen again after.
        model.apply(saved)
        model.apply(saved)
        try use("Showcase")
        XCTAssertEqual(model.style.hand, 0)
    }

    func testAnAgentSavesAndUsesOne() async throws {
        let model = try await project(8)
        AgentBridge.shared.testModels = [model]
        defer { AgentBridge.shared.testModels = nil }
        func call(_ args: [String: Any]) async throws -> [String: Any] {
            let all = args.merging(["project": "live:\(model.agentID)"]) { a, _ in a }
            let reply = await AgentBridge.shared.answer(try JSONSerialization.data(withJSONObject: ["op": "set_style", "args": all, "agent": "Claude"]))
            return try XCTUnwrap(try JSONSerialization.jsonObject(with: reply) as? [String: Any])
        }
        let saved = try await call(["template": "Neon", "save_template": "House Style"])
        XCTAssertEqual((saved["result"] as? [String: Any])?["saved_template"] as? String, "House Style", "\(saved)")
        let taken = try await call(["save_template": "house style"])
        XCTAssertEqual(taken["ok"] as? Bool, false)
        _ = try await call(["template": "Showcase"])
        XCTAssertTrue(model.style.lights.isEmpty)
        let back = try await call(["template": "House Style"])
        XCTAssertEqual(back["ok"] as? Bool, true, "\(back)")
        XCTAssertEqual(model.style.lights.count, 2)
        let none = try await call(["template": "Nothing"])
        XCTAssertTrue("\(none)".contains("House Style"), "\(none)")
    }

    /// Writes stills of the templates to look at: TEMPLATE_STILLS=<folder>, with TEMPLATE_SCREEN and TEMPLATE_MAC the
    /// screenshots to use, TEMPLATE_NAMES to do some of them.
    func testStills() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let out = env["TEMPLATE_STILLS"] else { throw XCTSkip("no TEMPLATE_STILLS") }
        for (kind, file) in [("phone", env["TEMPLATE_SCREEN"]), ("mac", env["TEMPLATE_MAC"])] {
            guard let file else { continue }
            let footage = Footage.single(URL(fileURLWithPath: file), duration: 8)
            for template in Template.all where env["TEMPLATE_NAMES"].map({ $0.contains(template.name) }) ?? (template.own != nil || template.moves != nil) {
                let model = AppModel()
                model.footage = footage
                model.sourceDuration = 8
                model.preview.stillDuration = 8
                _ = await model.preview.load(footage)
                if kind == "mac" { model.style.deviceSize = .laptopOled }
                var words = Title()
                words.text = "Plan your week"
                if template.headline { model.titles = [words] }
                model.apply(template, cardName: "Acme")
                let stills = try await FrameStills(footage: footage, options: model.stillOptions())
                let wide = model.aspect.isWide()
                for (i, image) in try stills.images(at: [1.2, 3.4, 5, 7.6], width: wide ? 640 : 204, height: 360).enumerated() {
                    try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                        .write(to: URL(fileURLWithPath: out).appendingPathComponent("\(kind)-\(template.name)-\(i).png"))
                }
            }
        }
    }
}
