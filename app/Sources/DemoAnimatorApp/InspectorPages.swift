import AnimatorKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Loads and caches downsampled thumbnails for user-picked files off the main thread, so SwiftUI
/// `body` never performs synchronous disk I/O when re-evaluating inspector rows.
private enum InspectorImageCache {
    @MainActor private static let cache: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 48
        return c
    }()

    @MainActor static func cached(for url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    @MainActor static func store(_ image: NSImage, for url: URL) {
        cache.setObject(image, forKey: url as NSURL)
    }

    nonisolated static func loadThumbnail(url: URL, maxPixel: Int = 256) -> NSImage? {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
        return NSImage(contentsOf: url)
    }
}

private struct CachedFileImage<Placeholder: View>: View {
    let url: URL
    @ViewBuilder let placeholder: () -> Placeholder
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let img = image ?? InspectorImageCache.cached(for: url) {
                Image(nsImage: img).resizable().scaledToFill()
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            if let hit = InspectorImageCache.cached(for: url) {
                image = hit
                return
            }
            let target = url
            let decoded = await Task.detached(priority: .userInitiated) {
                InspectorImageCache.loadThumbnail(url: target)
            }.value
            if let decoded {
                InspectorImageCache.store(decoded, for: target)
                image = decoded
            }
        }
    }
}

// The inspector's pages, laid out like Matte's: Canvas (the frame and what's behind the
// device), Scene (effects and the studio light), and Video (the device and the recording in
// it: its look, where it sits, its shadow, how it comes and goes, its sound, crop and taps).

// MARK: - Canvas: background

/// Matte's four kinds of background. Bezelcut's own (colours from the video, the recording
/// blurred) sit inside them.
enum BackgroundKind: Hashable {
    case media, colour, gradient, clear

    init(_ mode: BackgroundMode) {
        switch mode {
        case .image, .video, .blur: self = .media
        case .solid: self = .colour
        case .auto, .gradient: self = .gradient
        case .transparent: self = .clear
        }
    }
}

struct GradientPreset: Identifiable {
    let id: String
    let top: Rgb
    let bottom: Rgb

    static let all: [GradientPreset] = [
        GradientPreset(id: "Indigo", top: Rgb(r: 0.36, g: 0.42, b: 0.98), bottom: Rgb(r: 0.09, g: 0.07, b: 0.25)),
        GradientPreset(id: "Sunset", top: Rgb(r: 1.0, g: 0.62, b: 0.36), bottom: Rgb(r: 0.85, g: 0.22, b: 0.45)),
        GradientPreset(id: "Ocean", top: Rgb(r: 0.2, g: 0.65, b: 0.95), bottom: Rgb(r: 0.05, g: 0.18, b: 0.45)),
        GradientPreset(id: "Mint", top: Rgb(r: 0.62, g: 0.95, b: 0.82), bottom: Rgb(r: 0.1, g: 0.52, b: 0.52)),
        GradientPreset(id: "Lavender", top: Rgb(r: 0.86, g: 0.8, b: 1.0), bottom: Rgb(r: 0.48, g: 0.38, b: 0.85)),
        GradientPreset(id: "Peach", top: Rgb(r: 1.0, g: 0.87, b: 0.76), bottom: Rgb(r: 0.97, g: 0.55, b: 0.55)),
        GradientPreset(id: "Graphite", top: Rgb(r: 0.3, g: 0.31, b: 0.35), bottom: Rgb(r: 0.07, g: 0.07, b: 0.09)),
        GradientPreset(id: "Forest", top: Rgb(r: 0.45, g: 0.75, b: 0.42), bottom: Rgb(r: 0.06, g: 0.25, b: 0.18)),
        GradientPreset(id: "Candy", top: Rgb(r: 1.0, g: 0.56, b: 0.8), bottom: Rgb(r: 0.55, g: 0.35, b: 1.0)),
        GradientPreset(id: "Dawn", top: Rgb(r: 0.98, g: 0.92, b: 0.8), bottom: Rgb(r: 0.55, g: 0.7, b: 0.92)),
        GradientPreset(id: "Ember", top: Rgb(r: 0.98, g: 0.42, b: 0.2), bottom: Rgb(r: 0.25, g: 0.03, b: 0.08)),
    ]
}

extension Rgb {
    func near(_ o: Rgb) -> Bool { abs(r - o.r) + abs(g - o.g) + abs(b - o.b) < 0.03 }
    var swiftUI: Color { Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b)) }
}

