@testable import AnimatorKit
import CoreGraphics
import XCTest

/// Device frames the user brings (Apple's Product Bezels): names, the screen hole, installing.
final class BezelTests: XCTestCase {
    func testApplesFileNamesGiveDeviceColourAndOrientation() throws {
        let ipad = try XCTUnwrap(Bezels.parse(name: #"iPad Pro (M5) 11" - Space Black - Landscape"#))
        XCTAssertEqual(ipad.device, #"iPad Pro (M5) 11""#)
        XCTAssertEqual(ipad.color, "Space Black")
        XCTAssertEqual(ipad.orientation, .landscape)

        let imac = try XCTUnwrap(Bezels.parse(name: #"iMac 24" - Silver"#))
        XCTAssertEqual(imac.device, #"iMac 24""#)
        XCTAssertEqual(imac.color, "Silver")
        XCTAssertNil(imac.orientation)

        let watch = try XCTUnwrap(Bezels.parse(name: "Apple Watch S11 - 42mm - Aluminum Jet Black + Sport Band Black"))
        XCTAssertEqual(watch.device, "Apple Watch S11 - 42mm")
        XCTAssertEqual(watch.color, "Aluminum Jet Black + Sport Band Black")

        let duo = try XCTUnwrap(Bezels.parse(name: "iPhone Duo - Night Sky - Inner Open Landscape"))
        XCTAssertEqual(duo.device, "iPhone Duo (Inner Open)")
        XCTAssertEqual(duo.color, "Night Sky")
        XCTAssertEqual(duo.orientation, .landscape)

        let mbp = try XCTUnwrap(Bezels.parse(name: "MacBook Pro M5 14-inch Space Black"))
        XCTAssertEqual(mbp.device, "MacBook Pro M5 14-inch")
        XCTAssertEqual(mbp.color, "Space Black")

        let display = try XCTUnwrap(Bezels.parse(name: "Studio Display XDR 2026 On Dark Background"))
        XCTAssertEqual(display.device, "Studio Display XDR 2026")
        XCTAssertEqual(display.color, "Dark Background")

        XCTAssertNil(Bezels.parse(name: "Screenshot 2026-12-01"))
        XCTAssertNil(Bezels.parse(name: "Silver - Portrait"))
    }

    func testCategories() {
        XCTAssertEqual(Bezels.category(of: "iPhone 17 Pro"), .iPhone)
        XCTAssertEqual(Bezels.category(of: #"iPad Pro (M5) 13""#), .iPad)
        XCTAssertEqual(Bezels.category(of: #"iMac 24""#), .mac)
        XCTAssertEqual(Bezels.category(of: "MacBook Pro 14"), .mac)
        XCTAssertEqual(Bezels.category(of: "Studio Display"), .mac)
        XCTAssertEqual(Bezels.category(of: "Apple Watch Ultra 3"), .watch)
        XCTAssertEqual(Bezels.category(of: "AW Ultra 3"), .watch)
        XCTAssertEqual(Bezels.category(of: "Apple TV 4K"), .other)
    }

    func testTheScreenHoleIsFoundWithItsCorner() throws {
        let image = deviceFrame(width: 400, height: 800, hole: CGRect(x: 40, y: 60, width: 320, height: 680), corner: 40)
        let hole = try XCTUnwrap(Bezels.screenHole(of: image))
        XCTAssertEqual(hole.rect[0], 40, accuracy: 1)
        XCTAssertEqual(hole.rect[1], 60, accuracy: 1)
        XCTAssertEqual(hole.rect[2], 320, accuracy: 2)
        XCTAssertEqual(hole.rect[3], 680, accuracy: 2)
        XCTAssertEqual(hole.corner, 40, accuracy: 6)
    }

    func testAPictureWithNoHoleOrAnOpenOneIsRefused() {
        let solid = deviceFrame(width: 200, height: 300, hole: nil, corner: 0)
        XCTAssertNil(Bezels.screenHole(of: solid))
        // The clear middle runs out to the edge: not a device around a screen.
        let open = deviceFrame(width: 200, height: 300, hole: CGRect(x: 0, y: 100, width: 200, height: 100), corner: 0)
        XCTAssertNil(Bezels.screenHole(of: open))
    }

    func testInstallingCopiesFramesFindsTheirHolesAndGroupsThem() throws {
        let source = try scratchFolder(self), folder = try scratchFolder(self)
        let png = source.appendingPathComponent("PNG")
        try FileManager.default.createDirectory(at: png, withIntermediateDirectories: true)
        let hidden = source.appendingPathComponent(".DropDMGBackground")
        try FileManager.default.createDirectory(at: hidden, withIntermediateDirectories: true)
        let tall = deviceFrame(width: 200, height: 400, hole: CGRect(x: 20, y: 20, width: 160, height: 360), corner: 20)
        let wide = deviceFrame(width: 400, height: 200, hole: CGRect(x: 20, y: 20, width: 360, height: 160), corner: 20)
        try writePNG(tall, to: png.appendingPathComponent("iPad Pro (M5) 11\" - Silver - Portrait.png"))
        try writePNG(wide, to: png.appendingPathComponent("iPad Pro (M5) 11\" - Silver - Landscape.png"))
        try writePNG(tall, to: png.appendingPathComponent("iPad Pro (M5) 11\" - Space Black - Portrait.png"))
        try writePNG(tall, to: png.appendingPathComponent("iPhone 17 - Sage - Portrait.png"))
        try writePNG(testImage(width: 100, height: 100), to: png.appendingPathComponent("Readme.png"))
        try writePNG(tall, to: hidden.appendingPathComponent("Bezel - Background - Portrait.png"))

        let result = try Bezels.install(from: [source], into: folder)
        XCTAssertEqual(result.added.count, 4)
        XCTAssertEqual(result.skipped.map(\.0), ["Readme.png"])

        let devices = Bezels.group(Bezels.installed(in: folder))
        XCTAssertEqual(devices.map(\.name), ["iPhone 17", #"iPad Pro (M5) 11""#])
        let ipad = devices[1]
        XCTAssertEqual(ipad.colors, ["Silver", "Space Black"])
        XCTAssertEqual(ipad.bezel(color: "Silver", aspect: 16.0 / 9)?.orientation, .landscape)
        XCTAssertEqual(ipad.bezel(color: "Silver", aspect: 3.0 / 4)?.orientation, .portrait)
        XCTAssertEqual(ipad.bezel(color: "Gold", aspect: 3.0 / 4)?.color, "Silver")

        let one = try XCTUnwrap(Bezels.bezel(id: #"iPhone 17 - Sage - Portrait"#, in: folder))
        XCTAssertTrue(FileManager.default.fileExists(atPath: Bezels.imageURL(one, in: folder).path))

        // Installing again replaces rather than doubles; removing clears files and index.
        try Bezels.install(from: [source], into: folder)
        XCTAssertEqual(Bezels.installed(in: folder).count, 4)
        try Bezels.remove([one.id], from: folder)
        XCTAssertEqual(Bezels.installed(in: folder).count, 3)
        XCTAssertFalse(FileManager.default.fileExists(atPath: Bezels.imageURL(one, in: folder).path))
        try Bezels.remove(from: folder)
        XCTAssertTrue(Bezels.installed(in: folder).isEmpty)
    }

    /// A recording gets the installed picture of its kind, held its way round, keeping the
    /// device and colour chosen before where they fit.
    func testARecordingGetsAPictureOfItsKind() {
        func b(_ name: String, w: Int, h: Int) -> Bezels.Bezel {
            let p = Bezels.parse(name: name)!
            return Bezels.Bezel(id: name, device: p.device, color: p.color, orientation: p.orientation,
                                category: Bezels.category(of: p.device), width: w + 100, height: h + 100,
                                screen: [50, 50, w, h], screenCorner: 0)
        }
        let devices = Bezels.group([
            b("iPhone 17 Pro - Silver - Portrait", w: 1206, h: 2622),
            b("iPhone 18 Pro - Silver - Portrait", w: 1206, h: 2622),
            b("iPhone 18 Pro - Silver - Landscape", w: 2622, h: 1206),
            b("iPhone 18 Pro - Glacier - Portrait", w: 1206, h: 2622),
            b("iPhone 18 Pro Max - Silver - Portrait", w: 1320, h: 2868),
            b("iPhone Duo - Night Sky - Inner Open Portrait", w: 2007, h: 2853),
            b("iPhone Duo - Night Sky - Outer Closed Portrait", w: 1398, h: 2034),
            b(#"iPad Pro (M5) 11" - Silver - Portrait"#, w: 1668, h: 2420),
            b(#"iPad Pro (M5) 11" - Silver - Landscape"#, w: 2420, h: 1668),
            b("iMac M4 24-inch Blue", w: 4480, h: 2520),
            b("MacBook Pro M5 14-inch Silver", w: 3024, h: 1964),
            b("AW Ultra 4 - Natural + Trail Loop Sand", w: 422, h: 514),
        ])
        func pick(_ w: Int, _ h: Int, current: String? = nil, size: DeviceSize = .pro) -> String? {
            Bezels.pick(forScreen: CGSize(width: w, height: h), among: devices,
                        current: current.flatMap { id in devices.flatMap(\.bezels).first { $0.id == id } }, size: size)?.id
        }
        XCTAssertEqual(pick(1206, 2622), "iPhone 18 Pro - Silver - Portrait", "the latest Pro")
        XCTAssertEqual(pick(2622, 1206), "iPhone 18 Pro - Silver - Landscape")
        XCTAssertEqual(pick(1320, 2868, size: .proMax), "iPhone 18 Pro Max - Silver - Portrait")
        XCTAssertEqual(pick(2622, 1206, current: "iPhone 18 Pro - Glacier - Portrait"), "iPhone 18 Pro - Silver - Landscape",
                       "Glacier has no landscape picture: the device stays, held the recording's way")
        XCTAssertEqual(pick(1206, 2622, current: "iPhone 17 Pro - Silver - Portrait"), "iPhone 17 Pro - Silver - Portrait")
        XCTAssertEqual(pick(2007, 2853), "iPhone Duo - Night Sky - Inner Open Portrait")
        XCTAssertEqual(pick(1398, 2034), "iPhone Duo - Night Sky - Outer Closed Portrait")
        XCTAssertEqual(pick(2048, 2732), #"iPad Pro (M5) 11" - Silver - Portrait"#)
        XCTAssertEqual(pick(2732, 2048), #"iPad Pro (M5) 11" - Silver - Landscape"#)
        XCTAssertEqual(pick(2880, 1800), "MacBook Pro M5 14-inch Silver", "16:10 is a MacBook's shape")
        XCTAssertEqual(pick(1920, 1080), "iMac M4 24-inch Blue", "16:9 an iMac's")
        XCTAssertEqual(pick(1920, 1080, current: #"iPad Pro (M5) 11" - Silver - Portrait"#), "iMac M4 24-inch Blue",
                       "a device of another kind is replaced")
        XCTAssertEqual(pick(410, 502), "AW Ultra 4 - Natural + Trail Loop Sand")
        XCTAssertNil(Bezels.pick(forScreen: CGSize(width: 410, height: 502), among: devices.filter { $0.category != .watch }))
    }

    /// A style naming a picture (`bezel:<id>`) draws the recording inside it: the picture's
    /// own colour round the screen, the recording in its hole, both centred in the frame.
    func testARecordingIsDrawnInsideAnInstalledFrame() throws {
        let folder = try scratchFolder(self), frames = folder.appendingPathComponent("Frames")
        // A green device, 1200 × 2400, its screen hole the middle 1000 × 2200.
        let frame = deviceFrame(width: 1200, height: 2400, hole: CGRect(x: 100, y: 100, width: 1000, height: 2200), corner: 80,
                                body: CGColor(srgbRed: 0.1, green: 0.8, blue: 0.2, alpha: 1))
        let png = folder.appendingPathComponent("Test Phone - Green - Portrait.png")
        try writePNG(frame, to: png)
        try Bezels.install(from: [png], into: frames)

        // A red recording of the hole's shape.
        let shot = folder.appendingPathComponent("Shot.png")
        let ctx = CGContext(data: nil, width: 500, height: 1100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0.9, green: 0.1, blue: 0.1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 500, height: 1100))
        try writePNG(ctx.makeImage()!, to: shot)

        let out = folder.appendingPathComponent("out.png")
        let run = try runCLI([shot.path, out.path, "--res", "1080p", "--preset", "static", "--still-time", "0.4",
                              "--bg", "solid", "--color1", "#000000", "--flat", "--device", "bezel:Test Phone - Green - Portrait"],
                             environment: ["ORBITO_BEZELS_FOLDER": frames.path])
        XCTAssertEqual(run.status, 0, run.output)
        XCTAssertFalse(run.output.contains("[bezel]"), run.output)
        let image = try pixels(of: out)
        // Along the middle row from the left: black background, then green, then red.
        let y = image.height / 2
        var seen: [String] = []
        for x in 0..<image.width {
            let i = (y * image.width + x) * 4
            let (r, g) = (Int(image.bytes[i]), Int(image.bytes[i + 1]))
            let c = g > 120 && r < 90 ? "green" : r > 150 && g < 90 ? "red" : r + g < 40 ? "black" : nil
            if let c, seen.last != c { seen.append(c) }
        }
        XCTAssertEqual(seen, ["black", "green", "red", "green", "black"])
    }

    /// Bezelcut's own frames are always there: listed with the installed ones, picked for a
    /// recording when nothing's installed, and named by their whole device model id.
    func testOrbitosOwnFramesAreAlwaysThere() throws {
        let empty = try scratchFolder(self)
        let devices = Bezels.devices(in: empty)
        let phone = try XCTUnwrap(devices.first { $0.name == "iPhone 18 Pro" })
        XCTAssertEqual(phone.category, .iPhone)
        XCTAssertEqual(phone.colors.first, "Silver")
        XCTAssertTrue(phone.bezels.allSatisfy(\.isBuiltIn))

        let upright = try XCTUnwrap(Bezels.pick(forScreen: CGSize(width: 1206, height: 2622), among: devices))
        XCTAssertEqual(Bezels.modelID(upright), "frame:iphone-18-pro/silver")
        XCTAssertEqual(upright.screen[2...].map { $0 }, [1206, 2622])
        let onItsSide = try XCTUnwrap(Bezels.pick(forScreen: CGSize(width: 2622, height: 1206), among: devices, color: "Burgundy"))
        XCTAssertEqual(Bezels.modelID(onItsSide), "frame:iphone-18-pro/burgundy/landscape")
        let max = try XCTUnwrap(Bezels.pick(forScreen: CGSize(width: 1320, height: 2868), among: devices, size: .proMax))
        XCTAssertEqual(max.device, "iPhone 18 Pro Max")

        // Each kind of recording has a frame of its own.
        func model(_ w: Int, _ h: Int, size: DeviceSize = .pro) -> String? {
            Bezels.pick(forScreen: CGSize(width: w, height: h), among: devices, size: size).map(Bezels.modelID)
        }
        XCTAssertEqual(model(1080, 2400, size: .android), "frame:pixel-10-pro/obsidian")
        XCTAssertEqual(model(1344, 2992, size: .pixelXl), "frame:pixel-10-pro-xl/obsidian")
        XCTAssertEqual(model(3120, 1440, size: .galaxy), "frame:galaxy-s26-ultra/black/landscape")
        // iPhone 17 and iPhone Air are drawn as themselves, whichever iPhone frame was shown before.
        XCTAssertEqual(model(1206, 2622, size: .iphone17), "frame:iphone-17/lavender")
        XCTAssertEqual(model(2736, 1260, size: .air), "frame:iphone-air/sky-blue/landscape")
        let wasPro = try XCTUnwrap(Bezels.pick(forScreen: CGSize(width: 1206, height: 2622), among: devices))
        XCTAssertEqual(Bezels.pick(forScreen: CGSize(width: 1206, height: 2622), among: devices, current: wasPro,
                                   size: .iphone17, color: "Sage").map(Bezels.modelID), "frame:iphone-17/sage")
        // Picking another Android phone changes the frame, in that phone's colour where it has it.
        let pixel = try XCTUnwrap(Bezels.pick(forScreen: CGSize(width: 1280, height: 2856), among: devices, size: .android, color: "Jade"))
        XCTAssertEqual(Bezels.modelID(pixel), "frame:pixel-10-pro/jade")
        let galaxy = Bezels.pick(forScreen: CGSize(width: 1280, height: 2856), among: devices, current: pixel, size: .galaxy, color: "White")
        XCTAssertEqual(galaxy.map(Bezels.modelID), "frame:galaxy-s26-ultra/white")
        XCTAssertEqual(model(2007, 2853), "frame:iphone-duo-inner/night-sky")
        XCTAssertEqual(model(1398, 2034), "frame:iphone-duo-outer/night-sky")
        XCTAssertEqual(model(1668, 2420), "frame:ipad-pro-11/silver")
        XCTAssertEqual(model(2752, 2064), "frame:ipad-pro-13/silver/landscape")
        XCTAssertEqual(model(3024, 1964), "frame:macbook-pro-14-oled/silver", "the newest of two the same shape")
        XCTAssertEqual(model(1920, 1080), "frame:imac-24/silver", "a computer, not the display of the same shape")
        // A display picked as the device is shown in its own frame, in its finish (Silver only).
        XCTAssertEqual(model(1920, 1080, size: .monitor), "frame:studio-display/silver")
        XCTAssertEqual(model(1920, 1080, size: .monitorXdr), "frame:studio-display-xdr/silver")
        let xdr = Bezels.pick(forScreen: CGSize(width: 1920, height: 1080), among: devices, size: .monitorXdr, color: "Black")
        XCTAssertEqual(xdr.map(Bezels.modelID), "frame:studio-display-xdr/silver")
        // Picking the other display changes the frame; a laptop's recording keeps the frame shown.
        let other = Bezels.pick(forScreen: CGSize(width: 1920, height: 1080), among: devices, current: xdr, size: .monitor)
        XCTAssertEqual(other.map(Bezels.modelID), "frame:studio-display/silver")
        let kept = Bezels.pick(forScreen: CGSize(width: 1920, height: 1080), among: devices, current: xdr, size: .laptop)
        XCTAssertEqual(kept.map(Bezels.modelID), "frame:studio-display-xdr/silver")
        // A computer's frame chosen for a display's recording stays.
        let imac = Bezels.pick(forScreen: CGSize(width: 1920, height: 1080), among: devices)
        let stays = Bezels.pick(forScreen: CGSize(width: 1920, height: 1080), among: devices, current: imac, size: .monitorXdr)
        XCTAssertEqual(stays.map(Bezels.modelID), "frame:imac-24/silver")
        // The iMac picked as the device is shown in its frame, in its colour, whatever was shown.
        XCTAssertEqual(model(1920, 1080, size: .imac), "frame:imac-24/silver")
        let mbp = Bezels.pick(forScreen: CGSize(width: 3024, height: 1964), among: devices, color: "Space Black")
        XCTAssertEqual(mbp.map(Bezels.modelID), "frame:macbook-pro-14-oled/space-black")
        let blue = Bezels.pick(forScreen: CGSize(width: 1920, height: 1080), among: devices, current: mbp, size: .imac, color: "Blue")
        XCTAssertEqual(blue.map(Bezels.modelID), "frame:imac-24/blue")
        XCTAssertEqual(model(374, 446), "frame:apple-watch/jet-black")
        XCTAssertEqual(Bezels.pick(forScreen: CGSize(width: 374, height: 446), among: devices, size: .watch, color: "Rose Gold").map(Bezels.modelID), "frame:apple-watch/rose-gold")
        XCTAssertEqual(model(410, 502), "frame:apple-watch-ultra/natural-titanium")
        XCTAssertEqual(model(422, 514), "frame:apple-watch-ultra-4/natural-titanium")
        XCTAssertEqual(model(422, 514, size: .watchUltra), "frame:apple-watch-ultra/natural-titanium")
        let ultra4 = try XCTUnwrap(Bezels.pick(forScreen: CGSize(width: 410, height: 502), among: devices, size: .watchUltra4, color: "Black Titanium"))
        XCTAssertEqual(ultra4.id, "frame:apple-watch-ultra-4/black-titanium")
        XCTAssertEqual(ultra4.device, "Apple Watch Ultra 4")
        XCTAssertEqual(Array(ultra4.screen.suffix(2)), [422, 514])
        XCTAssertEqual(Bezels.pick(forScreen: CGSize(width: 1440, height: 3120), among: devices, size: .galaxy, color: "Pink Gold").map(Bezels.modelID), "frame:galaxy-s26-ultra/pink-gold")

        XCTAssertEqual(Bezels.bezelID(deviceModel: "frame:iphone-18-pro/silver"), "frame:iphone-18-pro/silver")
        XCTAssertEqual(Bezels.bezelID(deviceModel: "frame:android-phone/black/landscape"), "frame:pixel-10-pro/obsidian/landscape")
        XCTAssertEqual(Bezels.bezelID(deviceModel: "frame:studio-display-xdr/black"), "frame:studio-display-xdr/silver")
        XCTAssertEqual(Bezels.bezelID(deviceModel: "frame:apple-watch-ultra/natural"), "frame:apple-watch-ultra/natural-titanium")
        XCTAssertEqual(Bezels.bezelID(deviceModel: "frame:apple-watch-ultra/black"), "frame:apple-watch-ultra/black-titanium")
        XCTAssertEqual(Bezels.bezel(id: "frame:iphone-18-pro/silver", in: empty), upright)
        XCTAssertNil(Bezels.bezel(id: "frame:iphone-18-pro/mauve", in: empty))
    }

    /// A device that's both installed and Bezelcut's own is one device: the installed pictures
    /// are used in the colours both come in, Bezelcut's in the colours only it has.
    func testAnInstalledFrameComesBeforeOrbitosOwn() throws {
        let folder = try scratchFolder(self), frames = folder.appendingPathComponent("Frames")
        let png = folder.appendingPathComponent("iPhone 18 Pro - Silver - Portrait.png")
        try writePNG(deviceFrame(width: 1350, height: 2760, hole: CGRect(x: 72, y: 69, width: 1206, height: 2622), corner: 180), to: png)
        try Bezels.install(from: [png], into: frames)
        let phone = try XCTUnwrap(Bezels.devices(in: frames).first { $0.name == "iPhone 18 Pro" })
        XCTAssertEqual(phone.bezel(color: "Silver", aspect: 1206.0 / 2622)?.id, "iPhone 18 Pro - Silver - Portrait")
        XCTAssertEqual(phone.bezel(color: "Orange", aspect: 1206.0 / 2622)?.id, "frame:iphone-18-pro/orange")
        XCTAssertEqual(phone.bezel(color: "Silver", aspect: 2622.0 / 1206)?.id, "frame:iphone-18-pro/silver/landscape",
                       "only Bezelcut's comes on its side here")
    }

    /// A style naming one of Bezelcut's own frames draws the recording in it with nothing
    /// installed: silver rim, black border, then the recording, centred.
    func testARecordingIsDrawnInsideOrbitosOwnFrame() throws {
        let folder = try scratchFolder(self)
        let shot = folder.appendingPathComponent("Shot.png")
        let ctx = CGContext(data: nil, width: 603, height: 1311, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0.9, green: 0.1, blue: 0.1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 603, height: 1311))
        try writePNG(ctx.makeImage()!, to: shot)

        let out = folder.appendingPathComponent("out.png")
        let run = try runCLI([shot.path, out.path, "--res", "1080p", "--preset", "static", "--still-time", "0.4",
                              "--bg", "solid", "--color1", "#0000ff", "--flat", "--device", "frame:iphone-18-pro/silver"],
                             environment: ["ORBITO_BEZELS_FOLDER": folder.appendingPathComponent("None").path])
        XCTAssertEqual(run.status, 0, run.output)
        XCTAssertFalse(run.output.contains("[device-model]"), run.output)
        let image = try pixels(of: out)
        let y = image.height / 2
        var seen: [String] = []
        for x in 0..<image.width {
            let i = (y * image.width + x) * 4
            let (r, g, b) = (Int(image.bytes[i]), Int(image.bytes[i + 1]), Int(image.bytes[i + 2]))
            let c = b > 150 && r < 90 ? "blue" : r > 150 && g < 90 ? "red" : r > 170 && g > 170 && b > 170 ? "silver" : r + g + b < 40 ? "black" : nil
            if let c, seen.last != c { seen.append(c) }
        }
        XCTAssertEqual(seen, ["blue", "silver", "black", "red", "black", "silver", "blue"])
    }

    /// A device picture: clear all round, an opaque body, and a clear screen hole with round
    /// corners (`hole` in top-left coordinates).
    private func deviceFrame(width: Int, height: Int, hole: CGRect?, corner: CGFloat,
                             body: CGColor = CGColor(red: 0.2, green: 0.2, blue: 0.22, alpha: 1)) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(body)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 6, y: 6, width: width - 12, height: height - 12), cornerWidth: 10, cornerHeight: 10, transform: nil))
        ctx.fillPath()
        if let hole {
            let flipped = CGRect(x: hole.minX, y: CGFloat(height) - hole.maxY, width: hole.width, height: hole.height)
            ctx.setBlendMode(.clear)
            let r = min(corner, hole.width / 2, hole.height / 2)
            ctx.addPath(CGPath(roundedRect: flipped, cornerWidth: r, cornerHeight: r, transform: nil))
            ctx.fillPath()
        }
        return ctx.makeImage()!
    }
}
