import AVFoundation
import AnimatorBindings
import AnimatorKit
import ImageIO
import Network
import XCTest

/// Code clips: pages filmed on a clock of their own. The traps: a frame that differs from one
/// filming to the next, a page error that slips through as a blank clip, a changed value that
/// keeps the old movie, and a movie that can't be told for a code clip by its name.
final class CodeClipTests: XCTestCase {
    private func clip(_ body: String, duration: Double = 1, controls: [CodeClip.Control]? = nil, values: [String: CodeClip.Value] = [:]) -> CodeClip {
        CodeClip(name: "Test Clip", source: "<!doctype html><html><head><style>html,body{margin:0;width:100%;height:100%}</style></head><body>\(body)</body></html>",
                 controls: controls ?? [CodeClip.Control(id: "title", type: .text, label: "Title", defaultValue: .string("Hello"))],
                 values: values, width: 120, height: 240, scale: 2, fps: 25, duration: duration)
    }

    func testTheMovieIsNamedForEverythingThatMakesIt() {
        let a = clip("<p>hi</p>")
        var b = a
        XCTAssertEqual(a.fileName, b.fileName)
        b.values["title"] = .string("Changed")
        XCTAssertNotEqual(a.stamp, b.stamp, "a new value must make a new movie")
        var c = a
        c.source += " "
        XCTAssertNotEqual(a.stamp, c.stamp)
        // The same value as the default makes the same movie as none set.
        var d = a
        d.values["title"] = .string("Hello")
        XCTAssertEqual(a.stamp, d.stamp)

        let parts = CodeClip.parts(ofFileNamed: a.fileName)
        XCTAssertEqual(parts?.stamp, a.stamp)
        XCTAssertEqual(parts?.id, String(a.id.uuidString.lowercased().prefix(8)))
        XCTAssertNil(CodeClip.parts(ofFileNamed: "Screen Recording 2026-12-11 at 10.00.00.mov"))
        XCTAssertNil(CodeClip.parts(ofFileNamed: "x 1a2b3c4d-0123456789ab.mp4"))
    }

    func testValuesAreFittedToTheirControls() {
        let n = CodeClip.Control(id: "speed", type: .number, label: "Speed", defaultValue: .number(1), min: 0, max: 2)
        XCTAssertEqual(n.fitted(.number(5)), .number(2))
        XCTAssertNil(n.fitted(.string("fast")))
        let c = CodeClip.Control(id: "accent", type: .color, label: "Accent", defaultValue: .string("#FF00AA"))
        XCTAssertEqual(c.fitted(.string("#abc")), .string("#AABBCC"))
        XCTAssertNil(c.fitted(.string("pink")))
        let choice = CodeClip.Control(id: "mode", type: .choice, label: "Mode", defaultValue: .string("dark"), options: ["dark", "light"])
        XCTAssertNil(choice.fitted(.string("sepia")))
        XCTAssertEqual(CodeClip.Value(json: NSNumber(value: true), for: .toggle), .bool(true))
        XCTAssertEqual(CodeClip.Value(json: NSNumber(value: 3), for: .number), .number(3))
        XCTAssertNil(CodeClip.Value(json: NSNumber(value: true), for: .number), "a switch isn't a number")
    }

    func testANumbersSliderHasARangeWhateverBoundsItHas() {
        func number(_ lo: Double?, _ hi: Double?, step: Double? = nil) -> CodeClip.Control {
            CodeClip.Control(id: "n", type: .number, label: "N", defaultValue: .number(0), min: lo, max: hi, step: step)
        }
        XCTAssertEqual(number(nil, -1).range(around: -2), -3 ... -1)
        XCTAssertEqual(number(nil, 10).range(around: 4), 0...10)
        XCTAssertEqual(number(5, nil).range(around: 6), 5...12)
        XCTAssertTrue(number(nil, nil).range(around: -4).contains(-4))
        XCTAssertEqual(number(0, 100, step: 60).stepped(100), .number(100), "not past its end")
        XCTAssertEqual(number(0, 100, step: 60).stepped(50), .number(60))
    }

    func testAClipSurvivesSavingAsJSON() throws {
        var a = clip("<p>hi</p>")
        a.values["title"] = .string("Saved")
        let back = try JSONDecoder().decode(CodeClip.self, from: try JSONEncoder().encode(a))
        XCTAssertEqual(back, a)
        XCTAssertEqual(back.stamp, a.stamp)
    }

