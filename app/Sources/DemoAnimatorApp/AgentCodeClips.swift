import AnimatorKit
import AVFoundation
import AppKit
import Foundation

/// What agents do with code clips (code_clip): write a page that Bezelcut films at a device's screen
/// size and plays like a recording, change it later by its page or its controls, and look at it.
extension AgentBridge {
    func codeClip(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let op = args["op"] as? String ?? "list"
        switch op {
        case "create": return try await createCodeClip(args, agent: agent)
        case "update", "edit": return try await updateCodeClip(args, agent: agent, edit: op == "edit")
        case "preview":
            let (model, clip) = try existing(args)
            var d = describe(model)
            d["clip"] = summary(clip, in: model)
            d["preview"] = try await filmstrip(clip, movie: model.playedURLs.first { model.codeClip(for: $0)?.id == clip.id }, frames: frameCount(args)).path
            return d
        case "get":
            let (model, clip) = try existing(args)
            var s = summary(clip, in: model)
            s["source"] = clip.source
            s["images"] = clip.images.mapValues(\.path)
            return describe(model).merging(["clip": s]) { $1 }
        case "list":
            let model = try window(args)
            return describe(model).merging(["clips": model.codeClipsInUse.map { summary($0, in: model) }]) { $1 }
        default:
            throw Refusal("BAD_REQUEST", "op is create, update, edit, preview, get or list.")
        }
    }

    // MARK: Create

