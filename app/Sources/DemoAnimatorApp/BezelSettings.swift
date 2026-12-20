import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension Notification.Name {
    /// Device frames were added or removed.
    static let bezelsChanged = Notification.Name("OrbitoBezelsChanged")
}

/// Settings › Device Frames: official Apple Product Bezels brought by the user for the Flat look.
/// Bezelcut ships none of Apple's; the user downloads Apple's Product Bezels, agrees to Apple's
/// licence, and adds them here.
struct BezelSettings: View {
    @State private var devices = Bezels.group(Bezels.installed())
    @State private var mounted: [URL] = []
    @State private var status = ""
    @State private var statusIsError = false
    @State private var working = false
    @State private var dropping = false

    private var frameCount: Int {
        devices.reduce(0) { $0 + $1.bezels.count }
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    SettingsIconBadge(
                        systemImage: "iphone.gen3",
                        tint: frameCount == 0 ? .secondary : .green,
                        size: 32
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Apple Product Bezels")
                            .font(.headline)
                        Text(frameCount == 0
                             ? "Bezelcut’s built-in frames are active for the Flat look."
                             : "\(devices.count) device\(devices.count == 1 ? "" : "s") · \(frameCount) frame\(frameCount == 1 ? "" : "s") installed")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    SettingsStatusPill(
                        title: frameCount == 0 ? "Built-in Only" : "\(devices.count) Devices",
                        tint: frameCount == 0 ? .secondary : .green,
                        showDot: frameCount > 0
                    )
                }
                .padding(.vertical, 2)

                VStack(spacing: 10) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(dropping ? Color.accentColor : Color.secondary)

                    VStack(spacing: 3) {
                        Text(dropping ? "Release to add device frames" : "Drop Apple’s bezel disk or PNG folder here")
                            .font(.callout.weight(.medium))
                        Text("Download from Apple Design Resources, open the disk image to accept Apple’s licence, then add it here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 8) {
                        Button("Add Frames…", action: choose)
                        Button {
                            NSWorkspace.shared.open(Bezels.appleDownloads)
                        } label: {
                            HStack(spacing: 4) {
                                Text("Get Apple’s Frames")
                                Image(systemName: "arrow.up.right")
                                    .font(.caption2.weight(.semibold))
                            }
                        }
                        if working {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .disabled(working)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .padding(.horizontal, 12)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(dropping ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.03))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            dropping ? Color.accentColor : Color.primary.opacity(0.16),
                            style: StrokeStyle(lineWidth: dropping ? 1.5 : 1, dash: [5, 4])
                        )
                )
                .animation(.easeInOut(duration: 0.15), value: dropping)
                .padding(.vertical, 2)
            }

            if !mounted.isEmpty {
                Section("Detected Bezel Disks") {
                    ForEach(mounted, id: \.self) { volume in
                        HStack(spacing: 10) {
                            SettingsIconBadge(systemImage: "externaldrive.fill", tint: .blue, size: 26)
                            Text(volume.lastPathComponent)
                                .lineLimit(1)
                            Spacer()
                            Button("Add") { add([volume]) }
                                .controlSize(.small)
                                .disabled(working)
                        }
                    }
                }
            }

            if !devices.isEmpty {
                Section("Installed Frames") {
                    ForEach(Bezels.Category.allCases, id: \.self) { cat in
                        let names = devices.filter { $0.category == cat }.map(\.name)
                        if !names.isEmpty {
                            LabeledContent(cat.title) {
                                Text(names.joined(separator: ", "))
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.trailing)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    HStack {
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([Bezels.folder])
                        }
                        Spacer()
                        Button("Remove All", role: .destructive) {
                            try? Bezels.remove()
                            refresh(changed: true)
                            statusIsError = false
                            status = "Removed every added device frame."
                        }
                    }
                }
            }

            if !status.isEmpty {
                Section {
                    SettingsFeedbackRow(message: status, isError: statusIsError)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(devices.isEmpty && mounted.isEmpty)
        .fixedSize(horizontal: false, vertical: devices.isEmpty && mounted.isEmpty)
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            Task { add(await fileURLs(providers)) }
            return true
        }
        .onAppear { refresh(changed: false) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            refresh(changed: false)
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
            refresh(changed: false)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.png, .folder, .diskImage, .volume]
        panel.directoryURL = URL(fileURLWithPath: "/Volumes")
        panel.prompt = "Add"
        panel.message = "Choose Apple's bezel disk once it's open, or a folder of its PNGs."
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }

    private func add(_ urls: [URL]) {
        // A disk image is opened rather than read: Finder shows Apple's licence to agree to, and
        // the disk it opens is then offered above.
        let images = urls.filter { $0.pathExtension.lowercased() == "dmg" }
        for image in images { NSWorkspace.shared.open(image) }
        let rest = urls.filter { $0.pathExtension.lowercased() != "dmg" }
        guard !rest.isEmpty else {
            if !images.isEmpty {
                statusIsError = false
                status = "Agree to Apple's licence in the window that opens, then add the disk that appears."
            }
            return
        }
        working = true
        statusIsError = false
        status = "Adding…"
        Task.detached {
            let outcome = Result { try Bezels.install(from: rest) }
            await MainActor.run {
                working = false
                switch outcome {
                case .success(let r):
                    statusIsError = r.added.isEmpty
                    var line = r.added.isEmpty ? "No device frames found there." : "Added \(r.added.count) frame\(r.added.count == 1 ? "" : "s")."
                    if !r.skipped.isEmpty { line += " Left out \(r.skipped.count): " + r.skipped.prefix(3).map { "\($0.0) (\($0.1))" }.joined(separator: ", ") + (r.skipped.count > 3 ? "…" : "") }
                    status = line
                case .failure(let e):
                    statusIsError = true
                    status = "Couldn't add them: \(e.localizedDescription)"
                }
                refresh(changed: true)
            }
        }
    }

    private func refresh(changed: Bool) {
        devices = Bezels.group(Bezels.installed())
        let installedNames = Set(Bezels.installed().map(\.id))
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        // Apple's disks are named Bezel-…; offer those whose pictures aren't all in yet.
        mounted = volumes.filter { v in
            guard v.lastPathComponent.hasPrefix("Bezel-") else { return false }
            let names = Bezels.pngs(under: [v]).map { $0.deletingPathExtension().lastPathComponent }
            return names.contains { Bezels.parse(name: $0) != nil && !installedNames.contains($0) }
        }
        if changed { NotificationCenter.default.post(name: .bezelsChanged, object: nil) }
    }

    private func fileURLs(_ providers: [NSItemProvider]) async -> [URL] {
        var urls: [URL] = []
        for p in providers {
            if let url = try? await p.loadItem(forTypeIdentifier: UTType.fileURL.identifier) as? URL {
                urls.append(url)
            } else if let data = try? await p.loadItem(forTypeIdentifier: UTType.fileURL.identifier) as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) {
                urls.append(url)
            }
        }
        return urls
    }
}