struct BackgroundSection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    @State private var colourHover = HoverReporter<String>()

    private static let solids: [(String, Rgb)] = [
        ("White", Rgb(r: 1, g: 1, b: 1)), ("Paper", Rgb(r: 0.96, g: 0.96, b: 0.97)),
        ("Mist", Rgb(r: 0.88, g: 0.89, b: 0.91)), ("Stone", Rgb(r: 0.56, g: 0.56, b: 0.58)),
        ("Charcoal", Rgb(r: 0.11, g: 0.11, b: 0.12)), ("Black", Rgb(r: 0, g: 0, b: 0)),
        ("Navy", Rgb(r: 0.06, g: 0.1, b: 0.24)), ("Blue", Rgb(r: 0.04, g: 0.52, b: 1)),
        ("Indigo", Rgb(r: 0.37, g: 0.36, b: 0.9)), ("Purple", Rgb(r: 0.75, g: 0.35, b: 0.95)),
        ("Pink", Rgb(r: 1, g: 0.22, b: 0.37)), ("Orange", Rgb(r: 1, g: 0.62, b: 0.04)),
        ("Yellow", Rgb(r: 1, g: 0.84, b: 0.04)), ("Green", Rgb(r: 0.19, g: 0.82, b: 0.35)),
    ]

    var body: some View {
        @Bindable var model = model
        InspectorSection("Background") {
            InspectorSegmented(nil, selection: kind, items: [
                SegmentItem(BackgroundKind.media, "Media"), SegmentItem(BackgroundKind.colour, "Colour"),
                SegmentItem(BackgroundKind.gradient, "Gradient"), SegmentItem(BackgroundKind.clear, "Clear"),
            ])
            switch BackgroundKind(model.backgroundMode) {
            case .media: media
            case .colour: colour
            case .gradient: gradient
            case .clear:
                Text("Nothing behind the device: export a PNG or ProRes 4444 video to keep the transparency.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.backgroundMode != .transparent {
                Toggle("Even to the Edges", isOn: $model.style.bgEven)
                    .help("The same brightness all over: white is pure white into the corners. Off, the corners are a little darker.")
            }
        }
        if [.auto, .gradient, .solid].contains(model.backgroundMode) {
            PatternSection()
        }
        if [.image, .video, .blur].contains(model.backgroundMode) {
            BackgroundBlendSection(preview: preview)
        }
        if model.backgroundMode != .transparent {
            BackgroundMotionSection()
        }
    }

    private var kind: Binding<BackgroundKind> {
        Binding(get: { BackgroundKind(model.backgroundMode) }, set: { k in
            guard k != BackgroundKind(model.backgroundMode) else { return }
            switch k {
            case .media: model.backgroundMode = .blur
            case .colour: model.backgroundMode = .solid
            case .gradient: model.backgroundMode = preview.palette.count == 2 ? .auto : .gradient
            case .clear: model.backgroundMode = .transparent
            }
        })
    }

    // Media: the recording blurred, an image or a video of your own.

    @ViewBuilder private var media: some View {
        @Bindable var model = model
        let picked = Binding<String>(
            get: {
                switch model.backgroundMode {
                case .blur: return "blur"
                case .video: return "video"
                case .image: return Wallpapers.name(of: model.backgroundImage).map { "wp:" + $0 } ?? "image"
                default: return ""
                }
            },
            set: { key in
                switch key {
                case "blur": model.backgroundMode = .blur
                case "image":
                    if model.backgroundImage == nil || Wallpapers.name(of: model.backgroundImage) != nil {
                        model.chooseBackgroundImage()
                    } else {
                        model.backgroundMode = .image
                    }
                case "video":
                    if model.backgroundVideo == nil { model.chooseBackgroundVideo() } else { model.backgroundMode = .video }
                default:
                    if key.hasPrefix("wp:"), let url = Wallpapers.installed(String(key.dropFirst(3))) {
                        model.backgroundImage = url
                        model.backgroundMode = .image
                    }
                }
            })
        let ownImage = Wallpapers.name(of: model.backgroundImage) == nil ? model.backgroundImage : nil
        InspectorTiles(title: "Media", selection: picked, items: [
                TileItem("blur", "Blurred", help: "The recording itself, blurred and dimmed behind the device") {
                    ZStack {
                        LinearGradient(colors: preview.palette.count == 2 ? preview.palette.map(\.swiftUI) : [.gray, .black],
                                       startPoint: .top, endPoint: .bottom)
                        Image(systemName: "iphone").font(.system(size: 18, weight: .light)).foregroundStyle(.white.opacity(0.7))
                            .blur(radius: 1.5)
                    }
                },
                TileItem("image", "Image", help: ownImage?.lastPathComponent ?? "Choose an image of your own") {
                    if let url = ownImage {
                        CachedFileImage(url: url) {
                            Image(systemName: "photo").font(.system(size: 17)).foregroundStyle(.secondary)
                        }
                    } else {
                        Image(systemName: "photo").font(.system(size: 17)).foregroundStyle(.secondary)
                    }
                },
                TileItem("video", "Video", help: model.backgroundVideo?.lastPathComponent ?? "Choose a video") {
                    Image(systemName: model.backgroundVideo == nil ? "film" : "film.fill")
                        .font(.system(size: 17)).foregroundStyle(.secondary)
                },
            ], columns: 3, height: 54, fills: true, onHover: previewMedia)
        if !Wallpapers.available.isEmpty {
            InspectorTiles(title: "Wallpapers", selection: picked, items: Wallpapers.available.map { name in
                TileItem("wp:" + name, name) {
                    if let img = Wallpapers.thumbnail(name) {
                        Image(decorative: img, scale: 2).resizable().scaledToFill()
                    }
                }
            }, columns: 6, height: 42, fills: true, showsTitles: false, onHover: previewMedia)
        }
        DropZone(text: "Drop image or video", accepts: { url in
            guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
            if type.conforms(to: .image) {
                model.backgroundImage = url
                model.backgroundMode = .image
                return true
            }
            if type.conforms(to: .movie) {
                model.backgroundVideo = url
                model.backgroundMode = .video
                return true
            }
            return false
        }, choose: { model.chooseBackgroundImage() })
        switch model.backgroundMode {
        case .image:
            if Wallpapers.name(of: model.backgroundImage) == nil {
                LabeledContent("Image") {
                    Button(model.backgroundImage?.lastPathComponent ?? "Choose…") { model.chooseBackgroundImage() }
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            InspectorPair {
                ValueSlider("Soften", value: $model.style.bgImageBlur, in: 0...1, format: .percent,
                            default: 0)
                    .help("Blurs the background image so the device stays the subject")
                ValueSlider("Darken", value: $model.style.bgImageDim, in: 0...0.9, format: .percent,
                            default: 0)
            }
        case .video:
            LabeledContent("Video") {
                Button(model.backgroundVideo?.lastPathComponent ?? "Choose…") { model.chooseBackgroundVideo() }
                    .lineLimit(1).truncationMode(.middle)
            }
            InspectorPair {
                ValueSlider("Soften", value: $model.style.bgVideoBlur, in: 0...1, format: .percent,
                            default: model.restingStyle.bgVideoBlur)
                    .help("Blurs the background video so the device stays the subject")
                ValueSlider("Darken", value: $model.style.bgVideoDim, in: 0...0.9, format: .percent,
                            default: model.restingStyle.bgVideoDim)
            }
        default:
            EmptyView()
        }
    }

    /// What a media tile shows on the canvas while the pointer rests on it.
    private func previewMedia(_ key: String?) {
        guard let key else { model.previewBackground(nil); return }
        switch key {
        case "blur": model.previewBackground(.blurredVideo, name: "Blurred Video")
        case "image":
            if let url = model.backgroundImage, Wallpapers.name(of: url) == nil { model.previewBackground(.image(url), name: url.lastPathComponent) }
        case "video":
            if let url = model.backgroundVideo { model.previewBackground(.video(url), name: url.lastPathComponent) }
        default:
            let name = String(key.dropFirst(3))
            if let url = Wallpapers.bundled(name) { model.previewBackground(.image(url), name: name) }
        }
    }

    // Colour: one flat colour.

    @ViewBuilder private var colour: some View {
        @Bindable var model = model
        let current = model.rgbColor(model.color1)
        let _ = (colourHover.report = { name in
            if let name, let c = Self.solids.first(where: { $0.0 == name })?.1 {
                model.previewBackground(.solid(c), name: name)
            } else {
                model.previewBackground(nil)
            }
        })
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
            ForEach(Self.solids, id: \.0) { name, c in
                SwatchChip(color: c.swiftUI, name: name, size: 26, selected: c.near(current),
                           onHover: { colourHover.changed(name, inside: $0) }) {
                    model.color1 = model.color(c)
                }
            }
        }
        .onDisappear { colourHover.end() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Colours")
        InspectorColorRow("Custom", selection: $model.color1)
    }

    // Gradient: the video's own colours, a ready-made pair, or two of your own.

    @ViewBuilder private var gradient: some View {
        @Bindable var model = model
        InspectorTiles(title: "Gradients", selection: Binding(
            get: {
                if model.backgroundMode == .auto { return "video" }
                let top = model.rgbColor(model.color1), bottom = model.rgbColor(model.color2)
                return GradientPreset.all.first { $0.top.near(top) && $0.bottom.near(bottom) }?.id ?? "custom"
            },
            set: { id in
                if id == "video" {
                    model.backgroundMode = .auto
                } else if let p = GradientPreset.all.first(where: { $0.id == id }) {
                    model.color1 = model.color(p.top)
                    model.color2 = model.color(p.bottom)
                    model.backgroundMode = .gradient
                }
            }), items: gradientTiles, columns: 6, height: 40, fills: true, showsTitles: false, onHover: { id in
                if id == "video" {
                    model.previewBackground(.auto, name: "Colours From the Video")
                } else if let id, let p = GradientPreset.all.first(where: { $0.id == id }) {
                    model.previewBackground(.gradient(top: p.top, bottom: p.bottom), name: p.id)
                } else {
                    model.previewBackground(nil)
                }
            })
        if model.backgroundMode == .auto {
            LabeledContent(preview.isStill ? "From screenshot" : "From video") { PaletteSwatches(colors: preview.palette) }
            if preview.palette.count == 2 {
                Button("Edit as Gradient") { model.usePaletteAsGradient() }
                    .buttonStyle(InspectorPillButtonStyle())
                    .help("Start a custom gradient from the video's colours")
            }
        } else {
            HStack(spacing: 10) {
                InspectorColorRow("Top", selection: $model.color1)
                Button {
                    let top = model.color1
                    model.color1 = model.color2
                    model.color2 = top
                } label: {
                    Image(systemName: "arrow.up.arrow.down").font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Swap top and bottom")
                .accessibilityLabel("Swap gradient colours")
                InspectorColorRow("Bottom", selection: $model.color2)
            }
        }
        InspectorSegmented("Style", selection: $model.style.bgGradient, items: [
            SegmentItem(.linear, "Linear"),
            SegmentItem(.radial, "Radial"),
            SegmentItem(.mesh, "Mesh"),
        ])
        .help("Linear blends from one side to the other; Radial glows from the centre; Mesh blends four soft colour fields")
        if model.style.bgGradient != .radial {
            ValueSlider("Angle", value: $model.style.bgGradientAngleDeg, in: -180...180, format: .degrees,
                        default: defaultStyle.bgGradientAngleDeg)
                .help("Turns the gradient around the frame")
        }
    }

    private var gradientTiles: [TileItem<String>] {
        let video = preview.palette.count == 2 ? preview.palette.map(\.swiftUI) : [Color.gray, Color.black]
        return [TileItem("video", "From Video", help: "The video's own colours") {
            ZStack {
                LinearGradient(colors: video, startPoint: .top, endPoint: .bottom)
                Image(systemName: "sparkles").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
            }
        }] + GradientPreset.all.map { p in
            TileItem(p.id, p.id) {
                LinearGradient(colors: [p.top.swiftUI, p.bottom.swiftUI], startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

struct PatternSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        InspectorSection("Pattern", isOn: Binding(
            get: { model.style.pattern != .none },
            set: { model.style.pattern = $0 ? .dots : .none })) {
            InspectorTiles(title: "Pattern", selection: $model.style.pattern,
                           items: BackgroundPattern.allCases.filter { $0 != .none }.map { p in
                               TileItem(p, p.title) { PatternArt(pattern: p) }
                           }, columns: 6, height: 40, showsTitles: false, onHover: { p in
                               guard let p else { model.previewStyle(nil); return }
                               var look = model.style
                               look.pattern = p
                               model.previewStyle(look, name: p.title)
                           })
            InspectorColorRow("Colour", spoken: "Pattern colour", selection: Binding(get: { model.color(model.style.patternColor) },
                                                          set: { model.style.patternColor = model.rgbColor($0) }))
            HStack(alignment: .center, spacing: 14) {
                VStack(spacing: 12) {
                    ValueSlider("Opacity", value: $model.style.patternOpacity, in: 0.02...0.6, format: .percent,
                                default: model.restingStyle.patternOpacity)
                    ValueSlider("Spacing", value: $model.style.patternSize, in: 0.01...0.2, format: .percent,
                                default: model.restingStyle.patternSize)
                    ValueSlider("Weight", value: $model.style.patternWeight, in: 0.05...0.9, format: .percent,
                                default: model.restingStyle.patternWeight)
                }
                AngleDial(title: "Rotation", degrees: $model.style.patternRotationDeg, range: -90...90, size: 70)
            }
        }
    }
}

/// The background alive: colour fields drifting, satin folding, a light sweeping, orbs floating;
/// and how far it answers the camera, as a distant backdrop does (Matte's stays flat as the
/// camera moves).
struct BackgroundMotionSection: View {
    @Environment(AppModel.self) private var model

    private var colours: Bool { [.auto, .gradient, .solid].contains(model.backgroundMode) }

    var body: some View {
        @Bindable var model = model
        InspectorSection("Background Motion", isOn: Binding(
            get: { model.style.bgMotion != .none },
            set: { model.style.bgMotion = $0 ? (colours ? .aurora : .sweep) : .none })) {
            // Pictures and video have their own colours: only what goes over them.
            let kinds = BackgroundMotion.choices.filter { colours || $0.goesOverPictures }
            InspectorTiles(title: "Background Motion", selection: $model.style.bgMotion,
                           items: kinds.map { m in
                               TileItem(m, m.title, help: m.detail) { Image(systemName: m.symbol).font(.system(size: 15)) }
                           }, columns: 4, height: 50, onHover: { m in
                               guard let m else { model.previewStyle(nil); return }
                               var look = model.style
                               look.bgMotion = m
                               model.previewStyle(look, name: m.title)
                           })
            Text(model.style.bgMotion.detail)
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            InspectorPair {
                ValueSlider("Speed", value: $model.style.bgMotionSpeed, in: 0.25...3, format: .multiplier, default: 1)
                ValueSlider("Intensity", value: $model.style.bgMotionAmount, in: 0.1...2, format: .percent, default: 1)
                    .help("How strongly the motion shows: below 100% it stays closer to the plain background")
            }
        }
        .help("Moves the background slowly, looping over the whole video so a looping video has no seam")
        InspectorSection("Depth") {
            ValueSlider("Parallax", value: $model.style.bgParallax, in: 0...1, format: .percent, default: AppModel.restingParallax)
                .help("The background shifts as the camera turns and pans, and grows a touch as it pushes in, like a distant backdrop. At 0 it stays flat to the frame.")
        }
    }
}

extension BackgroundMotion {
    /// Every motion, in the order the inspector shows them.
    static var choices: [BackgroundMotion] { [.aurora, .silk, .flow, .sweep, .rays, .orbs, .horizon] }

    var title: String {
        switch self {
        case .none: return "None"
        case .aurora: return "Aurora"
        case .sweep: return "Light Sweep"
        case .orbs: return "Orbs"
        case .silk: return "Silk"
        case .flow: return "Flow"
        case .rays: return "Rays"
        case .horizon: return "Horizon"
        }
    }

    var detail: String {
        switch self {
        case .none: return ""
        case .aurora: return "Soft fields of the background's colours drifting and blending."
        case .sweep: return "A soft band of light crossing the frame now and then."
        case .orbs: return "Out-of-focus orbs floating up; nearer ones move more with the camera."
        case .silk: return "Folds of satin in the background's colours, rolling slowly, a sheen on the crests."
        case .flow: return "The background's colours marbling into each other like slow ink."
        case .rays: return "Soft beams of light fanning down from above, slowly turning."
        case .horizon: return "A glowing grid floor running to a horizon, gliding towards you."
        }
    }

    var symbol: String {
        switch self {
        case .none: return "minus"
        case .aurora: return "aqi.medium"
        case .sweep: return "line.diagonal"
        case .orbs: return "bubbles.and.sparkles"
        case .silk: return "water.waves"
        case .flow: return "swirl.circle.righthalf.filled"
        case .rays: return "rays"
        case .horizon: return "perspective"
        }
    }

    /// Whether it adds to the background (and so shows over a picture or video) rather than
    /// remaking it from the background's colours.
    var goesOverPictures: Bool { [.sweep, .rays, .orbs, .horizon].contains(self) }
}

/// A small drawing of a background pattern, for its tile.
struct PatternArt: View {
    let pattern: BackgroundPattern

    var body: some View {
        Canvas { ctx, size in
            let ink = GraphicsContext.Shading.color(.primary.opacity(0.75))
            let step: CGFloat = 7
            switch pattern {
            case .dots:
                for x in stride(from: step / 2, to: size.width, by: step) {
                    for y in stride(from: step / 2, to: size.height, by: step) {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 1.2, y: y - 1.2, width: 2.4, height: 2.4)), with: ink)
                    }
                }
            case .grid:
                var p = Path()
                for x in stride(from: 0, through: size.width, by: step) { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height)) }
                for y in stride(from: 0, through: size.height, by: step) { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)) }
                ctx.stroke(p, with: ink, lineWidth: 0.8)
            case .lines:
                var p = Path()
                for y in stride(from: step / 2, through: size.height, by: step) { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)) }
                ctx.stroke(p, with: ink, lineWidth: 1)
            case .checks:
                for (i, x) in stride(from: 0, to: size.width, by: step).enumerated() {
                    for (j, y) in stride(from: 0, to: size.height, by: step).enumerated() where (i + j) % 2 == 0 {
                        ctx.fill(Path(CGRect(x: x, y: y, width: step, height: step)), with: .color(.primary.opacity(0.4)))
                    }
                }
            case .diagonal:
                var p = Path()
                for d in stride(from: -size.height, through: size.width, by: step) {
                    p.move(to: CGPoint(x: d, y: size.height)); p.addLine(to: CGPoint(x: d + size.height, y: 0))
                }
                ctx.stroke(p, with: ink, lineWidth: 1)
            case .waves:
                var p = Path()
                for y in stride(from: step / 2, through: size.height, by: step) {
                    p.move(to: CGPoint(x: 0, y: y))
                    for x in stride(from: 0, through: size.width, by: 1) {
                        p.addLine(to: CGPoint(x: x, y: y + sin(x / 3) * 1.6))
                    }
                }
                ctx.stroke(p, with: ink, lineWidth: 0.9)
            case .none:
                break
            }
        }
        .padding(5)
        .accessibilityHidden(true)
    }
}