    private func createCodeClip(_ args: [String: Any], agent: String) async throws -> [String: Any] {
        let name = (args["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { throw Refusal("BAD_REQUEST", "name is needed: what the clip is, in a word or three (\"Now Playing\", \"Watch Face\").") }
        guard let source = args["source"] as? String, source.contains("<") else {
            throw Refusal("BAD_REQUEST", "source is needed: the page, a whole HTML document (inline CSS and scripts).")
        }
        let controls = try parseControls(args["controls"])
        guard !controls.isEmpty else {
            throw Refusal("BAD_REQUEST", "controls are needed (at least one): what anyone would change about this clip later (its words, a colour, a number), as [{id, type, label, default}].")
        }
        let (width, height, scale) = try parseSize(args, current: nil)
        var clip = CodeClip(name: String(name.prefix(60)), source: source, controls: controls, width: width, height: height, scale: scale,
                            fps: try parseFPS(args["fps"], current: 30), duration: try parseDuration(args["duration"], current: 5),
                            images: try parseImages(args["images"]))
        clip.values = try parseValues(args["values"], controls: controls, into: [:])

        let place = args["place"] as? String ?? ((args["project"] as? String).map { $0 == "new" ? "new_project" : "new_device" } ?? "new_project")
        guard ["new_project", "new_device", "device1", "after", "cover", "none"].contains(place) else {
            throw Refusal("BAD_REQUEST", "place is new_project, new_device, device1 (after Device 1's last clip), after (with after: a device clip's id), cover (an iPhone Duo's cover screen, shown while it's shut) or none.")
        }
        // Checked before the filming, which takes a while.
        let model: AppModel? = place == "new_project" || place == "none" ? nil : try window(args, change: true)
        let output = try await film(clip)

        var result: [String: Any]
        switch place {
        case "new_project":
            result = try await open(["path": output.movie.path])
            guard let id = (result["project"] as? String)?.dropFirst(5), let opened = models.first(where: { $0.agentID == id }) else {
                throw Refusal("FAILED", "The clip was filmed (\(output.movie.path)) but its window didn't open.")
            }
            opened.register(clip)
            result = describe(opened)
            result["clip"] = summary(clip, in: opened)
        case "device1":
            let model = model!
            guard let current = model.footage else { throw Refusal("BAD_REQUEST", "Device 1 has no clip for this one to follow.") }
            // Checked before the step, so one that's refused takes back nothing of the user's.
            let added = try await model.checkedClips([output.movie], matching: model.shapeReference(current))
            guard model.sameFootage(current) else { throw Refusal("STALE_STATE", "Device 1's clips changed just now: look again before adding to them.") }
            model.register(clip)
            _ = try await model.agentStep("Add \(clip.name)", agent: agent, group: group(args)) { await model.appendClipsNow(added) }
            result = describe(model)
            result["clip"] = summary(clip, in: model)
        case "cover":
            let model = model!
            guard model.input != nil else { throw Refusal("BAD_REQUEST", "The window needs Device 1's clips before a cover screen: make the inner screen first.") }
            model.register(clip)
            _ = try await model.agentStep("Cover Screen: \(clip.name)", agent: agent, group: group(args)) {
                if model.style.deviceSize != .duo { model.style.deviceSize = .duo }
                model.outerVideo = output.movie
                model.outerVideoOffset = 0
            }
            result = describe(model)
            result["clip"] = summary(clip, in: model)
        case "new_device", "after":
            let model = model!
            model.register(clip)
            var a: [String: Any] = ["project": args["project"] ?? "live", "op": "add", "path": output.movie.path,
                                    "undo_group": group(args) ?? "Add \(clip.name) \(clip.id.uuidString.prefix(4))"]
            if place == "after" {
                guard let after = args["after"] as? String else { throw Refusal("BAD_REQUEST", "after is needed: the device clip this one follows (edit_devices list).") }
                a["after"] = after
            }
            for key in ["start", "layout", "x", "y", "z", "yaw", "pitch", "roll"] { if let v = args[key] { a[key] = v } }
            if let s = args["device_scale"] { a["scale"] = s }
            var added = try await editDevices(a, agent: agent)
            if place == "new_device", let id = (added["touched"] as? String) ?? model.extraTracks.last(where: { $0.url == output.movie })?.id.uuidString {
                added = try await editDevices(["project": a["project"]!, "op": "set", "id": id, "name": clip.name, "undo_group": a["undo_group"]!], agent: agent)
            }
            result = added
            result["clip"] = summary(clip, in: model)
        default:
            result = ["clip": summary(clip, in: nil)]
        }
        result["movie"] = output.movie.path
        return result.merging(try await report(clip, output, frames: frameCount(args))) { $1 }
    }

    // MARK: Update

    private func updateCodeClip(_ args: [String: Any], agent: String, edit: Bool) async throws -> [String: Any] {
        let (model, old) = try existing(args, change: true)
        var clip = old
        if edit {
            guard let edits = args["edits"] as? [[String: Any]], !edits.isEmpty else {
                throw Refusal("BAD_REQUEST", "edits is needed: [{find, replace, all?}], each find copied exactly from the source (code_clip get).")
            }
            for (i, e) in edits.enumerated() {
                guard let find = e["find"] as? String, !find.isEmpty, let replace = e["replace"] as? String else {
                    throw Refusal("BAD_REQUEST", "edits[\(i)] needs find and replace.")
                }
                let count = clip.source.components(separatedBy: find).count - 1
                guard count > 0 else { throw Refusal("NOT_FOUND", "edits[\(i)]: “\(find.prefix(80))” isn't in the source (code_clip get shows it). Nothing was changed.") }
                if e["all"] as? Bool == true {
                    clip.source = clip.source.replacingOccurrences(of: find, with: replace)
                } else {
                    guard count == 1 else {
                        throw Refusal("BAD_REQUEST", "edits[\(i)]: “\(find.prefix(80))” is in the source \(count) times: give more of it, or all: true. Nothing was changed.")
                    }
                    clip.source = clip.source.replacingOccurrences(of: find, with: replace)
                }
            }
        }
        if let source = args["source"] as? String {
            guard source.contains("<") else { throw Refusal("BAD_REQUEST", "source is a whole HTML document.") }
            clip.source = source
        }
        if let name = (args["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { clip.name = String(name.prefix(60)) }
        if args["controls"] != nil {
            clip.controls = try parseControls(args["controls"])
            guard !clip.controls.isEmpty else { throw Refusal("BAD_REQUEST", "A clip keeps at least one control.") }
            clip.values = clip.values.filter { k, _ in clip.controls.contains { $0.id == k } }
        }
        if args["reset_values"] as? Bool == true { clip.values = [:] }
        clip.values = try parseValues(args["values"], controls: clip.controls, into: clip.values)
        // A value set to the default is no value at all, so the same look is the same movie.
        clip.values = clip.values.filter { k, v in clip.controls.first { $0.id == k }?.defaultValue != v }
        if args["images"] != nil { clip.images = try parseImages(args["images"]) }
        clip.duration = try parseDuration(args["duration"], current: clip.duration)
        clip.fps = try parseFPS(args["fps"], current: clip.fps)
        (clip.width, clip.height, clip.scale) = try parseSize(args, current: clip)
        guard clip.fileName != old.fileName else {
            var d = describe(model)
            d["clip"] = summary(clip, in: model)
            d["note"] = "Nothing changed: that's the clip as it is."
            return d
        }
        let output = try await film(clip)
        guard model.stillPlays(old) else {
            throw Refusal("STALE_STATE", "“\(old.name)” was changed or taken out while this was being filmed: look again before changing it. Nothing was changed.")
        }
        var resetCuts = false
        _ = try await model.agentStep("Change \(clip.name)", agent: agent, group: group(args)) {
            resetCuts = await model.swapCodeClip(old, for: clip, movie: output.movie)
        }
        var d = describe(model)
        d["clip"] = summary(clip, in: model)
        d["movie"] = output.movie.path
        if resetCuts { d["note"] = "The clip's length changed, so Device 1's cuts start afresh along the new one." }
        return d.merging(try await report(clip, output, frames: frameCount(args))) { $1 }
    }

    // MARK: Helpers

    private func existing(_ args: [String: Any], change: Bool = false) throws -> (AppModel, CodeClip) {
        let model = try window(args, change: change)
        guard let id = args["id"] as? String, let clip = model.codeClipInUse(id) else {
            let ids = model.codeClipsInUse.map { "\($0.id.uuidString) (\($0.name))" }
            throw Refusal("NOT_FOUND", ids.isEmpty ? "This project plays no code clips." : "Say which code clip: id, one of \(ids.joined(separator: ", ")).")
        }
        return (model, clip)
    }

    private func film(_ clip: CodeClip) async throws -> CodeClipRenderer.Output {
        do {
            return try await CodeClipRenderer.render(clip)
        } catch let e as CodeClipRenderer.PageError {
            throw Refusal("PAGE_ERROR", "The page went wrong, so nothing was changed:\n" + e.description)
        }
    }

    /// The filmstrip, and what to look at: stretches where nothing moves, what the page logged.
    private func report(_ clip: CodeClip, _ output: CodeClipRenderer.Output, frames: Int) async throws -> [String: Any] {
        var d: [String: Any] = ["preview": try await filmstrip(clip, frames: frames).path]
        var warnings: [String] = []
        for s in output.still where s.count == 2 {
            let whole = s[0] < 0.05 && s[1] > clip.duration - 0.05
            warnings.append(whole ? "Nothing moves in the whole clip: a screen that stays still reads as a screenshot. Give it something that moves (a progress bar, a list that settles in, a number counting)."
                : String(format: "Nothing moves from %.1f to %.1f s.", s[0], s[1]))
        }
        if !warnings.isEmpty { d["warnings"] = warnings }
        if !output.log.isEmpty { d["log"] = output.log }
        return d
    }

    private func frameCount(_ args: [String: Any]) -> Int { min(10, max(2, (args["frames"] as? NSNumber)?.intValue ?? 6)) }

    /// Frames from across the clip's movie side by side, as a PNG.
    private func filmstrip(_ clip: CodeClip, movie: URL? = nil, frames n: Int) async throws -> URL {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: movie ?? clip.movieURL))
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        let tall = clip.height >= clip.width
        let cell = tall ? CGSize(width: 360.0 * Double(clip.width) / Double(clip.height), height: 360)
            : CGSize(width: 480, height: 480.0 * Double(clip.height) / Double(clip.width))
        gen.maximumSize = CGSize(width: cell.width * 2, height: cell.height * 2)
        let times = (0..<n).map { i in min(clip.duration - 0.02, clip.duration * (Double(i) + 0.5) / Double(n)) }
        var images: [CGImage] = []
        for t in times { images.append(try await gen.image(at: CMTime(seconds: t, preferredTimescale: 600)).image) }
        let gap = 10.0, label = 26.0
        let size = CGSize(width: Double(n) * cell.width + Double(n + 1) * gap, height: cell.height + 2 * gap + label)
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw Refusal("FAILED", "couldn't draw the filmstrip")
        }
        ctx.setFillColor(CGColor(gray: 0.16, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ns
        for (i, img) in images.enumerated() {
            let x = gap + Double(i) * (cell.width + gap)
            ctx.draw(img, in: CGRect(x: x, y: gap, width: cell.width, height: cell.height))
            let text = String(format: "%.1f s", times[i]) as NSString
            text.draw(at: CGPoint(x: x, y: gap + cell.height + 5), withAttributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)])
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let strip = ctx.makeImage(), let png = NSBitmapImageRep(cgImage: strip).representation(using: .png, properties: [:]) else {
            throw Refusal("FAILED", "couldn't draw the filmstrip")
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("orbito-code-clips", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(clip.id.uuidString.prefix(8))-\(clip.stamp)-strip.png")
        try png.write(to: url)
        return url
    }

    private func summary(_ clip: CodeClip, in model: AppModel?) -> [String: Any] {
        var d: [String: Any] = [
            "id": clip.id.uuidString, "name": clip.name,
            "width": clip.width, "height": clip.height, "pixel_scale": clip.scale,
            "css_size": [Int(clip.points.width.rounded()), Int(clip.points.height.rounded())],
            "duration": clip.duration, "fps": clip.fps,
            "controls": clip.controls.map { c -> [String: Any] in
                var e: [String: Any] = ["id": c.id, "type": c.type.rawValue, "label": c.label, "value": (clip.value(c.id) ?? c.defaultValue).json]
                if let lo = c.min { e["min"] = lo }
                if let hi = c.max { e["max"] = hi }
                if let o = c.options { e["options"] = o }
                return e
            },
        ]
        if let screen = CodeClip.screens.first(where: { $0.width == clip.width && $0.height == clip.height }) { d["size"] = screen.name }
        if let model { d["plays_on"] = model.placesOf(clip) }
        return d
    }

    private func parseControls(_ value: Any?) throws -> [CodeClip.Control] {
        guard let list = value as? [[String: Any]] else {
            if value == nil { return [] }
            throw Refusal("BAD_REQUEST", "controls is a list: [{id, type, label, default}].")
        }
        var out: [CodeClip.Control] = []
        for (i, c) in list.enumerated() {
            guard let id = c["id"] as? String, CodeClip.isControlID(id) else {
                throw Refusal("BAD_REQUEST", "controls[\(i)].id: a name the page reads it by (letters, digits, - and _), like \"title\" or \"accent\".")
            }
            guard !out.contains(where: { $0.id == id }) else { throw Refusal("BAD_REQUEST", "controls: “\(id)” twice.") }
            guard let typeName = c["type"] as? String, let type = CodeClip.Kind(rawValue: typeName) else {
                throw Refusal("BAD_REQUEST", "controls[\(i)].type is " + CodeClip.Kind.allCases.map(\.rawValue).joined(separator: ", ") + ".")
            }
            let label = (c["label"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id.capitalized
            let options = c["options"] as? [String]
            if type == .choice, (options ?? []).isEmpty { throw Refusal("BAD_REQUEST", "controls[\(i)]: a choice needs options.") }
            let fallback: Any = switch type {
            case .text, .image: ""
            case .color: "#FFFFFF"
            case .number: (c["min"] as? NSNumber) ?? 0
            case .toggle: false
            case .choice: options?.first ?? ""
            }
            let control0 = CodeClip.Control(id: id, type: type, label: String(label.prefix(40)), defaultValue: .string(""),
                                            min: (c["min"] as? NSNumber)?.doubleValue, max: (c["max"] as? NSNumber)?.doubleValue,
                                            step: (c["step"] as? NSNumber)?.doubleValue, options: options)
            guard let raw = CodeClip.Value(json: c["default"] ?? fallback, for: type), let value = control0.fitted(raw) else {
                throw Refusal("BAD_REQUEST", "controls[\(i)] (\(id)): its default isn't a \(type.rawValue)\(type == .color ? " (#RRGGBB)" : "").")
            }
            var control = control0
            control.defaultValue = value
            if type == .image, let path = value.string, !path.isEmpty, !FileManager.default.fileExists(atPath: path) {
                throw Refusal("NOT_FOUND", "controls[\(i)] (\(id)): no picture at \(path).")
            }
            out.append(control)
        }
        return out
    }

    private func parseValues(_ value: Any?, controls: [CodeClip.Control], into values: [String: CodeClip.Value]) throws -> [String: CodeClip.Value] {
        guard let given = value as? [String: Any] else { return values }
        var out = values
        for (k, v) in given {
            guard let c = controls.first(where: { $0.id == k }) else {
                throw Refusal("BAD_REQUEST", "values: no control “\(k)” (the controls are \(controls.map(\.id).joined(separator: ", "))).")
            }
            guard let raw = CodeClip.Value(json: v, for: c.type), let fitted = c.fitted(raw) else {
                throw Refusal("BAD_REQUEST", "values.\(k) isn't a \(c.type.rawValue)\(c.options.map { " (one of \($0.joined(separator: ", ")))" } ?? "").")
            }
            if c.type == .image, let path = fitted.string, !path.isEmpty, !FileManager.default.fileExists(atPath: path) {
                throw Refusal("NOT_FOUND", "values.\(k): no picture at \(path).")
            }
            out[k] = fitted
        }
        return out
    }

    private func parseImages(_ value: Any?) throws -> [String: URL] {
        guard let given = value as? [String: Any] else { return [:] }
        var out: [String: URL] = [:]
        for (name, p) in given {
            guard let path = p as? String, FileManager.default.fileExists(atPath: path) else { throw Refusal("NOT_FOUND", "images.\(name): no file at \(p).") }
            guard CodeClip.isImageName(name) else {
                throw Refusal("BAD_REQUEST", "images: “\(name)” is the file name the page uses for it, like \"cover.png\".")
            }
            out[name] = URL(fileURLWithPath: path)
        }
        return out
    }

    private func parseSize(_ args: [String: Any], current: CodeClip?) throws -> (Int, Int, Double) {
        if let name = args["size"] as? String {
            guard let s = CodeClip.screen(named: name) else {
                throw Refusal("BAD_REQUEST", "size is " + CodeClip.screens.map(\.name).joined(separator: ", ") + " (or width, height and pixel_scale).")
            }
            return (s.width, s.height, s.scale)
        }
        if let w = (args["width"] as? NSNumber)?.intValue, let h = (args["height"] as? NSNumber)?.intValue {
            guard CodeClip.sizes.contains(w), CodeClip.sizes.contains(h) else { throw Refusal("BAD_REQUEST", "width and height are 64-6000 pixels.") }
            let scale = (args["pixel_scale"] as? NSNumber)?.doubleValue ?? 2
            guard CodeClip.scales.contains(scale) else { throw Refusal("BAD_REQUEST", "pixel_scale is 1-4.") }
            return (w, h, scale)
        }
        if let current { return (current.width, current.height, current.scale) }
        let s = CodeClip.screen(named: "iphone")!
        return (s.width, s.height, s.scale)
    }

    private func parseDuration(_ value: Any?, current: Double) throws -> Double {
        guard let d = (value as? NSNumber)?.doubleValue else { return current }
        guard d >= 0.2, d <= CodeClip.maxDuration else { throw Refusal("BAD_REQUEST", "duration is 0.2-\(Int(CodeClip.maxDuration)) seconds.") }
        return d
    }

    private func parseFPS(_ value: Any?, current: Double) throws -> Double {
        guard let f = (value as? NSNumber)?.doubleValue else { return current }
        guard CodeClip.fpsChoices.contains(f) else { throw Refusal("BAD_REQUEST", "fps is 24, 25, 30 or 60.") }
        return f
    }
}
