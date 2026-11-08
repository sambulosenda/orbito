import AnimatorKit
import SwiftUI

struct PresetSidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            Section("Motion") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 12) {
                    ForEach(motionPresets) { info in
                        Button {
                            model.motion = info.preset
                        } label: {
                            PresetRow(info: info, selected: model.motion == info.preset, thumbs: model.thumbnails)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(model.motion == info.preset ? [.isButton, .isSelected] : .isButton)
                            .accessibilityHint(info.summary)
                    }
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
            }
            Section("Format") {
                AspectGrid()
                    .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
            }
        }
        .listStyle(.sidebar)
    }
}

/// A preset tile: an engine-rendered still that plays the motion on hover.
struct PresetRow: View {
    @Environment(AppModel.self) private var model
    @ObservedObject private var thumbs: ThumbnailRenderer
    let info: MotionPresetInfo
    let selected: Bool
    @State private var hoverStart: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(info: MotionPresetInfo, selected: Bool, thumbs: ThumbnailRenderer) {
        self.info = info
        self.selected = selected
        _thumbs = ObservedObject(wrappedValue: thumbs)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack {
                if let start = hoverStart, !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                        let t = ctx.date.timeIntervalSince(start).truncatingRemainder(dividingBy: 4.5)
                        thumbnail(thumbs.image(info.preset, at: t, cached: false))
                    }
                } else {
                    thumbnail(thumbs.image(info.preset, at: info.heroTime))
                        .id(thumbs.generation)
                }
            }
            .aspectRatio(4.0 / 3.0, contentMode: .fill)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 2.5 : 1)
            }
            .shadow(color: .black.opacity(hoverStart != nil ? 0.18 : 0.08), radius: hoverStart != nil ? 6 : 2, y: 1)
            .scaleEffect(hoverStart != nil && !reduceMotion ? 1.015 : 1)
            .animation(.snappy(duration: 0.2), value: hoverStart != nil)

            HStack(spacing: 6) {
                Text(info.title)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                    .foregroundStyle(selected ? Color.accentColor : .primary)
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(.vertical, 2)
        .onHover { inside in hoverStart = inside ? Date() : nil }
        .help(info.summary)
    }

    @ViewBuilder
    private func thumbnail(_ image: CGImage?) -> some View {
        if let image {
            Image(decorative: image, scale: 2).resizable().interpolation(.high)
        } else {
            Rectangle().fill(.quaternary)
        }
    }
}

struct AspectGrid: View {
    @Environment(AppModel.self) private var model
    private let columns = [GridItem(.adaptive(minimum: 64), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(OutputAspect.allCases, id: \.self) { aspect in
                Button {
                    model.aspect = aspect
                } label: {
                    AspectTile(aspect: aspect, selected: model.aspect == aspect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct AspectTile: View {
    let aspect: OutputAspect
    let selected: Bool
    @State private var hovering = false

    private var label: (String, String?) {
        switch aspect {
        case .landscape: return ("16:9", "YouTube")
        case .portrait: return ("9:16", "Reels")
        case .social: return ("4:5", "Feed")
        case .square: return ("1:1", "Square")
        case .appStore886: return ("App Store", "886×1920")
        case .appStore1080: return ("App Store", "1080×1920")
        }
    }

    var body: some View {
        let size = aspect.size(.hd1080)
        let ratio = CGFloat(size.width) / CGFloat(size.height)
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                    .overlay { RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.6), lineWidth: 1.2) }
                    .frame(width: ratio >= 1 ? 30 : 30 * ratio, height: ratio >= 1 ? 30 / ratio : 30)
            }
            .frame(height: 32)
            Text(label.0).font(.system(size: 10, weight: .medium)).monospacedDigit()
            if let sub = label.1 {
                Text(sub).font(.system(size: 9)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background { RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(selected ? Color.accentColor.opacity(0.1) : (hovering ? Color.primary.opacity(0.05) : .clear)) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label.0) \(label.1 ?? "")")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