/// Colour tint blended over a media background (image, wallpaper, video or blurred video).
struct BackgroundBlendSection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    private static let modes: [BackgroundBlend] = [.multiply, .screen, .overlay, .softLight, .color]

    var body: some View {
        @Bindable var model = model
        InspectorSection("Blend", isOn: Binding(
            get: { model.style.bgBlend != .none },
            set: { on in
                if on {
                    if model.style.bgBlend == .none { model.style.bgBlend = .multiply }
                    if model.style.bgBlendOpacity < 0.05 { model.style.bgBlendOpacity = defaultStyle.bgBlendOpacity }
                } else {
                    model.style.bgBlend = .none
                }
            })) {
            InspectorTiles(title: "Mode", selection: $model.style.bgBlend,
                           items: Self.modes.map { m in
                               TileItem(m, m.title, help: m.help) {
                                   BlendModeArt(mode: m, tint: model.style.bgBlendColor.swiftUI)
                               }
                           }, columns: 5, height: 38, fills: true, onHover: { hovered in
                               guard let hovered else { model.previewStyle(nil); return }
                               var look = model.style
                               look.bgBlend = hovered
                               model.previewStyle(look, name: hovered.title)
                           })
            InspectorColorRow("Colour", spoken: "Blend colour", selection: Binding(
                get: { model.color(model.style.bgBlendColor) },
                set: { model.style.bgBlendColor = model.rgbColor($0) }))
            if let accent = preview.palette.first {
                Button("Match Video Colour") {
                    model.style.bgBlendColor = accent
                }
                .buttonStyle(InspectorPillButtonStyle())
                .help("Uses the recording's main colour as the tint")
            }
            ValueSlider("Strength", value: $model.style.bgBlendOpacity, in: 0.05...1, format: .percent,
                        default: defaultStyle.bgBlendOpacity)
        }
        .help("Blends a colour over the background media for depth and colour grading")
    }
}

extension BackgroundBlend {
    var title: String {
        switch self {
        case .none: return "None"
        case .multiply: return "Multiply"
        case .screen: return "Screen"
        case .overlay: return "Overlay"
        case .softLight: return "Soft"
        case .color: return "Colour"
        }
    }

    var help: String {
        switch self {
        case .none: return "No colour blend"
        case .multiply: return "Multiply: deepens the photo with a rich colour wash"
        case .screen: return "Screen: lifts the shadows for an airy, pastel look"
        case .overlay: return "Overlay: boosts contrast while tinting the midtones"
        case .softLight: return "Soft Light: gentle studio colour grading"
        case .color: return "Colour: monochrome duotone keeping the photo's light and dark"
        }
    }
}

/// A small visual tile previewing a blend mode over a greyscale gradient.
struct BlendModeArt: View {
    let mode: BackgroundBlend
    let tint: Color

    private var swiftUIBlend: BlendMode {
        switch mode {
        case .none: return .normal
        case .multiply: return .multiply
        case .screen: return .screen
        case .overlay: return .overlay
        case .softLight: return .softLight
        case .color: return .color
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.88), Color(white: 0.2)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            tint.blendMode(swiftUIBlend)
        }
        .compositingGroup()
        .accessibilityHidden(true)
    }
}

// MARK: - Scene: effects and the studio light

struct ScenePage: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        @Bindable var model = model
        let resting = model.restingStyle
        MultiDeviceSection()
        InspectorGroupHeader("Stage")
            .task(id: "\(model.studioImageKey)|\(model.style.stageProps)") { model.refreshStageImages() }
        StageSection()
        RenderedSceneSection()
        InspectorGroupHeader("Camera")
        SceneCameraSection()
        InspectorGroupHeader("Effects")
        InspectorSection("Motion Blur", isOn: Binding(get: { model.style.motionBlur > 0 },
                                                      set: { model.style.motionBlur = $0 ? max(0.5, resting.motionBlur) : 0 })) {
            ValueSlider("Amount", value: $model.style.motionBlur, in: 0.05...1, format: .percent, default: resting.motionBlur)
        }
        .help("Smears fast moves the way a camera's shutter does")
        InspectorSection("Lens Blur", isOn: Binding(get: { model.style.lensBlur > 0 },
                                                    set: { model.style.lensBlur = $0 ? 0.3 : 0 })) {
            InspectorPair {
                ValueSlider("Amount", value: $model.style.lensBlur, in: 0.05...1, format: .percent, default: 0.3)
                ValueSlider("Focus", value: $model.style.focusOffset, in: -2...2, format: .multiplier, default: 0)
            }
            Button {
                model.pickingFocus.toggle()
            } label: {
                Label(model.pickingFocus ? "Click a Device…" : "Click to Focus", systemImage: "scope")
            }
            .buttonStyle(InspectorPillButtonStyle())
            .help("Then click the canvas: what you click comes into focus")
        }
        InspectorSection("Bloom", isOn: Binding(get: { model.style.bloom > 0 },
                                                set: { model.style.bloom = $0 ? 0.4 : 0 })) {
            ValueSlider("Amount", value: $model.style.bloom, in: 0.05...1, format: .percent, default: 0.4)
            InspectorPair {
                ValueSlider("Threshold", value: $model.style.bloomThreshold, in: 0.5...1.5, format: .multiplier,
                            default: resting.bloomThreshold)
                ValueSlider("Spread", value: $model.style.bloomSpread, in: 0...1, format: .percent, default: resting.bloomSpread)
            }
        }
        InspectorSection("Grain", isOn: Binding(get: { model.style.bgGrain > 0 },
                                                set: { model.style.bgGrain = $0 ? 0.25 : 0 })) {
            ValueSlider("Amount", value: $model.style.bgGrain, in: 0.02...1, format: .percent, default: 0.25)
            Toggle("Over the Device and Titles", isOn: $model.style.grainWholeFrame)
                .help("Grain over the whole picture, as film has. Off, it's only on the background, where it also smooths banding in soft gradients.")
        }
        .help("Fine moving grain, new each frame")
        InspectorSection("Vignette", isOn: Binding(get: { model.style.vignette > 0 },
                                                   set: { model.style.vignette = $0 ? 0.4 : 0 })) {
            InspectorPair {
                ValueSlider("Amount", value: $model.style.vignette, in: 0.05...1, format: .percent, default: 0.4)
                ValueSlider("Softness", value: $model.style.vignetteSoftness, in: 0...1, format: .percent, default: 0.5)
            }
        }
        .help("Darkens the picture towards its corners, under titles in front. Not on transparent exports.")
        InspectorSection("Colour", id: "scene.colour", isOn: Binding(
            get: {
                abs(model.style.gradeExposure) > 0.001
                    || abs(model.style.gradeContrast - 1) > 0.001
                    || abs(model.style.gradeSaturation - 1) > 0.001
            },
            set: { on in
                if on {
                    model.style.gradeContrast = 1.08
                    model.style.gradeSaturation = 1.06
                } else {
                    model.style.gradeExposure = 0
                    model.style.gradeContrast = 1
                    model.style.gradeSaturation = 1
                }
            })) {
            ValueSlider("Exposure", value: $model.style.gradeExposure, in: -2...2, format: .stops, default: 0)
                .help("Brightens or darkens the whole frame in camera stops (EV)")
            InspectorPair {
                ValueSlider("Contrast", value: $model.style.gradeContrast, in: 0.5...1.5, format: .percent, default: 1)
                ValueSlider("Saturation", value: $model.style.gradeSaturation, in: 0...2, format: .percent, default: 1)
            }
        }
        .help("Adjusts exposure, contrast and colour saturation across the rendered scene")
        InspectorSection("Reflection", isOn: Binding(get: { model.style.reflection > 0 },
                                                     set: { model.style.reflection = $0 ? 0.6 : 0 })) {
            ValueSlider("Strength", value: $model.style.reflection, in: 0.05...1, format: .percent, default: 0.6)
        }
        InspectorGroupHeader("Lighting")
            .task(id: model.studioImageKey) { model.refreshStudioImages() }
        InspectorSection("Studio Light", id: "Studio Light") {
            InspectorTiles(title: "Studio", selection: Binding<Studio?>(
                get: { model.environmentImage == nil ? model.style.studio : nil },
                set: { s in
                    model.environmentImage = nil
                    if let s { model.style.studio = s }
                }), items: Studio.allCases.map { s in
                TileItem(Studio?.some(s), s.shortTitle, help: s.title) {
                    if let img = model.studioImages[s] {
                        // The device lit by this studio, with the lights' layout in a corner.
                        Color.clear
                            .overlay { Image(decorative: img, scale: 2).resizable().scaledToFill() }
                            .clipped()
                            .overlay(alignment: .topTrailing) {
                                StudioArt(studio: s)
                                    .frame(width: 22, height: 15)
                                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(.white.opacity(0.25)))
                                    .padding(4)
                            }
                    } else {
                        StudioArt(studio: s)
                    }
                }
            }, columns: 3, height: 60, fills: true, highlightSelection: model.scene == nil && model.style.stage != .none, onHover: { hovered in
                guard let hovered, let s = hovered else { model.previewStyle(nil); return }
                var look = model.style
                look.studio = s
                model.previewStyle(look, name: s.title)
            })
            EnvironmentPictureRow()
            HStack(alignment: .center, spacing: 14) {
                VStack(spacing: 12) {
                    ValueSlider("Brightness", value: $model.style.envIntensity, in: 0.2...6, format: .multiplier,
                                default: resting.envIntensity)
                    ValueSlider("Contrast", value: $model.style.envContrast, in: 0.5...2, format: .multiplier,
                                default: resting.envContrast)
                        .help("Darker darks and brighter lights, on the device and in the background")
                    ValueSlider("Screen glow", value: $model.style.screenLight, in: 0...1, format: .percent,
                                default: resting.screenLight)
                        .help("Light from the screen falling on the device's frame")
                }
                RotationBall(title: "Light direction", yaw: $model.style.envYawDeg, pitch: $model.style.envPitchDeg,
                             yawRange: -180...180, pitchRange: -90...90)
                    .frame(width: 84)
                    .help("Drag to turn and tilt the light round the device")
            }
            Toggle("Show as Background", isOn: $model.style.envBackground)
                .help("The light itself behind the device: turning the camera swings it round")
        }
        SceneLightsSection()
        Button("Reset All Styling") { model.style = model.restingStyle }
            .buttonStyle(.plain)
            .foregroundStyle(.red)
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .help("Puts the device, background and light back as the look had them")
    }
}

