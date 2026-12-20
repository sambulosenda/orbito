import AnimatorKit
import ImageIO
import SwiftUI

/// A picture on the video (a title showing a picture in place of words): which picture, when it
/// shows, where and how big, how it arrives and leaves, and its shadow.
struct PictureInspector: View {
    @Environment(AppModel.self) private var model
    @Binding var title: Title
    let length: Double
    /// A small copy of the picture, read once per picture (the body runs on every slider step).
    @State private var thumbnail: NSImage?

    private func seconds(_ key: WritableKeyPath<Title, Double>) -> Binding<Float> {
        Binding(get: { Float(title[keyPath: key]) }, set: { title[keyPath: key] = Double($0) })
    }

    /// The start as the timeline shows it: past an intro card the video starts later, and so this.
    private var shownStart: Binding<Float> {
        let lead = model.preview.introLead
        return Binding(get: { Float(title.start + lead) }, set: { title.start = Double($0) - lead })
    }
    private var shownStarts: ClosedRange<Float> {
        let lead = Float(model.preview.introLead)
        return lead...lead + Float(length)
    }

    private var place: Binding<String> {
        Binding(get: {
            guard abs(title.x - 0.5) < 0.01 else { return "custom" }
            switch title.y {
            case 0.07...0.16: return "top"
            case 0.49...0.51: return "middle"
            case 0.86...0.88: return "bottom"
            default: return "custom"
            }
        }, set: {
            // Clear of the frame's edge by a little more than the picture's half height.
            let half = Float(TitleRenderer.box(title, frame: frameSize).height / 2)
            switch $0 {
            case "top": title.y = min(0.5, max(0.1, half + 0.04))
            case "middle": title.y = 0.5
            case "bottom": title.y = max(0.5, min(0.87, 1 - half - 0.04))
            default: return
            }
            title.x = 0.5
        })
    }

    private var frameSize: CGSize {
        let f = model.aspect.size(.hd1080)
        return CGSize(width: f.width, height: f.height)
    }

    static func thumbnail(_ url: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 128,
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }

    private var name: String { title.image?.lastPathComponent ?? "Picture" }
    private var found: Bool { title.image.map { FileManager.default.isReadableFile(atPath: $0.path) } ?? false }

    var body: some View {
        let frame = frameSize
        InspectorGroupHeader("Content")
        InspectorSection("Picture", id: "picture") {
            HStack(spacing: 10) {
                Group {
                    if found, let thumbnail {
                        Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fit)
                    } else {
                        Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
                    }
                }
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
                .accessibilityHidden(true)
                .task(id: title.image) { thumbnail = title.image.flatMap(Self.thumbnail) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).lineLimit(1).truncationMode(.middle)
                    if !found {
                        Text("Can't find this picture. Replace it, or put the file back.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 4)
                Button("Replace…") { model.replacePicture(title.id) }
                    .help("Show another picture here, keeping its place, size, timing and look")
            }
            InspectorPair {
                ValueSlider("Starts", value: shownStart, in: shownStarts, format: .seconds)
                ValueSlider("Lasts", value: seconds(\.duration), in: 0.5...max(0.6, Float(length)), format: .seconds, default: 3)
            }
        }

        InspectorGroupHeader("Transform")
        InspectorSection("Size & Position", id: "picture.transform") {
            InspectorSegmented("Layering", selection: $title.depth, items: [
                SegmentItem(LayerDepth.scene, "3D"), SegmentItem(LayerDepth.front, "Front"), SegmentItem(LayerDepth.back, "Back"),
            ])
            .help("Front: over the device. Back: behind it. 3D: beside the device in the scene, moving with the camera")
            InspectorSegmented("Place", selection: place, items: [
                SegmentItem("top", "Top", symbol: "align.vertical.top"),
                SegmentItem("middle", "Middle", symbol: "align.vertical.center"),
                SegmentItem("bottom", "Bottom", symbol: "align.vertical.bottom"),
            ])
            PositionControl(title: "Position", x: $title.x, y: $title.y, xRange: 0...1, yRange: 0...1,
                            aspect: frame.width / max(1, frame.height), centre: (0.5, 0.5),
                            defaults: (0.5, 0.5, 0)) {
                title.x = 0.5
                title.y = 0.5
            }
            .help("Or drag the picture on the canvas")
            ValueSlider("Size", value: $title.size, in: 0.05...1.5, format: .percent)
                .help("The picture's height, as a share of the frame's shorter side")
            HStack(spacing: 8) {
                Text("Rotation").accessibilityHidden(true)
                Spacer(minLength: 8)
                IconField(symbol: "rotate.right", name: "Picture rotation", value: $title.rotation,
                          range: -180...180, format: .degrees, resetTo: 0)
                    .frame(width: 92)
            }
        }

        InspectorGroupHeader("Animation")
        InspectorSection("Animation", id: "picture.animation") {
            TextAnimField(label: "In", selection: $title.animIn, wholeOnly: true) { anim in
                model.previewTitleAnim(anim, title: title.id, leaving: false, name: anim?.title)
            }
            TextAnimField(label: "Out", selection: $title.animOut, wholeOnly: true) { anim in
                model.previewTitleAnim(anim, title: title.id, leaving: true, name: anim?.title)
            }
        }

        InspectorGroupHeader("Appearance")
        InspectorSection("Shadow", id: "picture.shadow", isOn: $title.shadow) {
            HStack(alignment: .center, spacing: 14) {
                VStack(spacing: 12) {
                    ValueSlider("Strength", value: $title.shadowStrength, in: 0...2.2, format: .percent, default: 1)
                    ValueSlider("Blur", value: $title.shadowBlur, in: 0...3, format: .multiplier, default: 1)
                    InspectorColorRow("Colour", spoken: "Shadow colour", selection: Binding(get: { model.color(title.shadowColor) },
                                                                  set: { title.shadowColor = model.rgbColor($0) }))
                }
                XYPad(title: "Shadow offset", x: $title.shadowX, y: $title.shadowY, xRange: -0.3...0.3, yRange: -0.3...0.3,
                      aspect: 1, centre: (0, 0))
                    .frame(width: 92)
            }
        }
        InspectorDeleteButton(model.deleteLabel(singular: "Picture", plural: "Pictures")) {
            model.deleteAllSelected()
        }
    }
}
