import AnimatorKit
import SwiftUI

/// Timeline action: find the stretches where nothing on screen moves and shorten them in one step.
struct TrimPausesButton: View {
    @Environment(AppModel.self) private var model
    @State private var showing = false
    @AppStorage("pauseKeep") private var keep = 0.6

    var body: some View {
        Button {
            showing = true
            if model.pauses == nil { model.findPauses() }
        } label: {
            Label("Pauses", systemImage: "timer")
        }
        .help("Find pauses where nothing happens on screen and shorten them")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            PausePopover(keep: $keep) { showing = false }
                .environment(model)
        }
        .onChange(of: showing) { _, open in model.pausePreviewKeep = open ? keep : nil }
        .onChange(of: keep) { _, k in if showing { model.pausePreviewKeep = k } }
    }
}

private struct PausePopover: View {
    @Environment(AppModel.self) private var model
    @Binding var keep: Double
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Trim Pauses", systemImage: "timer").font(.headline)
            if model.findingPauses || model.pauses == nil {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Looking for moments where nothing moves…").foregroundStyle(.secondary)
                }
            } else if model.pauseCuts(keep: keep).isEmpty {
                Text("No long pauses. Every stretch already has something happening.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack { Spacer(); Button("Done", action: done).keyboardShortcut(.defaultAction) }
            } else {
                let cuts = model.pauseCuts(keep: keep)
                let before = model.preview.duration
                let after = model.durationAfterTrimmingPauses(keep: keep)
                Text("Found \(cuts.count) pause\(cuts.count == 1 ? "" : "s") where the screen sits still. They're highlighted in the timeline.")
                    .fixedSize(horizontal: false, vertical: true)
                Picker("Keep each", selection: $keep) {
                    Text("0.3 s").tag(0.3)
                    Text("0.6 s").tag(0.6)
                    Text("1 s").tag(1.0)
                }
                .pickerStyle(.segmented)
                .help("How long each pause lasts afterwards: a beat to see the result, and a lead-in to the next action")
                Text("\(formatTime(before)) → \(formatTime(after))  ·  \(String(format: "%.1f", before - after)) s shorter")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                HStack {
                    Text("Undo puts them back.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel", action: done)
                    Button("Trim \(cuts.count) Pause\(cuts.count == 1 ? "" : "s")") {
                        model.trimPauses(keep: keep)
                        done()
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(16)
        .frame(width: 340)
    }
}

/// Red marks over the video lane on the stretches Trim Pauses would remove.
struct PauseHighlights: View {
    @Environment(AppModel.self) private var model
    let x: (Double) -> CGFloat
    let height: CGFloat

    var body: some View {
        if let keep = model.pausePreviewKeep {
            ForEach(Array(model.pauseHighlights(keep: keep).enumerated()), id: \.offset) { _, r in
                Rectangle()
                    .fill(Color.red.opacity(0.35))
                    .overlay { Rectangle().strokeBorder(Color.red.opacity(0.9), lineWidth: 1) }
                    .frame(width: max(2, x(r.upperBound) - x(r.lowerBound)), height: height)
                    .offset(x: x(r.lowerBound))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}