/// Your own picture lighting the device: drop or choose one; once set, its name, Use as
/// Background and Remove.
struct EnvironmentPictureRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let url = model.environmentImage {
            HStack(spacing: 8) {
                CachedFileImage(url: url) {
                    Image(systemName: "photo")
                }
                .frame(width: 52, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2))
                VStack(alignment: .leading, spacing: 1) {
                    Text(url.deletingPathExtension().lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Button("Use as Background") {
                        model.backgroundImage = url
                        model.backgroundMode = .image
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                    .help("The same picture behind the device")
                }
                Spacer(minLength: 4)
                Button {
                    model.environmentImage = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Back to the studio light")
                .accessibilityLabel("Remove the lighting picture")
            }
        } else {
            DropZone(text: "Light with your own picture (HDR, JPEG or PNG)", symbol: "photo.on.rectangle.angled",
                     accepts: { url in
                         guard let type = UTType(filenameExtension: url.pathExtension),
                               type.conforms(to: .image) || url.pathExtension.lowercased() == "hdr" else { return false }
                         model.environmentImage = url
                         return true
                     }, choose: { model.chooseEnvironmentImage() })
                .help("A panorama works best: its middle faces the camera. The device reflects it and takes its light.")
        }
    }
}

extension Studio {
    var shortTitle: String {
        switch self {
        case .soft: "Soft"
        case .strips: "Strips"
        case .ring: "Ring"
        case .rim: "Rim"
        case .bright: "Bright"
        case .halo: "Halo"
        }
    }
}

/// The studio's lights as seen from the device: white shapes on black, like Matte's tiles.
struct StudioArt: View {
    let studio: Studio

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(studio == .bright ? Color(white: 0.32) : Color(white: 0.06)))
            var glow = ctx
            glow.addFilter(.blur(radius: 3))
            let white = GraphicsContext.Shading.color(.white)
            switch studio {
            case .soft:
                glow.fill(Path(roundedRect: CGRect(x: w * 0.2, y: h * 0.1, width: w * 0.6, height: h * 0.32), cornerRadius: 6), with: white)
            case .strips:
                for x in [0.18, 0.74] {
                    ctx.fill(Path(roundedRect: CGRect(x: w * x, y: h * 0.08, width: w * 0.08, height: h * 0.62), cornerRadius: 2), with: white)
                }
            case .ring:
                ctx.stroke(Path(ellipseIn: CGRect(x: w * 0.5 - h * 0.24, y: h * 0.14, width: h * 0.48, height: h * 0.48)),
                           with: white, lineWidth: 3)
            case .rim:
                for x in [0.05, 0.89] {
                    ctx.fill(Path(roundedRect: CGRect(x: w * x, y: h * 0.1, width: w * 0.06, height: h * 0.62), cornerRadius: 2),
                             with: .color(.white.opacity(0.9)))
                }
                glow.fill(Path(ellipseIn: CGRect(x: w * 0.3, y: h * 0.3, width: w * 0.4, height: h * 0.3)), with: .color(.white.opacity(0.12)))
            case .bright:
                glow.fill(Path(roundedRect: CGRect(x: w * 0.06, y: h * 0.06, width: w * 0.4, height: h * 0.4), cornerRadius: 4), with: white)
                glow.fill(Path(roundedRect: CGRect(x: w * 0.54, y: h * 0.06, width: w * 0.4, height: h * 0.4), cornerRadius: 4), with: white)
            case .halo:
                var halo = ctx
                halo.addFilter(.blur(radius: 6))
                halo.fill(Path(ellipseIn: CGRect(x: w * 0.42, y: h * 0.02, width: h * 0.72, height: h * 0.72)), with: white)
            }
            // The floor's horizon.
            var floor = Path()
            floor.move(to: CGPoint(x: 0, y: h * 0.78)); floor.addLine(to: CGPoint(x: w, y: h * 0.78))
            ctx.stroke(floor, with: .color(.white.opacity(0.12)), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}

