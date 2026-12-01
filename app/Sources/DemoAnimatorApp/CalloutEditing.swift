import AnimatorKit
import SwiftUI

extension AppModel {
    /// Each tap with the control it hit and when, in output seconds (as titles are timed).
    func tapsWithControls() async -> [(time: Double, target: TapTarget)] {
        if tapTargets.count < touches.tracks.count { await findTapTargets() }
        let t0 = preview.trimStart, t1 = preview.trimEnd
        return tapTargets.compactMap { target in
            guard let at = editedTime(ofSource: target.sourceTime), at >= t0, at <= t1 else { return nil }
            return (at - t0, target)
        }
    }

    /// A callout on every tap's control, labelled with its words, in place of the callouts there
    /// were: one undo step. Returns how many it made.
    @discardableResult
    func labelTaps() async -> Int {
        guard !refuseLocked(.titles) else { return 0 }
        let taps = await tapsWithControls()
        let made = CalloutRenderer.fromTaps(taps, length: max(0.5, preview.trimEnd - preview.trimStart))
        guard !made.isEmpty else {
            notify(touches.isEmpty ? "This recording has no taps to label. Find or add taps first."
                : "None of the taps landed on something a callout can point at.")
            return 0
        }
        checkpoint()
        callouts = made
        return made.count
    }

    /// A callout on the control the tap starting at `time` (edited timeline) hit.
    func addCallout(forTapAtEdited time: Double) async {
        guard !refuseLocked(.titles) else { return }
        let taps = await tapsWithControls()
        let at = time - preview.trimStart
        guard let tap = taps.min(by: { abs($0.time - at) < abs($1.time - at) }), abs(tap.time - at) < 0.4,
              var c = CalloutRenderer.fromTaps([tap], length: max(0.5, preview.trimEnd - preview.trimStart)).first else {
            notify("Couldn't find what this tap landed on.")
            return
        }
        // Make room: it leaves the others where they are, shortening one it would overlap.
        c.start = max(c.start, callouts.filter { $0.start < tap.time }.map(\.end).max() ?? 0)
        checkpoint()
        callouts.removeAll { $0.start < tap.time + 0.3 && $0.end > c.start && abs($0.start - c.start) < 0.05 }
        callouts.append(c)
        callouts.sort { $0.start < $1.start }
    }

    func deleteCallout(_ id: UUID) {
        guard !refuseLocked(.titles) else { return }
        checkpoint()
        callouts.removeAll { $0.id == id }
    }

    func deleteAllCallouts() {
        guard !refuseLocked(.titles), !callouts.isEmpty else { return }
        checkpoint()
        callouts = []
    }

    /// One callout to edit in place. As with titles, typing settles into one undo step on its own.
    func binding(callout id: UUID) -> Binding<Callout>? {
        guard let current = callouts.first(where: { $0.id == id }) else { return nil }
        return Binding(get: { self.callouts.first { $0.id == id } ?? current },
                       set: { new in
                           guard let i = self.callouts.firstIndex(where: { $0.id == id }), self.callouts[i] != new,
                                 !self.refuseLocked(.titles) else { return }
                           self.callouts[i] = new
                       })
    }
}

/// Callouts: an outline round a tapped control, drawn on the device's screen, and its name on a
/// label beside the device, pinned to it as the device and the camera move.
struct CalloutsSection: View {
    @Environment(AppModel.self) private var model
    @State private var working = false

    var body: some View {
        InspectorSection("Callouts", id: "callouts") {
            Button {
                working = true
                Task {
                    await model.labelTaps()
                    working = false
                }
            } label: {
                Label(model.callouts.isEmpty ? "Label Every Tap" : "Label Every Tap Again", systemImage: "text.badge.plus")
            }
            .buttonStyle(InspectorPillButtonStyle())
            .disabled(working || model.touches.isEmpty)
            .help("Rings each tapped control on the screen and names it beside the device, from the words on the button. Each leads up to its tap and leaves as it happens.")
            if working {
                ProgressView().controlSize(.small)
            }
            ForEach(model.callouts) { c in
                if let callout = model.binding(callout: c.id) { CalloutRow(callout: callout) }
            }
            if model.callouts.count > 1 {
                Button("Remove All Callouts", role: .destructive) { model.deleteAllCallouts() }
                    .buttonStyle(.borderless)
            }
        }
    }
}

/// The selected callout (from the timeline's Callouts row): its words, look and side, when it's
/// on, and what it points at.
struct CalloutInspector: View {
    @Environment(AppModel.self) private var model
    @Binding var callout: Callout
    let length: Double

    var body: some View {
        InspectorSection("Callout", id: "callout") {
            CalloutRow(callout: $callout)
            // As the timeline shows it: past an intro card the video, and so this, starts later.
            let lead = model.preview.introLead
            ValueSlider("Starts", value: Binding(get: { Float(callout.start + lead) },
                                                 set: { callout.start = min(max(0, Double($0) - lead), max(0, length - 0.3)) }),
                        in: Float(lead)...Float(lead + max(0.3, length)), format: .seconds)
            ValueSlider("Length", value: Binding(get: { Float(callout.duration) }, set: { callout.duration = max(0.3, Double($0)) }),
                        in: 0.3...Float(max(0.6, min(15, length))), format: .seconds)
        }
        .help("Rings a control on the screen and names it beside the device, pinned to it as the device and camera move")
        InspectorDeleteButton("Delete Callout") { model.deleteCallout(callout.id) }
    }
}

/// One callout: its words, look, side and colour, and when it's on.
struct CalloutRow: View {
    @Environment(AppModel.self) private var model
    @Binding var callout: Callout

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(formatTime(callout.start))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                TextField("Label", text: $callout.text)
                    .textFieldStyle(.roundedBorder)
                    .disabled(callout.style == .outline)
                Button {
                    model.deleteCallout(callout.id)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
                .help("Delete this callout")
                .accessibilityLabel("Delete callout \(callout.text)")
            }
            HStack {
                Picker("Style", selection: $callout.style) {
                    ForEach(CalloutStyle.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .labelsHidden()
                Picker("Side", selection: $callout.side) {
                    ForEach(CalloutSide.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .labelsHidden()
                .disabled(callout.style == .outline)
                ColorPicker("Colour", selection: Binding(get: { model.color(callout.color) },
                                                         set: { callout.color = model.rgbColor($0) }), supportsOpacity: false)
                    .labelsHidden()
            }
            .controlSize(.small)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { model.preview.seek(to: model.preview.trimStart + callout.start + min(1, callout.duration / 2)) }
    }
}
