import AnimatorKit
import SwiftUI
import UniformTypeIdentifiers

struct CanvasView: View {
    @Environment(AppModel.self) private var model
    private let preview: PreviewController
    /// Style mode shows the canvas on its own; Edit mode adds the timeline under it.
    private let showsTimeline: Bool
    @State private var dropTargeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The preview is owned by the model; observe it directly for its per-frame state.
    init(preview: PreviewController, showsTimeline: Bool = true) {
        self.preview = preview
        self.showsTimeline = showsTimeline
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // A dark neutral stage in both appearances, like a viewer in a video editor.
                Color(white: 0.13)
                    .contentShape(Rectangle())
                    .onTapGesture { model.select(nil) } // click empty stage: deselect
                if model.input == nil {
                    EmptyCanvas(targeted: dropTargeted)
                } else {
                    PreviewView(controller: preview)
                        .aspectRatio(CGFloat(preview.width) / CGFloat(preview.height), contentMode: .fit)
                        .overlay {
                            if model.drawingZoom || model.drawingCensor {
                                ZoomAreaDrawer()
                            } else if !model.addingTaps {
                                ZStack {
                                    if model.posingCamera {
                                        CanvasCamera(preview: preview)
                                    } else {
                                        CanvasDevice(preview: preview)
                                    }
                                    CanvasTitles(preview: preview)
                                    CanvasAreas(preview: preview)
                                }
                            }
                        }
                        .overlay {
                            if model.addingTaps {
                                GeometryReader { geo in
                                    Color.clear
                                        .contentShape(Rectangle())
                                        .onTapGesture(coordinateSpace: .local) { p in
                                            model.addTap(previewX: p.x / geo.size.width, previewY: p.y / geo.size.height)
                                        }
                                        .onHover { inside in
                                            if inside { NSCursor.crosshair.push() } else { NSCursor.pop() }
                                        }
                                }
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 18, y: 6)
                        // Outside the clip, so a wide bar can overhang a narrow (vertical) frame.
                        .overlay { FloatingToolbar(preview: preview) }
                        .overlay {
                            if model.showSafeZones { SafeZones(aspect: model.aspect) }
                        }
                        .padding(20)
                        // Changing format reshapes the canvas rather than jumping.
                        .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.86), value: model.aspect)
                        .accessibilityLabel("Preview")
                        .modifier(PlayheadAccessibilityValue(preview: preview, prefix: model.currentPreset.title))
                    if let error = preview.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .padding(10)
                            .floatingGlass(in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .frame(maxHeight: .infinity, alignment: .top)
                            .padding(.top, 16)
                    }
                    if model.drawingZoom || model.drawingCensor {
                        Label(model.drawingCensor ? "Drag over what to blur · Esc to cancel"
                                                  : "Drag over the screen to choose the area to zoom to · Esc to cancel",
                              systemImage: model.drawingCensor ? "eye.slash" : "plus.viewfinder")
                            .font(.callout)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .floatingGlass(in: Capsule())
                            .frame(maxHeight: .infinity, alignment: .top)
                            .padding(.top, 14)
                            .allowsHitTesting(false)
                    }
                    if model.addingTaps {
                        Label("Click the screen to add a tap at the playhead", systemImage: "hand.tap")
                            .font(.callout)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .floatingGlass(in: Capsule())
                            .frame(maxHeight: .infinity, alignment: .top)
                            .padding(.top, 14)
                            .allowsHitTesting(false)
                    }
                    if dropTargeted {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                            .padding(12)
                    }
                }
            }
            .environment(\.colorScheme, .dark)
            .dropDestination(for: URL.self) { urls, _ in
                func conforms(_ url: URL, _ t: UTType) -> Bool { UTType(filenameExtension: url.pathExtension)?.conforms(to: t) ?? false }
                let media = urls.filter { conforms($0, .movie) || conforms($0, .image) }
                let audio = urls.filter { conforms($0, .audio) && !conforms($0, .movie) }
                // No project: open the first one. Otherwise add to it (File > Open replaces).
                guard model.input != nil else {
                    guard let url = media.first else { return false }
                    model.open(url)
                    return true
                }
                guard !media.isEmpty || !audio.isEmpty else { return false }
                if !media.isEmpty { model.switchMode(to: .edit); model.addClips(media) }
                if !audio.isEmpty { model.dropAudio(audio) }
                return true
            } isTargeted: { dropTargeted = $0 }

            if model.input != nil && showsTimeline {
                TimelinePanel(preview: preview)
            }
        }
    }
}

struct EmptyCanvas: View {
    @Environment(AppModel.self) private var model
    let targeted: Bool

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(targeted ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
                    .frame(width: 112, height: 112)
                Image(systemName: targeted ? "arrow.down.circle.fill" : "iphone.gen3")
                    .font(.system(size: 46, weight: .light))
                    .foregroundStyle(targeted ? Color.accentColor : .secondary)
                    .symbolRenderingMode(.hierarchical)
                    .contentTransition(.symbolEffect(.replace))
            }
            VStack(spacing: 6) {
                Text("Drop a Screen Recording or Screenshot")
                    .font(.title2.weight(.semibold))
                Text("A video (MOV, MP4) or screenshot (PNG, JPEG, HEIC) from your iPhone,\niPad or Simulator becomes a device demo you can export in seconds.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("Choose File…") { model.chooseVideo() }
                .controlSize(.large)
                .keyboardShortcut("o")
            Text("or press ⌘O").font(.caption).foregroundStyle(.secondary)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(targeted ? Color.accentColor : Color.secondary.opacity(0.35),
                              style: StrokeStyle(lineWidth: targeted ? 2.5 : 1.5, dash: [8, 6]))
                .padding(24)
        }
        .animation(.snappy(duration: 0.2), value: targeted)
        .accessibilityElement(children: .contain)
    }
}

/// Drag to draw the rectangle a Zoom to Area move frames.
struct ZoomAreaDrawer: View {
    @Environment(AppModel.self) private var model
    @State private var from: CGPoint?
    @State private var to: CGPoint?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.18)
                if let a = from, let b = to {
                    let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.15))
                        .overlay { Rectangle().strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4])) }
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { v in
                    if from == nil { from = v.startLocation }
                    to = v.location
                }
                .onEnded { v in
                    let size = geo.size
                    model.finishZoomArea(from: CGPoint(x: v.startLocation.x / size.width, y: v.startLocation.y / size.height),
                                         to: CGPoint(x: v.location.x / size.width, y: v.location.y / size.height))
                    from = nil
                    to = nil
                })
            .onHover { inside in
                if inside { NSCursor.crosshair.push() } else { NSCursor.pop() }
            }
            .onExitCommand {
                model.drawingZoom = false
                model.drawingCensor = false
            }
        }
    }
}

/// Where social apps draw their own interface over a vertical video (about the top 10% and
/// bottom 20%), so titles placed there get covered.
struct SafeZones: View {
    let aspect: OutputAspect

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let vertical = aspect == .portrait || aspect == .social
            VStack(spacing: 0) {
                band("Platform UI").frame(height: h * (vertical ? 0.10 : 0.06))
                Spacer(minLength: 0)
                band(vertical ? "Captions and buttons" : "Platform UI").frame(height: h * (vertical ? 0.20 : 0.08))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func band(_ label: String) -> some View {
        ZStack {
            Rectangle().fill(Color.red.opacity(0.14))
            Rectangle().strokeBorder(Color.red.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
        }
    }
}