/// 3D architectural desk environments (`Stage`) in the Scene inspector.
struct StageSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        InspectorSection("Desk Stage", id: "Desk Stage") {
            InspectorTiles(title: "Desk Stage", selection: Binding(
                get: { model.style.stage },
                set: { next in
                    model.style.stage = next
                    if next != .none {
                        model.style.stageRoom = true
                        // A desk stage is drawn round the 3D devices: it takes the place of a rendered scene.
                        model.scene = nil
                        if next == .oak { model.style.studio = .bright }
                        else if next == .obsidian || next == .midnight { model.style.studio = .rim }
                        else if model.style.studio == .bright || model.style.studio == .rim { model.style.studio = .soft }
                    }
                }), items: Stage.allCases.map { st in
                TileItem(st, st.title, help: st.summary) {
                    if st == .none {
                        ZStack {
                            LinearGradient(colors: [Color(white: 0.22), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)
                            Image(systemName: "rectangle.dashed")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    } else if let img = model.stageImages[st] {
                        Color.clear
                            .overlay { Image(decorative: img, scale: 2).resizable().scaledToFill() }
                            .clipped()
                    } else {
                        StageArt(stage: st)
                    }
                }
            }, columns: 3, height: 60, fills: true, highlightSelection: model.scene == nil && model.style.stage != .none, onHover: { hovered in
                guard let hovered else { model.previewStyle(nil); return }
                var look = model.style
                look.stage = hovered
                look.stageRoom = true
                model.previewStyle(look, name: hovered.title)
            })
            if model.style.stage != .none {
                InspectorSegmented("Lighting", selection: $model.style.stageMood, items: StageMood.allCases.map {
                    SegmentItem($0, $0.title)
                })
                .help("Overrides the time-of-day lighting across any desk: Auto, crisp Daylight, warm Golden Hour blinds, or late-night studio")

                Toggle("Workspace Props", isOn: $model.style.stageProps)
                    .help("Places the architectural desk lamp, botanical planter, wall art, keyboard, trackpad, coffee cup, or MagSafe stand in the studio")

                Toggle("Photoreal Room", isOn: $model.style.stageRoom)
                    .help("Puts the desk in a photoreal room, downloaded the first time it's used. Off, the desk is the simpler drawn one, as in videos made before Bezelcut 1.10")
                if model.style.stageRoom {
                    Text("The room needs Auto lighting and every prop on. Anything else uses a simpler drawn desk.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if model.style.stageProps {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(StageProp.allCases) { prop in
                            let on = (model.style.stagePropMask & prop.rawValue) != 0
                            Button {
                                model.checkpoint()
                                if on {
                                    model.style.stagePropMask &= ~prop.rawValue
                                } else {
                                    model.style.stagePropMask |= prop.rawValue
                                }
                            } label: {
                                Label(prop.title, systemImage: prop.symbol)
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .padding(.horizontal, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(on ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.05))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(on ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.08), lineWidth: 1)
                                    )
                                    .foregroundStyle(on ? Color.primary : Color.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if model.hasMultipleDevices {
                    Button {
                        model.applyMultiDeviceLayout(.ecosystemDesk)
                    } label: {
                        Label("Arrange Ecosystem Desk", systemImage: "laptopcomputer.and.iphone")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(InspectorPillButtonStyle())
                    .help("Seats your Studio Display or MacBook alongside your companion iPhone on a MagSafe stand on the same desk")
                } else {
                    Button {
                        model.chooseCompanionDeviceForDesk()
                    } label: {
                        Label("Pair Phone on Desk…", systemImage: "laptopcomputer.and.iphone")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(InspectorPillButtonStyle())
                    .help("Adds a companion iPhone recording or screenshot docked on a MagSafe stand right beside your primary device")
                }
            }
        }
    }
}

private struct StageArt: View {
    let stage: Stage

    var body: some View {
        let (wall, desk): (Color, Color) = switch stage {
        case .concrete: (Color(white: 0.44), Color(white: 0.54))
        case .walnut: (Color(red: 0.24, green: 0.20, blue: 0.17), Color(red: 0.30, green: 0.18, blue: 0.11))
        case .oak: (Color(white: 0.84), Color(red: 0.72, green: 0.62, blue: 0.49))
        case .obsidian: (Color(white: 0.10), Color(white: 0.16))
        case .loft: (Color(red: 0.72, green: 0.58, blue: 0.46), Color(red: 0.48, green: 0.30, blue: 0.16))
        case .midnight: (Color(red: 0.14, green: 0.13, blue: 0.24), Color(red: 0.10, green: 0.11, blue: 0.14))
        case .none: (Color(white: 0.16), Color(white: 0.10))
        }
        VStack(spacing: 0) {
            wall
            desk.frame(height: 22)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Video: the device and the recording in it

/// The third tab when the recording (or one of its clips) is what's being looked at.
struct VideoPage: View {
    @Environment(AppModel.self) private var model
    /// The clip picked in the timeline, if one is.
    let index: Int?
    let preview: PreviewController

    private var codeClipURL: URL? {
        guard let clips = model.footage?.clips, !clips.isEmpty else { return nil }
        let k = index.flatMap { model.recording(ofSegment: $0) } ?? model.recordingAtPlayhead ?? 0
        let url = clips[min(max(0, k), clips.count - 1)].url
        return model.codeClip(for: url) != nil ? url : nil
    }

    var body: some View {
        @Bindable var model = model
        InspectorActions {
            Button {
                model.findPrivateInfo()
            } label: {
                Label("Auto-Blur", systemImage: "text.viewfinder")
            }
            .disabled(model.scanningPrivacy)
            .help("Reads the recording on this Mac and blurs emails, phone numbers, card and bank account numbers and API keys")
            Button {
                model.drawCensor()
            } label: {
                Label("Blur Area", systemImage: "eye.slash")
            }
            .help("Drag over anything else to hide")
        }
        .buttonStyle(InspectorPillButtonStyle())

        // The code clip picked (or under the playhead), when Device 1 plays one.
        if let url = codeClipURL {
            InspectorGroupHeader("Screen")
            CodeClipInspector(url: url)
        }

        InspectorGroupHeader("Look")
        DeviceLookSection(preview: preview)
        ScreenChromeSection(preview: preview)
        InspectorGroupHeader("Transform")
        DeviceTransformSection()
        InspectorGroupHeader("Lighting")
        DeviceShadowSection()
        InspectorGroupHeader("Animation")
        DeviceTransitionSection()
        DeviceMotionSection()

        if preview.hasRecordingAudio {
            InspectorGroupHeader("Audio")
            InspectorSection("Recording Sound", id: "clip.sound") {
                Toggle("Mute", isOn: Binding(get: { model.audio.recordingVolume == 0 },
                                             set: { model.audio.recordingVolume = $0 ? 0 : 1 }))
                ValueSlider("Volume", value: $model.audio.recordingVolume, in: 0...1, format: .percent, default: 1)
                    .help("The recording's own sound. 0% mutes it.")
            }
        }

        ClipPrivacyAndTaps(preview: preview)

        if let index, model.canDeleteClip {
            InspectorDeleteButton("Delete Clip") {
                model.selectedClip = index
                model.deleteClipAtPlayhead()
            }
        }
    }
}

/// How the device is finished: a frame colour, custom brushed/anodised metal, a plain flat bezel, or clay.
enum DeviceFinish: Hashable {
    case frame(DeviceColor)
    case custom
    case plain
    case clay
}

extension DeviceSize {
    /// Contextual label for the notch / island / camera cutout toggle, or nil on bezel-free devices.
    var notchLabel: String? {
        switch self {
        case .pro, .proMax, .iphone17, .air: return "Hide Dynamic Island"
        case .android, .pixelXl, .galaxy: return "Hide Camera Cutout"
        case .laptop, .laptop16, .laptopOled, .laptop16Oled: return "Hide Notch"
        default: return nil
        }
    }
}

extension DeviceColor {
    var title: String {
        switch self {
        case .silver: "Silver"
        case .black: "Black"
        case .glacier: "Glacier"
        case .burgundy: "Burgundy"
        case .blue: "Blue"
        case .orange: "Orange"
        case .obsidian: "Obsidian"
        case .porcelain: "Porcelain"
        case .moonstone: "Moonstone"
        case .jade: "Jade"
        case .cobaltViolet: "Cobalt Violet"
        case .silverShadow: "Silver Shadow"
        case .white: "White"
        case .pinkGold: "Pink Gold"
        case .lavender: "Lavender"
        case .sage: "Sage"
        case .mistBlue: "Mist Blue"
        case .skyBlue: "Sky Blue"
        case .lightGold: "Light Gold"
        case .cloudWhite: "Cloud White"
        case .spaceBlack: "Space Black"
        case .green: "Green"
        case .pink: "Pink"
        case .yellow: "Yellow"
        case .purple: "Purple"
        case .nightSky: "Night Sky"
        case .starWhite: "Star White"
        case .jetBlack: "Jet Black"
        case .spaceGray: "Space Gray"
        case .roseGold: "Rose Gold"
        case .naturalTitanium: "Natural Titanium"
        case .blackTitanium: "Black Titanium"
        }
    }

    var swatch: Color {
        switch self {
        case .silver: Color(red: 0.85, green: 0.85, blue: 0.86)
        case .black: Color(red: 0.16, green: 0.16, blue: 0.18)
        case .glacier: Color(red: 0.72, green: 0.79, blue: 0.86)
        case .burgundy: Color(red: 0.42, green: 0.15, blue: 0.21)
        case .blue: Color(red: 0.6, green: 0.68, blue: 0.82)
        case .orange: Color(red: 0.93, green: 0.5, blue: 0.24)
        case .obsidian: Color(red: 0.24, green: 0.26, blue: 0.26)
        case .porcelain: Color(red: 0.94, green: 0.91, blue: 0.87)
        case .moonstone: Color(red: 0.51, green: 0.53, blue: 0.59)
        case .jade: Color(red: 0.84, green: 0.89, blue: 0.79)
        case .cobaltViolet: Color(red: 0.33, green: 0.33, blue: 0.45)
        case .silverShadow: Color(red: 0.67, green: 0.68, blue: 0.70)
        case .white: Color(red: 0.93, green: 0.93, blue: 0.92)
        case .pinkGold: Color(red: 0.94, green: 0.87, blue: 0.81)
        case .lavender: Color(red: 0.84, green: 0.81, blue: 0.85)
        case .sage: Color(red: 0.69, green: 0.74, blue: 0.69)
        case .mistBlue: Color(red: 0.65, green: 0.73, blue: 0.82)
        case .skyBlue: Color(red: 0.71, green: 0.82, blue: 0.91)
        case .lightGold: Color(red: 0.80, green: 0.79, blue: 0.76)
        case .cloudWhite: Color(red: 0.92, green: 0.92, blue: 0.91)
        case .spaceBlack: Color(red: 0.15, green: 0.15, blue: 0.15)
        case .green: Color(red: 0.45, green: 0.72, blue: 0.56)
        case .pink: Color(red: 0.94, green: 0.62, blue: 0.67)
        case .yellow: Color(red: 0.97, green: 0.81, blue: 0.38)
        case .purple: Color(red: 0.62, green: 0.56, blue: 0.82)
        case .nightSky: Color(red: 0.21, green: 0.27, blue: 0.34)
        case .starWhite: Color(red: 0.94, green: 0.93, blue: 0.90)
        case .jetBlack: Color(red: 0.11, green: 0.11, blue: 0.12)
        case .spaceGray: Color(red: 0.43, green: 0.44, blue: 0.47)
        case .roseGold: Color(red: 0.86, green: 0.71, blue: 0.66)
        case .naturalTitanium: Color(red: 0.76, green: 0.73, blue: 0.69)
        case .blackTitanium: Color(red: 0.17, green: 0.17, blue: 0.18)
        }
    }
}

/// How a device is drawn: the realistic phone (or a model file), the flat mockup, or the
/// screen alone, with no device around it (a Mac app, a website).
enum DeviceLookKind: Hashable {
    case realistic, flat, screen

    static func of(flat: Bool, screenOnly: Bool) -> DeviceLookKind { screenOnly ? .screen : flat ? .flat : .realistic }

    /// The Style row's choices: with a model file, the model or the screen alone.
    static func items(hasModel: Bool) -> [SegmentItem<DeviceLookKind>] {
        hasModel ? [SegmentItem(.realistic, "Model"), SegmentItem(.screen, "Screen")]
            : [SegmentItem(.realistic, "Realistic"), SegmentItem(.flat, "Flat"), SegmentItem(.screen, "Screen")]
    }

    static let help = "Realistic: metal frame and glass (a laptop, for a Mac app or a website). Flat: a thin matte bezel, like a 2D mockup. "
        + "Screen: the recording alone, with rounded corners and a shadow."
}

/// The device's model, style (realistic, flat or the screen alone) and finish: Matte's "Device Bezel".
struct DeviceLookSection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    var body: some View {
        @Bindable var model = model
        InspectorSection("Device", id: "Device") {
            let screenOnly = model.style.screenOnly
            // A computer's screen (a Mac app, a website) goes on a laptop; a phone's or a tablet's
            // on the phone or tablet its shape says.
            let computer = DeviceSize.isComputerScreen(pixels: preview.videoSize) || model.style.deviceSize.isLaptop || [.monitor, .monitorXdr, .imac].contains(model.style.deviceSize)
            // The Flat look shows the recording in a device frame: one of Bezelcut's own, or one the
            // user added (Settings › Device Frames).
            let bezel = Bezels.bezelID(deviceModel: model.style.deviceModel) != nil
            let modelFile = !model.style.deviceModel.isEmpty && !bezel
            if !screenOnly {
                if model.style.flat && !modelFile {
                    BezelPicker(preview: preview, drawnName: computer ? "Computer" : preview.deviceName)
                } else {
                    DeviceModelPicker(genericName: model.input != nil ? (computer ? "Computer" : preview.deviceName) : nil)
                }
            }
            if !screenOnly && model.style.deviceModel.isEmpty && model.style.deviceSize == .duo {
                InspectorSegmented("Pose", selection: Binding(
                    get: { model.style.duoPose },
                    set: { pose in
                        model.style.duoPose = pose
                        model.style.duoFoldDeg = pose.defaultFoldDeg
                    }), items: DuoPose.allCases.map { SegmentItem($0, $0.title) })
                    .help("Choose the iPhone Duo's resting posture. Add Fold Keyframes on the timeline to animate folding.")
                ValueSlider("Fold angle", value: $model.style.duoFoldDeg, in: 0...180, format: .degrees,
                            default: model.style.duoPose.defaultFoldDeg)
                    .help("Continuous hinge opening angle: 0° closed (outer cover screen) to 180° flat open (inner display)")
                Toggle("Screens fade with hinge", isOn: $model.style.duoHingeShade)
                    .help("The turning half and the cover blur and darken by how far the phone is folded, even held still")
                HStack(spacing: 6) {
                    Text("Outer screen")
                    Spacer()
                    if let outer = model.outerVideo {
                        Text(outer.lastPathComponent)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button { model.chooseOuterVideo() } label: { Image(systemName: "arrow.triangle.2.circlepath").font(.caption) }
                            .buttonStyle(.borderless)
                            .help("Replace paired outer cover screen video")
                        Button { model.clearOuterVideo() } label: { Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(.secondary) }
                            .buttonStyle(.borderless)
                            .help("Remove paired outer screen")
                    } else {
                        Button("Add Cover Video…") { model.chooseOuterVideo() }
                            .controlSize(.small)
                            .help("Attach a separate outer cover display recording or screenshot so both screens play in sync")
                    }
                }
                HStack {
                    Text("Fold Animation")
                    Spacer()
                    Button {
                        model.addFoldMarker()
                    } label: {
                        Label("Add at Playhead", systemImage: "book.pages")
                    }
                    .controlSize(.small)
                    .help("Smoothly fold or unfold the iPhone Duo at the playhead")
                }
                if !model.foldMarkers.filter({ !$0.isLid }).isEmpty {
                    ForEach(model.foldMarkers.filter { !$0.isLid }) { m in
                        HStack(spacing: 6) {
                            Image(systemName: m.symbol).font(.caption).foregroundStyle(EventKind.fold.color)
                            Text(m.label).font(.caption)
                            Spacer()
                            Text(formatTime(m.at)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Button { model.select(.fold(m.id)) } label: { Image(systemName: "slider.horizontal.3").font(.caption) }
                                .buttonStyle(.borderless)
                                .help("Edit fold keyframe")
                            Button { model.removeFoldMarker(m.id) } label: { Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(.secondary) }
                                .buttonStyle(.borderless)
                                .help("Remove fold keyframe")
                        }
                    }
                }
            }
            InspectorSegmented("Style", selection: Binding(
                get: { DeviceLookKind.of(flat: model.style.flat, screenOnly: model.style.screenOnly) },
                set: { kind in
                    model.style.screenOnly = kind == .screen
                    if kind != .screen {
                        model.style.flat = kind == .flat
                        if computer && !model.style.deviceSize.isMonitor && !model.style.deviceSize.isLaptop { model.style.deviceSize = .laptopOled }
                    }
                    // Flat is a device picture where one of the recording's kind is added;
                    // the realistic device is drawn.
                    if kind == .flat { model.pickBezel() } else if kind == .realistic && bezel { model.style.deviceModel = "" }
                }), items: DeviceLookKind.items(hasModel: modelFile))
                .help(DeviceLookKind.help)
            if screenOnly {
                ValueSlider("Corners", value: $model.style.screenCorner, in: 0...0.12, format: .percent,
                            default: defaultStyle.screenCorner)
                    .help("How round the screen's corners are: square for a web page, rounder for a Mac window")
            }
            InspectorSegmented("Orientation", selection: Binding(
                get: { model.style.deviceRollDeg },
                set: { model.style.deviceRollDeg = $0 }), items: [
                    SegmentItem(Float(0), "Upright", symbol: "iphone"),
                    SegmentItem(Float(90), "Turned Right", symbol: "iphone", turn: 90),
                    SegmentItem(Float(180), "Upside Down", symbol: "iphone", turn: 180),
                    SegmentItem(Float(-90), "Turned Left", symbol: "iphone", turn: -90),
                ])
                .help("Turns the device and what's on it. To turn it during the video, add a Rotation Marker (Insert menu).")
            if !screenOnly && !bezel {
            DeviceFinishSwatches(
                finish: finish,
                customColor: Binding(
                    get: { model.color(model.style.customFinishColor) },
                    set: { model.style.customFinishColor = model.rgbColor($0); model.style.customFinish = true; model.style.clay = false }),
                clayColor: Binding(
                    get: { model.color(model.style.clayColor) },
                    set: { model.style.clayColor = model.rgbColor($0); model.style.clay = true; model.style.customFinish = false }),
                flat: model.style.flat,
                hasFrameColours: model.style.deviceModel.isEmpty,
                colors: model.style.deviceSize.colors,
                customRgb: model.style.customFinishColor,
                clayRgb: model.style.clayColor,
                onHover: { f in
                    guard let f else { model.previewStyle(nil); return }
                    var look = model.style
                    switch f {
                    case .frame(let c): look.clay = false; look.customFinish = false; look.deviceColor = c
                    case .custom: look.clay = false; look.customFinish = true
                    case .plain: look.clay = false; look.customFinish = false
                    case .clay: look.clay = true; look.customFinish = false
                    }
                    model.previewStyle(look, name: "Finish")
                })
            }
            if !screenOnly && (model.style.deviceModel.hasPrefix("frame:apple-watch-ultra-4/") ||
                (model.style.deviceModel.isEmpty && model.style.deviceSize == .watchUltra4 && !model.style.flat)) {
                WatchBandPicker(selection: $model.style.watchBand, clay: model.style.clay && !bezel)
            }
            if model.style.deviceModel.isEmpty && !screenOnly {
                if !model.style.flat && !model.style.clay && !model.style.deviceSize.isLaptop && !model.style.deviceSize.isMonitor && !model.style.deviceSize.isWatch {
                    Toggle("Logo", isOn: $model.style.deviceLogo)
                        .help(model.style.deviceSize.isAndroid && preview.deviceName != "Tablet"
                              ? "The maker's mark on the back (Google's G, or SAMSUNG). It is the maker's trademark: turn it off for a plain back."
                              : "The Apple logo on the back of the device. It is Apple's trademark: turn it off for a plain back.")
                }
                if !model.style.flat, preview.deviceName != "Tablet", let notchTitle = model.style.deviceSize.notchLabel {
                    Toggle(notchTitle, isOn: $model.style.hideNotch)
                        .help("Hides the front camera cutout or notch for a clean edge-to-edge display")
                }
            }
            if preview.isStill && preview.videoSize.height > 0 && preview.videoSize.width / preview.videoSize.height < 0.42 {
                Toggle("Scroll Long Screenshot", isOn: $model.style.scrollScreen)
                    .help("Shows the top of the screenshot and scrolls down to the bottom over the video")
            }
        }
    }

    private var finish: Binding<DeviceFinish> {
        Binding(get: {
            if model.style.clay { return .clay }
            if model.style.flat || !model.style.deviceModel.isEmpty { return .plain }
            if model.style.customFinish { return .custom }
            // The finish it's drawn in (another phone's is shown as its nearest).
            return .frame(model.style.deviceSize.fitting(model.style.deviceColor))
        }, set: { f in
            switch f {
            case .frame(let c):
                model.style.clay = false
                model.style.customFinish = false
                model.style.deviceColor = c
            case .custom:
                model.style.clay = false
                model.style.customFinish = true
            case .plain:
                model.style.clay = false
                model.style.customFinish = false
            case .clay:
                model.style.clay = true
                model.style.customFinish = false
            }
        })
    }
}

/// On-screen UI overlays composited directly onto the 3D display (iOS Status Bar, macOS Browser Frame,
/// Menu Bar, Dock, and Desktop Wallpaper/Padding).
struct ScreenChromeSection: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    private var isComputer: Bool {
        DeviceSize.isComputerScreen(pixels: preview.videoSize)
            || model.style.deviceSize.isLaptop
            || [.monitor, .monitorXdr, .imac].contains(model.style.deviceSize)
            || model.style.screenOnly
    }

    var body: some View {
        @Bindable var model = model
        InspectorSection("Screen UI", id: "screenChrome", collapsed: !model.screenChrome.isActive) {
            if !isComputer || model.screenChrome.statusBar != .off {
                InspectorSegmented("Status Bar", selection: $model.screenChrome.statusBar, items: ScreenChrome.StatusBarStyle.allCases.map {
                    SegmentItem($0, $0.title)
                })
                .help("Draws a clean transparent iOS status bar (9:41, signal, Wi-Fi, battery) directly on the screen")
                if model.screenChrome.statusBar != .off {
                    HStack {
                        Text("Clock").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        TextField("9:41", text: $model.screenChrome.statusBarTime)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 84)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            if isComputer || model.screenChrome.hasDesktopChrome {
                InspectorSegmented("Browser", selection: $model.screenChrome.browserFrame, items: ScreenChrome.ChromeTheme.allCases.map {
                    SegmentItem($0, $0.title)
                })
                .help("Wraps your web or SaaS recording in a clean macOS browser toolbar with traffic lights and URL bar")
                if model.screenChrome.browserFrame != .off {
                    HStack {
                        Text("Address").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        TextField("bezelcut.app", text: $model.screenChrome.browserURL)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 175)
                    }
                }
                Toggle("macOS Menu Bar", isOn: Binding(
                    get: { model.screenChrome.menuBar },
                    set: { on in
                        var next = model.screenChrome
                        next.menuBar = on
                        // A recording Bezelcut made of a Mac window knows whose window it was.
                        if on, next.menuBarApp == nil { next.menuBarApp = model.recordedAppName }
                        model.screenChrome = next
                    }))
                    .help("Adds the macOS menu bar along the top of the display: the Apple menu, the app's menus, the status icons and the clock")
                if model.screenChrome.menuBar, model.screenChrome.browserFrame == .off {
                    HStack {
                        Text("App Name").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        TextField("Finder", text: Binding(
                            get: { model.screenChrome.menuBarApp ?? "" },
                            set: { model.screenChrome.menuBarApp = $0.isEmpty ? nil : $0 }))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 175)
                    }
                    .help("The app named in the menu bar, in bold beside the Apple menu")
                }
                Toggle("macOS Dock", isOn: $model.screenChrome.dock)
                    .help("Adds the macOS Dock along the bottom of the display, with this Mac's own icons for Apple's apps")
                ValueSlider("Padding", value: $model.screenChrome.screenPadding, in: 0...0.16, format: .percent, default: 0)
                    .help("Insets the recording inside a desktop wallpaper frame with soft window shadow. From 8% the window sits clear of the Dock")
                if model.screenChrome.screenPadding > 0.001 || model.screenChrome.menuBar || model.screenChrome.dock {
                    // Image is offered when the app has its wallpapers (a bare build has none),
                    // and starts on the first of them.
                    let styles = ScreenChrome.ScreenBackdropStyle.allCases.filter {
                        $0 != .image || !Wallpapers.available.isEmpty || model.screenChrome.screenBackdrop == .image
                    }
                    InspectorSegmented("Desktop", selection: Binding(
                        get: { model.screenChrome.screenBackdrop },
                        set: { style in
                            var next = model.screenChrome
                            next.screenBackdrop = style
                            if style == .image, next.screenBackdropImage == nil, let first = Wallpapers.available.first {
                                next.screenBackdropImage = Wallpapers.installed(first)?.path
                            }
                            model.screenChrome = next
                        }), items: styles.map { SegmentItem($0, $0.title) })
                    if model.screenChrome.screenBackdrop == .image {
                        InspectorTiles(title: "Wallpaper", selection: Binding(
                            get: { Wallpapers.name(of: model.screenChrome.screenBackdropImage.map { URL(fileURLWithPath: $0) }) ?? "" },
                            set: { name in
                                if let url = Wallpapers.installed(name) { model.screenChrome.screenBackdropImage = url.path }
                            }), items: Wallpapers.available.map { name in
                                TileItem(name, name) {
                                    if let img = Wallpapers.thumbnail(name) {
                                        Image(decorative: img, scale: 2).resizable().scaledToFill()
                                    }
                                }
                            }, columns: 6, height: 42, fills: true, showsTitles: false)
                    } else {
                        HStack(spacing: 10) {
                            InspectorColorRow(model.screenChrome.screenBackdrop == .gradient ? "Top" : "Colour", selection: Binding(
                                get: { model.color(model.screenChrome.screenBackdropColor1) },
                                set: { model.screenChrome.screenBackdropColor1 = model.rgbColor($0) }
                            ))
                            if model.screenChrome.screenBackdrop == .gradient {
                                InspectorColorRow("Bottom", selection: Binding(
                                    get: { model.color(model.screenChrome.screenBackdropColor2) },
                                    set: { model.screenChrome.screenBackdropColor2 = model.rgbColor($0) }
                                ))
                            }
                        }
                    }
                }
            }
            if model.screenChrome.isActive {
                Button("Clear Screen UI") { model.screenChrome = ScreenChrome() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                    .font(.caption.weight(.medium))
            }
        }
    }
}

/// Frame colours (realistic), custom brushed metal, or the plain bezel (flat or a model file), then clay.
struct DeviceFinishSwatches: View {
    let finish: Binding<DeviceFinish>
    let customColor: Binding<Color>?
    let clayColor: Binding<Color>
    let flat: Bool
    let hasFrameColours: Bool
    /// The device's own finishes.
    let colors: [DeviceColor]
    var customRgb: Rgb = defaultStyle.customFinishColor
    let clayRgb: Rgb
    var onHover: ((DeviceFinish?) -> Void)?

    var body: some View {
        var items: [SwatchItem<DeviceFinish>] = []
        if hasFrameColours && !flat {
            var colors = colors
            if case .frame(let active) = finish.wrappedValue, !colors.contains(active) {
                colors.append(active)
            }
            items = colors.map { SwatchItem(value: .frame($0), name: $0.title, color: $0.swatch) }
            if customColor != nil {
                items.append(SwatchItem(value: .custom, name: "Custom Metal", color: customRgb.swiftUI))
            }
        } else {
            items = [SwatchItem(value: .plain, name: hasFrameColours ? "Plain" : "As Modelled", color: Color(white: 0.16))]
        }
        items.append(SwatchItem(value: .clay, name: "Clay", color: clayRgb.swiftUI))
        return VStack(alignment: .leading, spacing: 8) {
            InspectorSwatches(title: "Finish", selection: finish, items: items, custom: nil, onHover: onHover)
                .help("An official finish, custom anodised metal, or matte clay")
            if finish.wrappedValue == .custom, let customColor {
                InspectorColorRow("Metallic Colour", selection: customColor)
                    .help("Brushed/anodised metallic body colour while keeping realistic specular metal highlights, dark camera lenses, and accents")
            } else if finish.wrappedValue == .clay {
                InspectorColorRow("Clay Colour", selection: clayColor)
                    .help("Matte clay body colour")
            }
        }
    }
}

/// Size, placement, position and angle: Matte's Transform.
struct DeviceTransformSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let resting = model.restingStyle
        let frame = model.aspect.size(.hd1080, custom: model.customSize)
        InspectorSection("Size & Position", id: "Transform") {
            ValueSlider("Size", value: $model.style.deviceScale, in: 0.4...1.6, format: .percent,
                        default: resting.deviceScale, ends: ("iphone", "iphone"))
            DevicePlacementControls()
            if model.hasMultipleDevices {
                PositionControl(title: "Position", x: $model.primaryPlacement.posX, y: $model.primaryPlacement.posY,
                                z: $model.primaryPlacement.posZ, xRange: -1.4...1.4, yRange: -1...1, zRange: -1...0.8,
                                aspect: CGFloat(frame.width) / CGFloat(max(1, frame.height)), centre: (0, 0),
                                defaults: (0, 0, 0)) {
                    model.primaryPlacement.posX = 0; model.primaryPlacement.posY = 0; model.primaryPlacement.posZ = 0
                }
            } else {
                PositionControl(title: "Position", x: $model.style.deviceX, y: $model.style.deviceY,
                                xRange: -0.5...0.5, yRange: -0.5...0.5,
                                aspect: CGFloat(frame.width) / CGFloat(max(1, frame.height)), centre: (0, 0),
                                defaults: (resting.deviceX, resting.deviceY, 0)) {
                    model.style.deviceX = resting.deviceX; model.style.deviceY = resting.deviceY
                }
                .help("Or drag the device on the canvas")
            }
            RotationControl(title: "Rotation", pitch: $model.style.devicePitchDeg, yaw: $model.style.deviceYawDeg,
                            roll: $model.style.deviceRollDeg, pitchRange: GizmoPose.pitchRange, yawRange: GizmoPose.yawRange, rollRange: GizmoPose.rollRange) {
                model.style.devicePitchDeg = resting.devicePitchDeg
                model.style.deviceYawDeg = resting.deviceYawDeg
                model.style.deviceRollDeg = resting.deviceRollDeg
            }
            .help("Or Option-drag the device on the canvas")
            HStack(spacing: 8) {
                if model.motion != .static {
                    Button {
                        model.editMotionAsKeyframes()
                    } label: {
                        Label("Edit as Keyframes", systemImage: "diamond")
                    }
                    .buttonStyle(InspectorPillButtonStyle())
                    .help("Turn this motion into device keyframes you can change one by one (it stops following Speed and Bounciness)")
                }
                Spacer(minLength: 0)
                Button("Reset") {
                    model.style.deviceScale = resting.deviceScale
                    model.style.deviceX = resting.deviceX
                    model.style.deviceY = resting.deviceY
                    model.style.devicePitchDeg = resting.devicePitchDeg
                    model.style.deviceYawDeg = resting.deviceYawDeg
                    model.style.deviceRollDeg = resting.deviceRollDeg
                    if model.hasMultipleDevices { model.primaryPlacement = PrimaryPlacement() }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.red)
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 6)
                .help("Size, position and angle back to how the look has them")
            }
        }
    }
}

/// The device's shadow: how dark and soft, and where the light comes from.
struct DeviceShadowSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let resting = model.restingStyle
        InspectorSection("Shadow", isOn: Binding(
            get: { model.style.shadowOpacity > 0 },
            set: { model.style.shadowOpacity = $0 ? max(0.3, resting.shadowOpacity) : 0 })) {
            InspectorSegmented("Falls", selection: $model.style.shadowBelow,
                               items: [SegmentItem(false, "Behind"), SegmentItem(true, "Below")])
                .help("Behind: on a wall behind the device. Below: on a floor under it.")
            HStack(alignment: .center, spacing: 14) {
                VStack(spacing: 12) {
                    ValueSlider("Opacity", value: $model.style.shadowOpacity, in: 0...1, format: .percent,
                                default: resting.shadowOpacity)
                    ValueSlider("Softness", value: $model.style.shadowSoftness, in: 0...1, format: .percent,
                                default: resting.shadowSoftness)
                    ValueSlider("Distance", value: $model.style.shadowDistance, in: 0.3...3, format: .multiplier,
                                default: 1)
                        .help("How far behind (or under) the device the shadow falls")
                }
                AngleDial(title: "Light", degrees: $model.style.lightAngleDeg, range: -180...180, size: 70)
            }
            ShadowTintRow()
            Toggle("Real Shadows", isOn: $model.style.realShadows)
                .help("Cast by the devices and hands themselves, on each other and on what is behind, in place of a soft outline")
        }
        DeviceGlowSection()
        DeviceHandSection()
    }
}

/// A soft glow of light round the device, behind it, hugging its outline wherever it goes:
/// on a dark background, in the app's own colour, it lifts the device off the stage.
struct DeviceGlowSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        InspectorSection("Glow", id: "deviceGlow", isOn: Binding(
            get: { model.style.glow > 0 },
            set: { on in
                // Turned on, in the app's own colour.
                if on, model.style.glow == 0, let accent = model.recordingAccent { model.style.glowColor = accent }
                model.style.glow = on ? 0.6 : 0
            })) {
            ValueSlider("Strength", value: $model.style.glow, in: 0...1, format: .percent, default: 0.6)
            InspectorColorRow("Colour", spoken: "Glow colour", selection: Binding(
                get: { model.color(model.style.glowColor) }, set: { model.style.glowColor = model.rgbColor($0) }))
        }
        .help("A soft glow of light round the device, behind it. On a dark background, in the app's own colour, it lifts the device off the stage.")
    }
}

