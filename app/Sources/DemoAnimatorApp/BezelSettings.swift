import AnimatorKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension Notification.Name {
    /// Device frames were added or removed.
    static let bezelsChanged = Notification.Name("OrbitoBezelsChanged")
}

/// Settings: device frames the user brings. Bezelcut ships none of Apple's; the user downloads
/// Apple's Product Bezels, agrees to Apple's licence, and adds them here.
struct BezelSettings: View {
    @State private var devices = Bezels.group(Bezels.installed())
    @State private var mounted: [URL] = []
    @State private var status = ""
    @State private var working = false
    @State private var dropping = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("Device Frames", systemImage: "iphone.gen3")
                    .font(.headline)
                Spacer()
                let count = devices.reduce(0) { $0 + $1.bezels.count }
                Text(count == 0 ? "None Added" : "\(devices.count) Devices")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(count == 0 ? Color.secondary : Color.green)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill((count == 0 ? Color.secondary : Color.green).opacity(0.14)))
            }
            Text("The Flat look shows your recording in a device frame. Bezelcut's own frames are built in. To use Apple's photos of its devices as well, download Apple's product bezels, agree to Apple's licence, then add the opened disk or its PNG folder here.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button("Get Apple's Frames…") { NSWorkspace.shared.open(Bezels.appleDownloads) }
                Button("Add Frames…", action: choose)
                Spacer()
                if working { ProgressView().controlSize(.small) }
            }
            .disabled(working)

            ForEach(mounted, id: \.self) { volume in
                HStack {
                    Image(systemName: "externaldrive")
                        .foregroundStyle(.secondary)
                    Text(volume.lastPathComponent)
                        .lineLimit(1)
                    Spacer()
                    Button("Add") { add([volume]) }
                        .disabled(working)
                }
                .font(.callout)
            }

            if !devices.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Bezels.Category.allCases, id: \.self) { cat in
                        let names = devices.filter { $0.category == cat }.map(\.name)
                        if !names.isEmpty {
                            (Text(cat.title + ": ").fontWeight(.medium) + Text(names.joined(separator: ", ")))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                HStack(spacing: 8) {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bezels.folder]) }
                    Button("Remove All", role: .destructive) {
                        try? Bezels.remove()
                        refresh(changed: true)
                        status = "Removed every device frame."
                    }
                }
                .controlSize(.small)
            }

            if !status.isEmpty {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(dropping ? 6 : 0)
        .background(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: dropping ? 2 : 0))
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
            if !images.isEmpty { status = "Agree to Apple's licence in the window that opens, then add the disk that appears." }
            return
        }
        working = true
        status = "Adding…"
        Task.detached {
            let outcome = Result { try Bezels.install(from: rest) }
            await MainActor.run {
                working = false
                switch outcome {
                case .success(let r):
                    var line = r.added.isEmpty ? "No device frames found there." : "Added \(r.added.count) frame\(r.added.count == 1 ? "" : "s")."
                    if !r.skipped.isEmpty { line += " Left out \(r.skipped.count): " + r.skipped.prefix(3).map { "\($0.0) (\($0.1))" }.joined(separator: ", ") + (r.skipped.count > 3 ? "…" : "") }
                    status = line
                case .failure(let e):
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
