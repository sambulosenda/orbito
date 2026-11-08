import AnimatorKit
import SwiftUI

struct TransportBar: View {
    @ObservedObject var preview: PreviewController
    var markers: [Double] = []

    var body: some View {
        HStack(spacing: 12) {
            Button {
                preview.togglePlay()
            } label: {
                Image(systemName: preview.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderless)
            .help(preview.isPlaying ? "Pause (Space)" : "Play (Space)")
            .accessibilityLabel(preview.isPlaying ? "Pause" : "Play")

            Text(formatTime(preview.time))
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .frame(width: 58, alignment: .trailing)
                .accessibilityLabel("Current time")

            TimelineScrubber(preview: preview, markers: markers)

            Text(formatTime(preview.duration))
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .leading)
                .accessibilityLabel("Duration")

            Divider().frame(height: 20)

            HStack(spacing: 4) {
                Image(systemName: "scissors").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(formatTime(preview.trimEnd - preview.trimStart))
                    .font(.system(size: 12).monospacedDigit())
            }
            .help("Trimmed length. Drag the handles, or press I and O to set the in and out points at the playhead.")
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Trimmed length \(formatTime(preview.trimEnd - preview.trimStart))")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

/// Filmstrip timeline with a draggable trim region and playhead.
struct TimelineScrubber: View {
    @ObservedObject var preview: PreviewController
    var markers: [Double] = []
    @State private var dragging: Handle?
    private enum Handle { case start, end }

    private let height: CGFloat = 40
    private let handleWidth: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let d = max(preview.duration, 0.001)
            let x: (Double) -> CGFloat = { CGFloat($0 / d) * w }
            let time: (CGFloat) -> Double = { Double(min(max($0, 0), w) / max(w, 1)) * d }
            let x0 = x(preview.trimStart), x1 = x(preview.trimEnd)

            ZStack(alignment: .topLeading) {
                // Filmstrip.
                HStack(spacing: 0) {
                    ForEach(Array(preview.filmstrip.enumerated()), id: \.offset) { _, img in
                        Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: w / CGFloat(max(preview.filmstrip.count, 1)), height: height)
                            .clipped()
                    }
                }
                .frame(width: w, height: height, alignment: .leading)
                .background(Color.primary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                // Dim outside the trim.
                Rectangle().fill(.black.opacity(0.5))
                    .frame(width: max(0, x0), height: height)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 6))
                Rectangle().fill(.black.opacity(0.5))
                    .frame(width: max(0, w - x1), height: height)
                    .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: 6, topTrailingRadius: 6))
                    .offset(x: x1)

                // Trim frame (yellow, as in Photos/QuickTime trimming).
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.yellow, lineWidth: 3)
                    .frame(width: max(handleWidth * 2, x1 - x0), height: height)
                    .offset(x: x0)
                    .allowsHitTesting(false)
                handle(.start).offset(x: x0)
                    .highPriorityGesture(trimDrag(.start, time: time))
                handle(.end).offset(x: x1 - handleWidth)
                    .highPriorityGesture(trimDrag(.end, time: time))

                // Tap markers.
                ForEach(Array(markers.enumerated()), id: \.offset) { _, t in
                    Circle()
                        .fill(Color.accentColor)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                        .frame(width: 9, height: 9)
                        .offset(x: x(t) - 4.5, y: height - 4.5)
                        .allowsHitTesting(false)
                }

                // Playhead.
                Capsule().fill(.white)
                    .frame(width: 3, height: height + 8)
                    .shadow(color: .black.opacity(0.5), radius: 1.5)
                    .offset(x: x(preview.time) - 1.5, y: -4)
                    .allowsHitTesting(false)
            }
            .frame(width: w, height: height)
            .coordinateSpace(.named("scrubber"))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                preview.pause()
                preview.seek(to: time(v.location.x))
            })
        }
        .frame(height: 40)
        .padding(.vertical, 4)
        .accessibilityElement()
        .accessibilityLabel("Timeline")
        .accessibilityValue("\(formatTime(preview.time)) of \(formatTime(preview.duration)), trimmed from \(formatTime(preview.trimStart)) to \(formatTime(preview.trimEnd))")
        .accessibilityAdjustableAction { dir in
            let step = max(0.1, preview.duration / 50)
            preview.seek(to: preview.time + (dir == .increment ? step : -step))
        }
    }

    private func handle(_ which: Handle) -> some View {
        UnevenRoundedRectangle(
            topLeadingRadius: which == .start ? 6 : 0, bottomLeadingRadius: which == .start ? 6 : 0,
            bottomTrailingRadius: which == .end ? 6 : 0, topTrailingRadius: which == .end ? 6 : 0)
            .fill(Color.yellow)
            .frame(width: handleWidth, height: height)
            .overlay {
                Image(systemName: which == .start ? "chevron.compact.left" : "chevron.compact.right")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.black.opacity(0.7))
            }
            .contentShape(Rectangle().inset(by: -6))
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .accessibilityLabel(which == .start ? "Trim start" : "Trim end")
    }

    private func trimDrag(_ which: Handle, time: @escaping (CGFloat) -> Double) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("scrubber"))
            .onChanged { v in
                preview.pause()
                let t = time(v.location.x)
                if which == .start {
                    let (s, _) = preview.setTrim(start: t)
                    preview.seek(to: s)
                } else {
                    let (_, e) = preview.setTrim(end: t)
                    preview.seek(to: e)
                }
            }
    }
}