/// The shadow's colour: the background's own (darkened), or a tint. A bright tint on a dark
/// background reads as a glow.
struct ShadowTintRow: View {
    @Environment(AppModel.self) private var model
    @State private var hover = HoverReporter<Int>()

    private static let tints: [(String, Rgb)] = [
        ("Black", Rgb(r: 0, g: 0, b: 0)), ("Blue Glow", Rgb(r: 0.2, g: 0.55, b: 1)),
        ("Purple Glow", Rgb(r: 0.62, g: 0.36, b: 1)), ("Pink Glow", Rgb(r: 1, g: 0.35, b: 0.65)),
        ("Orange Glow", Rgb(r: 1, g: 0.55, b: 0.15)), ("White Glow", Rgb(r: 1, g: 1, b: 1)),
    ]

    var body: some View {
        @Bindable var model = model
        let current: Int = model.style.shadowTinted
            ? (Self.tints.firstIndex { $0.1.near(model.style.shadowTint) } ?? 99) : -1
        let _ = (hover.report = { i in
            guard let i else { model.previewStyle(nil); return }
            var look = model.style
            if i < 0 { look.shadowTinted = false } else { look.shadowTinted = true; look.shadowTint = Self.tints[i].1 }
            model.previewStyle(look, name: i < 0 ? "Shadow From the Background" : Self.tints[i].0)
        })
        VStack(alignment: .leading, spacing: 8) {
            Text("Tint").accessibilityHidden(true)
            HStack(spacing: 8) {
                SwatchChip(color: model.color(model.style.shadowTinted ? Rgb(r: 0.1, g: 0.1, b: 0.12) : model.rgbColor(model.color2)),
                           name: "Shadow from the background", size: 20, selected: current == -1,
                           onHover: { hover.changed(-1, inside: $0) }) {
                    model.style.shadowTinted = false
                }
                .overlay { Image(systemName: "wand.and.stars").font(.system(size: 8, weight: .bold)).foregroundStyle(.white).allowsHitTesting(false) }
                ForEach(Self.tints.indices, id: \.self) { i in
                    SwatchChip(color: Self.tints[i].1.swiftUI, name: "Shadow: \(Self.tints[i].0)", size: 20, selected: current == i,
                               onHover: { hover.changed(i, inside: $0) }) {
                        model.style.shadowTint = Self.tints[i].1
                        model.style.shadowTinted = true
                    }
                }
                ColorWell(title: "Shadow tint", color: Binding(
                    get: { model.color(model.style.shadowTint) },
                    set: { model.style.shadowTint = model.rgbColor($0); model.style.shadowTinted = true }), look: .chip)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Shadow tint")
        }
        .onDisappear { hover.end() }
    }
}

/// The scene's own camera, on top of the motion: orbit around the device, look aside, come
/// closer or go further, and change the lens. The controls show the camera as it is at the
/// playhead, keyframes included; Add Keyframe keeps it there (see SceneCameraKeys.swift).
struct SceneCameraSection: View {
    @Environment(AppModel.self) private var model

