import AVFoundation
import AnimatorKit
import ImageIO
import XCTest

final class CaptionsAndMCPTests: XCTestCase {
    func testSRTAndVTTParseAndFormatRoundTrip() {
        let srt = """
        1
        00:00:00,500 --> 00:00:02,200
        Drop in a recording.

        2
        00:00:02,400 --> 00:00:04,800
        Bezelcut puts it on a 3D phone.
        """
        let cues = CaptionSRT.parse(srt)
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].text, "Drop in a recording.")
        XCTAssertEqual(cues[0].start, 0.5, accuracy: 0.001)
        XCTAssertEqual(cues[0].end, 2.2, accuracy: 0.001)
        XCTAssertEqual(cues[0].words.count, 4)

        let formatted = CaptionSRT.format(cues)
        let reparsed = CaptionSRT.parse(formatted)
        XCTAssertEqual(reparsed.map(\.text), cues.map(\.text))

        let vtt = """
        WEBVTT

        00:01.000 --> 00:03.500 align:center
        <b>Hello</b> world!
        """
        let vttCues = CaptionSRT.parse(vtt)
        XCTAssertEqual(vttCues.count, 1)
        XCTAssertEqual(vttCues[0].text, "Hello world!")
        XCTAssertEqual(vttCues[0].start, 1.0, accuracy: 0.001)
    }

    func testGroupWordsSplitsOnPunctuationAndMaxWords() {
        let words = [
            CaptionWord(text: "Turn", start: 0.0, end: 0.2),
            CaptionWord(text: "recordings", start: 0.2, end: 0.5),
            CaptionWord(text: "into", start: 0.5, end: 0.7),
            CaptionWord(text: "demos.", start: 0.7, end: 1.0),
            CaptionWord(text: "Fast", start: 1.1, end: 1.4),
            CaptionWord(text: "on", start: 1.4, end: 1.5),
            CaptionWord(text: "Apple", start: 1.5, end: 1.8),
            CaptionWord(text: "silicon.", start: 1.8, end: 2.2),
        ]
        let cues = CaptionSRT.groupWords(words, maxWords: 5)
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].text, "Turn recordings into demos.")
        XCTAssertEqual(cues[1].text, "Fast on Apple silicon.")
    }

    func testRegroupSplitsLinesAgainButKeepsGapsBetweenThem() {
        // Typed lines: no word timings, so their words are spread over each line.
        let typed = [
            CaptionCue(start: 0.5, end: 3, text: "Track every run and ride in one place"),
            CaptionCue(start: 3.2, end: 6.5, text: "See your pace splits and climb at a glance"),
        ]
        let punchy = CaptionSRT.regroup(typed, maxWords: 3)
        XCTAssertEqual(punchy.map(\.text), ["Track every run", "and ride in", "one place",
                                            "See your pace", "splits and climb", "at a glance"])
        XCTAssertEqual(punchy.first?.start ?? 0, 0.5, accuracy: 1e-6)
        XCTAssertEqual(punchy.last?.end ?? 0, 6.5, accuracy: 1e-6)
        XCTAssertTrue(punchy.allSatisfy { $0.words.count == $0.text.split(separator: " ").count })

        // Back together: lines that touch join, a gap between them stays a break.
        let touching = [CaptionCue(start: 0, end: 1, text: "Track every run"), CaptionCue(start: 1.05, end: 2, text: "and every ride")]
        XCTAssertEqual(CaptionSRT.regroup(touching, maxWords: 8).map(\.text), ["Track every run and every ride"])
        XCTAssertEqual(CaptionSRT.regroup(typed, maxWords: 12).count, 2)
    }

    func testCaptionRendererAndGPUExportWithActiveWordHighlight() async throws {
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4")
        try await writeVideo(width: 600, height: 1300, to: clip)

        var style = CaptionStyle()
        CaptionPreset.boldPop.apply(to: &style)
        let cues = CaptionSRT.parse("""
        1
        00:00:00,000 --> 00:00:01,000
        Built for Mac
        """)
        let track = CaptionTrack(enabled: true, cues: cues, style: style)
        let layers = CaptionRenderer.layers(track: track, frame: CGSize(width: 1280, height: 720), trimStart: 0, palette: nil)
        // 3 words -> 3 active-word highlight slices!
        XCTAssertEqual(layers.count, 3)
        XCTAssertTrue(layers.allSatisfy { !$0.rgba.isEmpty && $0.width > 0 && $0.height > 0 })

        var options = ExportOptions()
        options.preset = .hd1080
        options.codec = .h264
        options.fps = 30
        options.motion = .static
        options.captions = track
        options.kind = .png
        options.stillTime = 0.5
        let out = folder.appendingPathComponent("captioned.png")
        let stats = try await Exporter().export(input: clip, output: out, options: options)
        XCTAssertEqual(stats.frames, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.path))
    }

    /// The preview draws caption pictures once (from the video's start) and re-times them per
    /// trim: that must time them exactly as drawing them at that trim does.
    func testRetimedCaptionLayersMatchLayersDrawnAtTheTrim() {
        var style = CaptionStyle()
        CaptionPreset.boldPop.apply(to: &style)
        let words = [CaptionWord(text: "One", start: 1.0, end: 1.4), CaptionWord(text: "two", start: 1.5, end: 1.9),
                     CaptionWord(text: "three", start: 2.0, end: 2.6)]
        let cues = [CaptionCue(start: 1.0, end: 2.6, text: "One two three", words: words),
                    CaptionCue(start: 4.0, end: 5.0, text: "Later")]
        let track = CaptionTrack(enabled: true, cues: cues, style: style)
        let frame = CGSize(width: 640, height: 360)
        let base = CaptionRenderer.layers(track: track, frame: frame, trimStart: 0, palette: nil)
        for trim in [0.0, 0.5, 1.45, 2.2, 4.5, 6.0] {
            let drawn = CaptionRenderer.layers(track: track, frame: frame, trimStart: trim, palette: nil)
            let retimed = CaptionRenderer.retimed(base, trimStart: trim)
            XCTAssertEqual(retimed.count, drawn.count, "trim \(trim)")
            for (r, d) in zip(retimed, drawn) {
                XCTAssertEqual(r.start, d.start, accuracy: 1e-9, "trim \(trim)")
                XCTAssertEqual(r.end, d.end, accuracy: 1e-9, "trim \(trim)")
                XCTAssertEqual(r.rgba, d.rgba, "trim \(trim)")
            }
        }
    }

    /// Moving a cue (the inspector's Starts and Lasts) takes its word timings with it.
    func testRetimingACueMovesAndStretchesItsWords() {
        var cue = CaptionCue(start: 2.0, end: 3.5, text: "a b c d", words: [
            CaptionWord(text: "a", start: 2.0, end: 2.3), CaptionWord(text: "b", start: 2.4, end: 2.7),
            CaptionWord(text: "c", start: 2.8, end: 3.1), CaptionWord(text: "d", start: 3.2, end: 3.5),
        ])
        cue.retime(start: 6.0, end: 9.0)
        XCTAssertEqual(cue.start, 6.0)
        XCTAssertEqual(cue.end, 9.0)
        for (got, want) in zip(cue.words.map(\.start), [6.0, 6.8, 7.6, 8.4]) { XCTAssertEqual(got, want, accuracy: 1e-9) }
        XCTAssertEqual(cue.words.last?.end ?? 0, 9.0, accuracy: 1e-9)
    }

    func testMCPServerHandlesLifecycleToolsAndRenderDemo() async throws {
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("demo.mp4")
        try await writeVideo(width: 600, height: 1300, to: clip)
        let projectOut = folder.appendingPathComponent("scene.orbito")
        let pngOut = folder.appendingPathComponent("rendered.png")

        // Locate built bezelcut-mcp executable next to the test bundle (same pattern as CLITests).
        let binDir = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let mcpURL = binDir.appendingPathComponent("bezelcut-mcp")
        XCTAssertTrue(FileManager.default.fileExists(atPath: mcpURL.path), "bezelcut-mcp missing at \(mcpURL.path)")

        let requests: [[String: Any]] = [
            ["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": "2024-11-05", "capabilities": [:], "clientInfo": ["name": "test", "version": "1"]]],
            ["jsonrpc": "2.0", "method": "notifications/initialized"],
            ["jsonrpc": "2.0", "id": 2, "method": "tools/list"],
            ["jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": ["name": "list_presets", "arguments": [:]]],
            ["jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": ["name": "inspect_media", "arguments": ["path": clip.path]]],
            ["jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": [
                "name": "create_project",
                "arguments": [
                    "input_path": clip.path,
                    "output_project_path": projectOut.path,
                    "preset": "float",
                    "look": "mirror",
                    "title": "Hello from the MCP server",
                    "captions_srt": "1\n00:00:00,000 --> 00:00:01,000\nHello MCP"
                ]
            ]],
            ["jsonrpc": "2.0", "id": 6, "method": "tools/call", "params": [
                "name": "render_demo",
                "arguments": [
                    "input_path": clip.path,
                    "output_path": pngOut.path,
                    "preset": "static",
                    "look": "studio",
                    "captions_srt": "1\n00:00:00,000 --> 00:00:01,000\nHello MCP",
                    "caption_style": "boldPop",
                    "still_time": 0.5
                ]
            ]],
            ["jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": [
                "name": "review_project",
                "arguments": ["project_path": projectOut.path, "export_shapes": ["9:16"]]
            ]],
            ["jsonrpc": "2.0", "id": 8, "method": "tools/call", "params": [
                "name": "render_frame",
                "arguments": ["project_path": projectOut.path, "time": 0.5, "aspect": "9:16", "size": 640,
                              "output_path": folder.appendingPathComponent("frame.png").path]
            ]],
            ["jsonrpc": "2.0", "id": 9, "method": "tools/call", "params": [
                "name": "render_contact_sheet",
                "arguments": ["project_path": projectOut.path, "count": 6, "columns": 3, "cell_size": 200,
                              "output_path": folder.appendingPathComponent("sheet.png").path]
            ]],
            // The guide by its name, and by its name from before the app was Bezelcut.
            ["jsonrpc": "2.0", "id": 10, "method": "tools/call", "params": ["name": "bezelcut_guide", "arguments": [:]]],
            ["jsonrpc": "2.0", "id": 11, "method": "tools/call", "params": ["name": "orbito_guide", "arguments": [:]]],
        ]

        let inputLines = try requests.map { obj -> String in
            let data = try JSONSerialization.data(withJSONObject: obj)
            return String(decoding: data, as: UTF8.self)
        }.joined(separator: "\n") + "\n"

        let proc = Process()
        proc.executableURL = mcpURL
        let stdinPipe = Pipe(), stdoutPipe = Pipe(), stderrPipe = Pipe()
        proc.standardInput = stdinPipe
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe
        try proc.run()
        stdinPipe.fileHandleForWriting.write(Data(inputLines.utf8))
        stdinPipe.fileHandleForWriting.closeFile()

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        XCTAssertEqual(proc.terminationStatus, 0)

        let lines = String(decoding: outData, as: UTF8.self).split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 11, "expected 11 JSON-RPC responses (1 per request with id), got: \(lines)")

        // Verify initialize response.
        let initResp = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(lines[0].utf8)) as? [String: Any])
        let initRes = try XCTUnwrap(initResp["result"] as? [String: Any])
        XCTAssertEqual((initRes["serverInfo"] as? [String: Any])?["name"] as? String, "bezelcut")

        // Verify tools/list returns all 37 tools, record, gesture, edit_devices, the zero-touch ones and the live-session ones among them.
        let listResp = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(lines[1].utf8)) as? [String: Any])
        let tools = try XCTUnwrap((listResp["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, 37)
        XCTAssertTrue(Set(["record", "gesture", "simulator_app", "make_videos_for_app", "edit_devices", "bezelcut_status", "bezelcut_guide",
                             "user_context", "navigate", "progress", "edit_recording"]).isSubset(of: Set(tools.compactMap { $0["name"] as? String })))
        XCTAssertFalse(tools.contains { ($0["name"] as? String ?? "").contains("orbito") }, "the old names are answered, not listed")

        // The old guide name answers with the same guide as the new one.
        let guides = try [lines[9], lines[10]].map { line -> String in
            let resp = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            return try XCTUnwrap(((resp["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first?["text"] as? String, line)
        }
        XCTAssertTrue(guides[0].contains("Bezelcut"))
        XCTAssertEqual(guides[0], guides[1])

        // Verify create_project wrote a package holding valid v3 project JSON.
        XCTAssertTrue(ProjectPackage.isPackage(projectOut), "create_project writes a package")
        let projJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: projectOut.appendingPathComponent("Project.json"))) as? [String: Any])
        XCTAssertEqual(projJSON["version"] as? Int, 3)

        // Verify render_demo produced a real PNG on the GPU.
        XCTAssertTrue(FileManager.default.fileExists(atPath: pngOut.path))
        let pngBytes = (try? FileManager.default.attributesOfItem(atPath: pngOut.path)[.size] as? Int) ?? 0
        XCTAssertGreaterThan(pngBytes, 5_000)

        // Verify review_project finds the title a 1-second video can't show long enough to read.
        let reviewResp = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(lines[6].utf8)) as? [String: Any])
        let reviewText = try XCTUnwrap(((reviewResp["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first?["text"] as? String)
        let review = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(reviewText.utf8)) as? [String: Any], reviewText)
        let issues = try XCTUnwrap(review["issues"] as? [[String: Any]], reviewText)
        XCTAssertTrue(issues.contains { $0["kind"] as? String == "titleBrief" }, reviewText)

        // render_frame and render_contact_sheet answer with the picture itself, and save it.
        for (line, name, size) in [(lines[7], "frame.png", (360, 640)), (lines[8], "sheet.png", (0, 0))] {
            let resp = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            let content = try XCTUnwrap((resp["result"] as? [String: Any])?["content"] as? [[String: Any]], line)
            XCTAssertEqual(content.first?["type"] as? String, "image", line)
            XCTAssertEqual(content.first?["mimeType"] as? String, "image/png")
            let png = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(content.first?["data"] as? String)))
            let image = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
            if size.0 > 0 { XCTAssertEqual(image.width, size.0); XCTAssertEqual(image.height, size.1) }
            XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(name)), png)
            let info = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(try XCTUnwrap(content.last?["text"] as? String).utf8)) as? [String: Any])
            XCTAssertEqual(info["path"] as? String, folder.appendingPathComponent(name).path)
        }
        // The frame says where the device is: a screen inside a body, inside the frame.
        let frameInfo = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(try XCTUnwrap(((JSONSerialization.jsonObject(with: Data(lines[7].utf8)) as? [String: Any])?["result"] as? [String: Any]).flatMap { ($0["content"] as? [[String: Any]])?.last?["text"] as? String }).utf8)) as? [String: Any])
        let device = try XCTUnwrap(frameInfo["device"] as? [String: [[Double]]], "\(frameInfo)")
        XCTAssertEqual(device["screen"]?.count, 4)
        XCTAssertEqual(device["body"]?.count, 4)
        for p in (device["screen"] ?? []) + (device["body"] ?? []) { XCTAssertTrue((0...1).contains(p[0]) && (0...1).contains(p[1]), "\(p)") }
        XCTAssertEqual((frameInfo["titles"] as? [[String: Any]])?.first?["text"] as? String, "Hello from the MCP server")
        // Its recording is beside it, so nothing it reads is named as from outside its folder.
        XCTAssertNil(frameInfo["filesOutsideProjectFolder"], "\(frameInfo)")
    }
}