    @MainActor
    func testFramesFollowTheClipsOwnClockAndTheControls() async throws {
        // Red for the first half second, then the colour the control gives; the width of the bar
        // follows time; a CSS animation is held at the clip's time.
        let page = """
        <div id=bar style="position:absolute;left:0;top:0;height:10px;background:#00ff00"></div>
        <div id=box style="position:absolute;left:0;top:20px;width:60px;height:30px;background:red"></div>
        <div id=spin style="position:absolute;left:0;top:60px;width:60px;height:30px;background:#0000ff;animation:fade 1s linear forwards"></div>
        <style>@keyframes fade { from { opacity: 1 } to { opacity: 0 } }</style>
        <script>
          setTimeout(() => { document.getElementById('box').style.background = orbito.controls.accent; }, 500);
          function render(t) { document.getElementById('bar').style.width = (t * 60) + 'px'; }
        </script>
        """
        let c = clip(page, controls: [CodeClip.Control(id: "accent", type: .color, label: "Accent", defaultValue: .string("#FFFF00"))])
        let (frames, _) = try await CodeClipRenderer.frames(c, at: [0.2, 0.8])
        if let dir = ProcessInfo.processInfo.environment["CODECLIP_DUMP"] {
            for (i, f) in frames.enumerated() {
                let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: dir + "/frame\(i).png") as CFURL, "public.png" as CFString, 1, nil)!
                CGImageDestinationAddImage(d, f, nil); CGImageDestinationFinalize(d)
            }
        }
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames[0].width, 120)
        XCTAssertEqual(frames[0].height, 240)
        func px(_ img: CGImage, _ x: Int, _ y: Int) -> (Int, Int, Int) {
            var p = [UInt8](repeating: 0, count: 4)
            let ctx = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
            return (Int(p[0]), Int(p[1]), Int(p[2]))
        }
        // The box: red, then yellow (the control's colour) after the timer at 0.5 s.
        XCTAssertGreaterThan(px(frames[0], 30, 70).0, 200)
        XCTAssertLessThan(px(frames[0], 30, 70).1, 60)
        XCTAssertGreaterThan(px(frames[1], 30, 70).1, 200, "the timer ran on the clip's clock")
        // The bar: 0.2 × 60 CSS px = 12 CSS px = 24 px wide at 0.2 s; 48 CSS px = 96 px at 0.8 s.
        XCTAssertLessThan(px(frames[0], 20, 10).0, 60, "green")
        XCTAssertGreaterThan(px(frames[0], 40, 10).0, 200, "white past the bar's end")
        XCTAssertLessThan(px(frames[1], 90, 10).0, 60)
        // The fade: mostly blue at 0.2 s, mostly gone at 0.8 s.
        XCTAssertLessThan(px(frames[0], 30, 150).0, 100, "mostly blue")
        XCTAssertGreaterThan(px(frames[1], 30, 150).0, 180, "mostly faded to white")

        // The same time draws the same frame again.
        let (again, _) = try await CodeClipRenderer.frames(c, at: [0.8])
        XCTAssertEqual(px(again[0], 30, 70).1, px(frames[1], 30, 70).1)
        XCTAssertEqual(px(again[0], 90, 10).0, px(frames[1], 90, 10).0)
        XCTAssertEqual(px(again[0], 30, 150).0, px(frames[1], 30, 150).0)
    }

    @MainActor
    func testEachFrameIsDrawnOnce() async throws {
        let c = clip("<script>let n = 0; function render(t) { n += 1; console.log('drawn ' + n + ' at ' + t.toFixed(2)); }</script>")
        let out = try await CodeClipRenderer.frames(c, at: [0, 0.04, 0.04])
        XCTAssertEqual(out.images.count, 3)
        XCTAssertEqual(out.log.filter { $0.contains("drawn") }.count, 2, "\(out.log)")
    }

    @MainActor
    func testAPageErrorIsReportedWithItsLine() async throws {
        let c = clip("<script>\nfunction render(t) { if (t > 0.3) nope(); }\n</script>")
        do {
            _ = try await CodeClipRenderer.frames(c, at: [0.5])
            XCTFail("the error should be reported")
        } catch let e as CodeClipRenderer.PageError {
            XCTAssertTrue(e.description.contains("nope"), e.description)
        }
    }

    func testAClipKeepsItsMovieWhenItsPicturesMove() throws {
        // Saving a project moves the pictures into its package.
        let folder = try scratchFolder(self)
        let here = folder.appendingPathComponent("cover.png"), there = folder.appendingPathComponent("cover 2.png")
        try Data("one".utf8).write(to: here)
        try FileManager.default.copyItem(at: here, to: there)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1000)], ofItemAtPath: there.path)
        var a = clip("<img src=cover.png>", controls: [CodeClip.Control(id: "art", type: .image, label: "Art", defaultValue: .string(here.path))])
        a.images = ["cover.png": here]
        var file = ProjectFile(video: "/tmp/a.mov", motion: .static, aspect: .landscape, backgroundMode: .gradient,
                               color1: Rgb(r: 0, g: 0, b: 0), color2: Rgb(r: 0, g: 0, b: 0), style: defaultStyle, audio: AudioSettings(),
                               titles: [], cards: CardSettings(), shots: [], crop: CropSettings(), censors: [], touches: TouchSet(),
                               edits: nil, trimStart: 0, trimEnd: 1)
        file.codeClips = [a]
        XCTAssertEqual(Set(file.filesInUse.map(\.path)).intersection([here.path]).count, 1, "its pictures go with the project")
        file.follow([here.path: there])
        let b = try XCTUnwrap(file.codeClips?.first)
        XCTAssertEqual(b.pictures.map(\.path), [there.path, there.path])
        XCTAssertEqual(b.fileName, a.fileName)
        // Put back to its default, a control shows the one that moved.
        XCTAssertEqual(b.controls.first?.defaultValue, .string(there.path))
        // Another picture in its place is another movie.
        try Data("two, longer".utf8).write(to: there)
        XCTAssertNotEqual(b.fileName, a.fileName)
    }

    // MARK: Someone else's clip

    func testAClipThatBreaksTheRulesIsntRead() throws {
        let good = clip("<p>hi</p>")
        XCTAssertNil(good.problem)
        func control(_ id: String, _ lo: Double? = nil, _ hi: Double? = nil) -> CodeClip.Control {
            CodeClip.Control(id: id, type: .number, label: "", defaultValue: .number(1), min: lo, max: hi)
        }
        let bad: [(String, (inout CodeClip) -> Void)] = [
            ("a picture's name that climbs out", { $0.images = ["../../x.png": URL(fileURLWithPath: "/tmp/x.png")] }),
            ("an absolute one", { $0.images = ["/tmp/x.png": URL(fileURLWithPath: "/tmp/x.png")] }),
            ("..", { $0.images = ["..": URL(fileURLWithPath: "/tmp/x.png")] }),
            ("the page's own", { $0.images = ["Index.html": URL(fileURLWithPath: "/tmp/x.png")] }),
            ("a web address", { $0.images = ["a.png": URL(string: "https://example.com/etc/hosts")!] }),
            ("a control's id that climbs out", { $0.controls = [control("a/../../x")] }),
            ("two controls of one name", { $0.controls = [control("a"), control("a")] }),
            ("a slider from high to low", { $0.controls = [control("a", 5, 1)] }),
            ("no size", { $0.width = 0 }), ("a vast one", { $0.height = 1_000_000 }), ("no scale", { $0.scale = 0 }),
            ("no frame rate", { $0.fps = 0 }), ("an endless one", { $0.duration = 1e12 }), ("less than none", { $0.duration = -1 }),
        ]
        for (what, spoil) in bad {
            var c = good
            spoil(&c)
            XCTAssertNotNil(c.problem, what)
            XCTAssertThrowsError(try JSONDecoder().decode(CodeClip.self, from: JSONEncoder().encode(c)), what)
        }
        // A project with one in it opens without it.
        var file = ProjectFile(video: "/tmp/a.mov", motion: .static, aspect: .landscape, backgroundMode: .gradient,
                               color1: Rgb(r: 0, g: 0, b: 0), color2: Rgb(r: 0, g: 0, b: 0), style: defaultStyle, audio: AudioSettings(),
                               titles: [], cards: CardSettings(), shots: [], crop: CropSettings(), censors: [], touches: TouchSet(),
                               edits: nil, trimStart: 0, trimEnd: 1)
        var climbs = good
        climbs.images = ["../x.png": URL(fileURLWithPath: "/tmp/x.png")]
        file.codeClips = [climbs, good]
        XCTAssertEqual(try JSONDecoder().decode(ProjectFile.self, from: JSONEncoder().encode(file)).codeClips, [good])
    }

    @MainActor
    func testAPageReachesNothingOutsideItsFolder() async throws {
        let calls = Calls()
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { c in calls.add(); c.cancel() }
        let ready = expectation(description: "listening")
        listener.stateUpdateHandler = { if case .ready = $0 { ready.fulfill() } }
        listener.start(queue: .global())
        defer { listener.cancel() }
        await fulfillment(of: [ready], timeout: 5)
        let port = try XCTUnwrap(listener.port).rawValue, at = "127.0.0.1:\(port)"
        let page = """
        <link rel=preconnect href="http://\(at)"><link rel=stylesheet href="http://\(at)/a.css"><style>@import "http://\(at)/b.css"; body{background:url(http://\(at)/c.png)}</style>
        <img src="http://\(at)/d.png"><iframe src="http://\(at)/e"></iframe><script src="http://\(at)/f.js"></script>
        <form id=f action="http://\(at)/g" method=post></form>
        <script>
          const quietly = (f) => { try { const r = f(); if (r && r.catch) r.catch(() => {}); } catch (_) {} };
          quietly(() => fetch('http://\(at)/h', { mode: 'no-cors' }));
          quietly(() => navigator.sendBeacon('http://\(at)/i', 'x'));
          quietly(() => new WebSocket('ws://\(at)/j'));
          quietly(() => new EventSource('http://\(at)/k'));
          quietly(() => new Worker(URL.createObjectURL(new Blob(["fetch('http://\(at)/l', {mode:'no-cors'}).catch(() => {})"]))));
          quietly(() => window.open('http://\(at)/m'));
          const i = document.createElement('iframe'); document.body.append(i);
          console.log('rtc ' + typeof window.RTCPeerConnection + ' ' + typeof i.contentWindow.RTCPeerConnection);
          setTimeout(() => quietly(() => document.getElementById('f').submit()), 100);
          setTimeout(() => quietly(() => { location.href = 'http://\(at)/n'; }), 200);
        </script>
        """
        let (frames, log) = try await CodeClipRenderer.frames(clip(page), at: [0.9])
        XCTAssertEqual(frames.count, 1, "it is drawn all the same")
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertEqual(calls.count, 0, "the page called out")
        XCTAssertTrue(log.contains("log: rtc undefined undefined"), "\(log)")
    }

    @MainActor
    func testAPageIsHandedPicturesOnly() async throws {
        let folder = try scratchFolder(self), secret = folder.appendingPathComponent("secret.png")
        try Data("a password".utf8).write(to: secret)
        var c = clip("<img src=a.png>")
        c.images = ["a.png": secret]
        do {
            _ = try await CodeClipRenderer.frames(c, at: [0])
            XCTFail("it was handed a file that isn't a picture")
        } catch let e as CodeClipRenderer.PageError {
            XCTAssertTrue(e.description.contains("no picture"), e.description)
        }
    }

    func testAPictureAControlCouldGoBackToIsNamed() {
        let cover = CodeClip.Control(id: "cover", type: .image, label: "Cover", defaultValue: .string("/a/default.png"))
        let c = clip("", controls: [cover], values: ["cover": .string("/b/now.png")])
        XCTAssertEqual(c.pictures.map(\.path), ["/b/now.png"], "only what it shows is saved with a project")
        XCTAssertEqual(Set(c.picturesNamed.map(\.path)), ["/a/default.png", "/b/now.png"])
    }

    /// A link would show a picture its owner isn't asked about (`ProjectPackage.isEmbeddable`).
    @MainActor
    func testALinkToAPictureIsntFollowed() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let (real, link) = (dir.appendingPathComponent("real.svg"), dir.appendingPathComponent("link.svg"))
        try Data("<svg xmlns='http://www.w3.org/2000/svg' width='4' height='4'/>".utf8).write(to: real)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        var c = clip("<img src=a.svg>")
        c.images = ["a.svg": real]
        _ = try await CodeClipRenderer.frames(c, at: [0])
        c.images = ["a.svg": link]
        do {
            _ = try await CodeClipRenderer.frames(c, at: [0])
            XCTFail("it followed the link")
        } catch let e as CodeClipRenderer.PageError {
            XCTAssertTrue(e.description.contains("no picture"), e.description)
        }
    }

    @MainActor
    func testAPageThatNeverEndsIsGivenUpOn() async throws {
        let c = clip("<script>function render(t) { if (t > 0.1) for (;;) {} }</script>")
        let began = Date()
        do {
            _ = try await CodeClipRenderer.frames(c, at: [0.5])
            XCTFail("it should be given up on")
        } catch let e as CodeClipRenderer.PageError {
            XCTAssertTrue(e.description.contains("for one frame"), e.description)
        }
        XCTAssertLessThan(Date().timeIntervalSince(began), 60)
    }

    @MainActor
    func testFilmingMakesAMovieOfTheClipsLength() async throws {
        let c = clip("<div style='width:100%;height:100%;background:#123456'></div><script>function render(t){document.body.style.opacity = 1 - t / 2}</script>",
                     duration: 1.5)
        try? FileManager.default.removeItem(at: c.movieURL)
        let out = try await CodeClipRenderer.render(c)
        defer {
            try? FileManager.default.removeItem(at: out.movie)
            try? FileManager.default.removeItem(at: CodeClip.sidecarURL(forMovieNamed: c.fileName))
        }
        let asset = AVURLAsset(url: out.movie)
        let length = try await asset.load(.duration).seconds
        XCTAssertEqual(length, 1.5, accuracy: 0.05)
        let track = try await asset.loadTracks(withMediaType: .video).first
        let size = try await track?.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 120, height: 240))
        XCTAssertEqual(CodeClip.sidecar(forMovie: out.movie), c, "the movie can be told for the clip it shows")
    }
}

private final class Calls: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func add() { lock.withLock { n += 1 } }
    var count: Int { lock.withLock { n } }
}