    /// A value as shown (keyframes plus adjustment) and set (the adjustment that gives it).
    private func shown(_ keyed: Float, _ offset: WritableKeyPath<Style, Float>) -> Binding<Float> {
        Binding(get: { keyed + model.style[keyPath: offset] },
                set: { model.style[keyPath: offset] = $0 - keyed })
    }

    var body: some View {
        @Bindable var model = model
        let keyed = model.keyedCameraAtPlayhead
        // The orbit goes all the way round: shown and kept within a half turn either way.
        let yaw = Binding<Float>(get: { Style.wrappedYaw(keyed.yaw + model.style.cameraYawDeg) },
                                 set: { model.style.cameraYawDeg = Style.wrappedYaw($0 - keyed.yaw) })
        let pitch = shown(keyed.pitch, \.cameraPitchDeg)
        // Distance: the keyframes' (1/zoom) times the adjustment. Focal: the keyframes' times it.
        let distance = Binding<Float>(get: { model.style.cameraDistance / max(0.05, keyed.zoom) },
                                      set: { model.style.cameraDistance = $0 * max(0.05, keyed.zoom) })
        let focal = Binding<Float>(get: { keyed.lens * model.style.cameraLens },
                                   set: { model.style.cameraLens = $0 / max(1, keyed.lens) })
        let move = model.sceneCameraMove
        InspectorSection("Camera", id: "scene.camera") {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    AxisField(letter: "X", name: "Camera tilt", value: pitch, range: -85...85, format: .degrees, resetTo: keyed.pitch)
                    AxisField(letter: "Y", name: "Camera orbit", value: yaw, range: -180...180, format: .degrees, resetTo: keyed.yaw)
                }
                RotationBall(title: "Camera angle", yaw: yaw, pitch: pitch, yawRange: -180...180, pitchRange: -85...85)
                    .frame(maxWidth: .infinity)
                ResetButton(help: move == nil ? "Reset camera angle" : "Back to the keyframes' angle") {
                    model.style.cameraYawDeg = 0
                    model.style.cameraPitchDeg = 0
                }
            }
            .help("Drag the ball to move the camera around the device")
            InspectorPair {
                ValueSlider("Pan X", value: shown(keyed.panX, \.cameraPanX), in: -1...1, format: .percent, default: keyed.panX)
                ValueSlider("Pan Y", value: shown(keyed.panY, \.cameraPanY), in: -1...1, format: .percent, default: keyed.panY)
            }
            InspectorPair {
                ValueSlider("Distance", value: distance, in: 0.3...3, format: .multiplier, default: 1 / max(0.05, keyed.zoom))
                ValueSlider("Focal", value: focal, in: 20...150, format: .millimetres, default: keyed.lens)
                    .help("Longer flattens the perspective; shorter widens it")
            }
            HStack(spacing: 8) {
                Button {
                    model.addCameraKeyframe()
                } label: {
                    Label("Add Keyframe", systemImage: "diamond")
                }
                .buttonStyle(InspectorPillButtonStyle())
                .disabled(model.preview.isPlaying)
                .help("Keeps the camera as it is at the playhead. Add another at a different moment and the camera moves between them.")
                Button("Reset") {
                    model.style.cameraYawDeg = 0
                    model.style.cameraPitchDeg = 0
                    model.style.cameraPanX = 0
                    model.style.cameraPanY = 0
                    model.style.cameraDistance = 1
                    model.style.cameraLens = 1
                }
                .buttonStyle(.plain)
                .foregroundStyle(.red)
                .font(.system(size: 13, weight: .medium))
                .help(move == nil ? "The camera back where the motion puts it" : "The camera back to what its keyframes say here")
            }
            if let move {
                HStack(spacing: 6) {
                    Image(systemName: "diamond.fill").font(.system(size: 8)).foregroundStyle(Color.accentColor)
                    Text(move.addedKeyCount == 1 ? "1 keyframe" : "\(move.addedKeyCount) keyframes")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Edit Keyframes") { model.editSceneCameraKeyframes() }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                    .help("Opens the camera move on the timeline, with its keyframes")
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// How the device arrives and leaves: tiles, like Matte's Transition.
struct DeviceTransitionSection: View {
    @Environment(AppModel.self) private var model
    @AppStorage("inspector.transition.edge") private var leaving = false

    var body: some View {
        InspectorSection("Transition", id: "Transition") {
            InspectorSegmented(nil, selection: $leaving, items: [SegmentItem(false, "In"), SegmentItem(true, "Out")])
            TransitionTiles(selection: Binding(
                get: { leaving ? model.exitMove : model.entrance },
                set: { leaving ? model.setExit($0) : model.setEntrance($0) }),
                noneTitle: leaving ? "Stay" : "With Motion",
                onHover: { kind in
                    if let kind {
                        model.previewTransition(.some(kind), leaving: leaving, name: kind?.title ?? (leaving ? "Stay" : "With the Motion"))
                    } else {
                        model.previewTransition()
                    }
                })
        }
    }
}

/// None plus the transition kinds, each with its picture.
struct TransitionTiles: View {
    @Binding var selection: TransitionKind?
    let noneTitle: String
    var onHover: ((TransitionKind??) -> Void)?

    var body: some View {
        InspectorTiles(title: "Transitions", selection: $selection, items:
            [TileItem(TransitionKind?.none, noneTitle) { Image(systemName: "minus").font(.system(size: 15)) }] +
            TransitionKind.allCases.map { k in
                TileItem(TransitionKind?.some(k), k.title) { Image(systemName: k.symbol).font(.system(size: 15)) }
            }, columns: 3, height: 52, onHover: onHover)
    }
}

/// The motion preset's feel.
struct DeviceMotionSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let resting = model.restingStyle
        InspectorSection("Motion", id: "Motion") {
            InspectorPair {
                ValueSlider("Speed", value: $model.style.motionSpeed, in: 0.5...2, format: .multiplier, default: resting.motionSpeed)
                ValueSlider("Bounce", value: $model.style.motionBounce, in: 0...1, format: .bounce, default: resting.motionBounce)
            }
            if model.style.deviceSize.isLaptop && !model.style.flat && !model.style.screenOnly && model.style.deviceModel.isEmpty {
                Toggle("Open the Lid", isOn: $model.style.lidIntro)
                    .help("The laptop starts shut and its lid swings open as it enters")
                Toggle("Automatic Keyboard Light", isOn: $model.style.keyLightAuto)
                    .help("The keys light up in a dark scene and go out in a bright one, as a Mac's do")
                if !model.style.keyLightAuto {
                    ValueSlider("Keyboard Light", value: $model.style.keyLight, in: 0...1, format: .percent, default: resting.keyLight)
                }
                HStack {
                    Text("Lid")
                    Spacer()
                    Button {
                        model.addLidMarker()
                    } label: {
                        Label("Add at Playhead", systemImage: "laptopcomputer")
                    }
                    .controlSize(.small)
                    .help("Shut or open the lid from the playhead on: set its angle and how long it takes")
                }
                ForEach(model.foldMarkers.filter(\.isLid)) { m in
                    HStack(spacing: 6) {
                        Image(systemName: m.symbol).font(.caption).foregroundStyle(EventKind.fold.color)
                        Text(m.label).font(.caption)
                        Spacer()
                        Text(formatTime(m.at)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Button { model.select(.fold(m.id)) } label: { Image(systemName: "slider.horizontal.3").font(.caption) }
                            .buttonStyle(.borderless)
                            .help("Edit lid keyframe")
                        Button { model.removeFoldMarker(m.id) } label: { Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(.secondary) }
                            .buttonStyle(.borderless)
                            .help("Remove lid keyframe")
                    }
                }
            }
            Text(model.currentPreset.summary)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// What's cropped and blurred in the recording, and its taps.
struct ClipPrivacyAndTaps: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController

    private func edge(_ key: WritableKeyPath<CropSettings, Float>) -> Binding<Float> {
        Binding(get: { model.crop[keyPath: key] }, set: { model.crop[keyPath: key] = $0 })
    }

    private var tapSourceText: String {
        let n = model.touches.tracks.count
        let what = n == 1 ? "1 tap" : "\(n) taps"
        switch model.touches.source {
        case .detected: return "\(what) found"
        case .imported: return "\(what) imported"
        case .manual: return "\(what) added"
        case .none: return "No taps"
        }
    }

    var body: some View {
        @Bindable var model = model
        InspectorGroupHeader("Privacy")
        InspectorSection("Crop") {
            Toggle("Hide Status Bar", isOn: Binding(
                get: { model.crop.top >= CropSettings.statusBar - 0.001 },
                set: { model.crop.top = $0 ? CropSettings.statusBar : 0 }))
                .help("Crops the clock, signal and battery off the top of the recording")
            Toggle("Hide Home Indicator", isOn: Binding(
                get: { model.crop.bottom >= CropSettings.homeIndicator - 0.001 },
                set: { model.crop.bottom = $0 ? CropSettings.homeIndicator : 0 }))
        }
        InspectorSection("Crop Edges", collapsed: true) {
            InspectorPair {
                ValueSlider("Top", value: edge(\.top), in: 0...0.4, format: .percent, default: 0)
                ValueSlider("Bottom", value: edge(\.bottom), in: 0...0.4, format: .percent, default: 0)
            }
            InspectorPair {
                ValueSlider("Left", value: edge(\.left), in: 0...0.4, format: .percent, default: 0)
                ValueSlider("Right", value: edge(\.right), in: 0...0.4, format: .percent, default: 0)
            }
            HStack {
                Text(model.crop.turns == 0 ? "Turn" : "Turned \(model.crop.turns * 90)°")
                Spacer()
                Button { model.turnRecording(by: 3) } label: { Image(systemName: "rotate.left") }
                    .help("Turn the recording a quarter turn to the left")
                Button { model.turnRecording(by: 1) } label: { Image(systemName: "rotate.right") }
                    .help("Turn the recording a quarter turn to the right, for footage recorded sideways")
            }
        }
        InspectorSection("Private Info", id: "clip.private") {
            if model.scanningPrivacy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading the recording…").foregroundStyle(.secondary)
                }
            } else if !model.privacyStatus.isEmpty {
                Text(model.privacyStatus).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Auto-Blur finds emails, phone numbers, card and bank numbers and API keys, and blurs them. The recording is read on this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let found = Dictionary(grouping: model.censors.filter { $0.label != "Area" }, by: \.label)
            ForEach(found.keys.sorted(), id: \.self) { label in
                FoundRow(label: label, count: found[label]?.count ?? 0)
            }
        }

        if !preview.isStill || !model.touches.isEmpty {
            InspectorGroupHeader("Taps")
            InspectorSection("Detection", id: "clip.taps") {
                HStack(spacing: 8) {
                    if model.detectingTaps {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: model.touches.isEmpty ? "hand.tap" : "hand.tap.fill")
                            .foregroundStyle(model.touches.isEmpty ? Color.secondary : Color.accentColor)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.detectingTaps ? "Looking for taps…" : tapSourceText)
                        if !model.tapStatus.isEmpty && !model.detectingTaps && !model.touches.isEmpty {
                            Text(model.tapStatus).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Menu {
                        if !preview.isStill {
                            Button("Find Taps in Recording") { model.detectTaps() }
                        }
                        Button("Import Tap Log…") { model.importTapLog() }
                        Divider()
                        Button("Remove All Taps", role: .destructive) { model.clearTaps() }
                            .disabled(model.touches.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Find, import or clear taps")
                    .accessibilityLabel("Tap options")
                }
                Toggle("Click Preview to Add Taps", isOn: $model.addingTaps)
                    .help("Pause where the finger lands, then click that spot on the device")
            }
            if !model.touches.isEmpty || model.touches.pointer != nil { TapEffectsSections() }
        }
    }
}
