import AnimatorKit
import AppKit
import SwiftUI

/// A code clip's controls in the inspector: the words, colours and numbers its page reads.
/// Changes are gathered, then filmed into a new movie with Update (filming takes a moment, so it
/// doesn't run on every key), and the change is one step in Undo.
struct CodeClipInspector: View {
    @Environment(AppModel.self) private var model
    let url: URL
    @State private var draft: [String: CodeClip.Value] = [:]
    @State private var filming = false
    @State private var problem: String?

    var body: some View {
        if let clip = model.codeClip(for: url) {
            InspectorSection("Code Clip", id: "codeClip") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(clip.name) · \(Int(clip.points.width.rounded()))×\(Int(clip.points.height.rounded())) · \(String(format: "%.1f", clip.duration)) s")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(clip.controls, id: \.id) { control in
                        row(control, clip: clip)
                    }
                    .disabled(filming)
                    if let problem {
                        Text(problem).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                    }
                    HStack {
                        Button("Reset") { draft = [:]; Task { await apply(clip, values: [:]) } }
                            .disabled(filming || clip.values.isEmpty)
                            .help("Every control back to the clip's own default")
                        Spacer()
                        if filming { ProgressView().controlSize(.small) }
                        Button("Update") { Task { await apply(clip, values: merged(clip)) } }
                            .keyboardShortcut(.defaultAction)
                            .disabled(filming || merged(clip) == clip.values)
                            .help("Films the clip again with these values")
                    }
                    .controlSize(.small)
                }
            }
            .onChange(of: clip.fileName) { draft = [:]; problem = nil }
        }
    }

    private func merged(_ clip: CodeClip) -> [String: CodeClip.Value] {
        var v = clip.values
        for (k, x) in draft { v[k] = x }
        return v.filter { k, x in clip.controls.first { $0.id == k }?.defaultValue != x }
    }

    private func current(_ c: CodeClip.Control, _ clip: CodeClip) -> CodeClip.Value { draft[c.id] ?? clip.value(c.id) ?? c.defaultValue }

    @ViewBuilder private func row(_ c: CodeClip.Control, clip: CodeClip) -> some View {
        switch c.type {
        case .text:
            VStack(alignment: .leading, spacing: 3) {
                Text(c.label).font(.caption).foregroundStyle(.secondary)
                TextField(c.label, text: Binding(get: { current(c, clip).string ?? "" }, set: { draft[c.id] = .string($0) }), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .onSubmit { Task { await apply(clip, values: merged(clip)) } }
            }
        case .color:
            InspectorRow(c.label) {
                ColorPicker(c.label, selection: Binding(
                    get: { Color(hex: current(c, clip).string ?? "#FFFFFF") },
                    set: { draft[c.id] = .string($0.hex) }), supportsOpacity: false)
                    .labelsHidden()
            }
        case .number:
            let range = c.range(around: current(c, clip).number ?? 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(c.label).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: (c.step ?? 0.01) >= 1 ? "%.0f" : "%.2f", current(c, clip).number ?? 0)).font(.caption.monospacedDigit())
                }
                Slider(value: Binding(get: { current(c, clip).number ?? range.lowerBound }, set: { draft[c.id] = c.stepped($0) }), in: range)
            }
        case .toggle:
            Toggle(c.label, isOn: Binding(get: { current(c, clip).bool ?? false }, set: { draft[c.id] = .bool($0) }))
        case .choice:
            InspectorRow(c.label) {
                Picker(c.label, selection: Binding(get: { current(c, clip).string ?? "" }, set: { draft[c.id] = .string($0) })) {
                    ForEach(c.options ?? [], id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
        case .image:
            InspectorRow(c.label) {
                Text(current(c, clip).string.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "None")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.image]
                    if panel.runModal() == .OK, let u = panel.url { draft[c.id] = .string(u.path) }
                }
            }
        }
    }

    @MainActor private func apply(_ clip: CodeClip, values: [String: CodeClip.Value]) async {
        var new = clip
        new.values = values
        guard new.fileName != clip.fileName else { return }
        filming = true
        problem = nil
        defer { filming = false }
        do {
            let out = try await CodeClipRenderer.render(new)
            guard await model.changeCodeClip(clip, to: new, movie: out.movie) else {
                problem = "The clip changed while this was being filmed. Update it again."
                return
            }
            draft = [:]
        } catch {
            problem = (error as? CodeClipRenderer.PageError).map { "The page went wrong:\n\($0.description)" } ?? error.localizedDescription
        }
    }
}

private extension Color {
    init(hex: String) {
        let h = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let v = UInt32(h, radix: 16) ?? 0xFFFFFF
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    var hex: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()))
    }
}
