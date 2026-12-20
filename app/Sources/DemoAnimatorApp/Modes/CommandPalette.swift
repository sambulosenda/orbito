import AnimatorKit
import SwiftUI

/// One thing ⌘K can do.
struct PaletteCommand: Identifiable {
    let title: String
    let group: String
    let symbol: String
    var shortcut: String = ""
    var enabled = true
    let run: () -> Void
    var id: String { group + "/" + title }
}

extension AppModel {
    /// Everything the command bar offers, in the order shown when the search is empty.
    var paletteCommands: [PaletteCommand] {
        let hasVideo = input != nil
        var c: [PaletteCommand] = []
        func add(_ title: String, _ group: String, _ symbol: String, _ shortcut: String = "", enabled: Bool = true, _ run: @escaping () -> Void) {
            c.append(PaletteCommand(title: title, group: group, symbol: symbol, shortcut: shortcut, enabled: enabled, run: run))
        }
        add("Auto-Create & Export…", "Create", "wand.and.sparkles", "⇧⌘M", enabled: hasVideo && canPolish) { self.showMakeVideo = true }
        let editing = hasVideo
        add("Refine Current Video", "Edit", "sparkles", enabled: editing && canPolish) { self.switchMode(to: .edit); self.polishWholeVideo() }
        add("Add Title at Playhead", "Edit", "textformat", enabled: editing) { self.switchMode(to: .edit); self.addTitle() }
        add("Add Picture at Playhead…", "Edit", "photo", enabled: editing) { self.switchMode(to: .edit); self.addPicture() }
        add("Auto-Generate Captions (On-Device)", "Captions", "waveform.badge.mic", enabled: editing && !transcribingCaptions) { self.generateCaptions() }
        add("Add Caption at Playhead", "Captions", "captions.bubble", enabled: editing) { self.addCaptionCue() }
        add("Import Captions (SRT / VTT)…", "Captions", "doc.text", enabled: editing) { self.importCaptionsSRT() }
        add("Export Captions (SRT)…", "Captions", "square.and.arrow.up", enabled: !captions.cues.isEmpty) { self.exportCaptionsSRT() }
        add("Zoom to Area at Playhead", "Camera", "plus.viewfinder", enabled: editing) { self.switchMode(to: .edit); self.addShot(.zoomToArea) }
        for choice in CameraMoveKind.choices where choice.kind != .zoomToArea {
            add("Add \(choice.name) at Playhead", "Camera", choice.symbol, enabled: editing) { self.switchMode(to: .edit); self.addShot(choice.kind) }
        }
        add("Add Device Move at Playhead", "Camera", "iphone.motion", enabled: editing) { self.switchMode(to: .edit); self.addDeviceMove() }
        add("Add Device Track…", "Multi-Device", "plus.rectangle.on.rectangle", "⇧⌘D", enabled: editing) { self.chooseDeviceTrack() }
        add("Add Rotation Marker at Playhead", "Multi-Device", "rotate.right", enabled: editing) { self.addRotationMarker() }
        add("Add Duo Fold Keyframe at Playhead", "iPhone Duo", "book.pages", enabled: editing) { self.addFoldMarker() }
        for pose in DuoPose.allCases {
            add("Duo Pose: \(pose.title)", "iPhone Duo", pose.symbol, enabled: editing) {
                self.checkpoint()
                self.style.deviceSize = .duo
                self.style.duoPose = pose
                self.style.duoFoldDeg = pose.defaultFoldDeg
            }
        }
        if hasMultipleDevices {
            for layout in MultiDeviceLayout.allCases {
                add("Layout: \(layout.title)", "Multi-Device", layout.symbol) { self.applyMultiDeviceLayout(layout) }
            }
            add(allDevicesLinked ? "Unlink Device Group" : "Link Device Group", "Multi-Device", allDevicesLinked ? "link.badge.plus" : "link") {
                self.setAllDevicesLinked(!self.allDevicesLinked)
            }
        }
        add("Blur an Area", "Privacy", "eye.slash", enabled: editing) { self.switchMode(to: .edit); self.drawCensor() }
        add("Find Private Info", "Privacy", "hand.raised", enabled: editing && !scanningPrivacy) { self.inspectClip(); self.findPrivateInfo() }
        add("Add Taps by Clicking", "Taps", "hand.tap", enabled: editing) { guard !self.refuseLocked(.taps) else { return }; self.switchMode(to: .edit); self.addingTaps = true }
        add("Find Taps", "Taps", "hand.tap.fill", enabled: canEdit && !detectingTaps) { self.inspectClip(); self.detectTaps() }
        let n = zoomSuggestions.count
        if n > 0 {
            add("Accept \(n) Suggested Zoom\(n == 1 ? "" : "s")", "Suggestions", "sparkles") { self.switchMode(to: .edit); self.acceptAllSuggestions() }
            add("Dismiss Suggested Zooms", "Suggestions", "xmark") { self.dismissAllSuggestions() }
        }
        add("Split at Playhead", "Edit", "scissors", "⌘B", enabled: canEdit || !audio.clips.isEmpty) { self.splitAtPlayhead() }
        add("Edit Motion as Keyframes", "Motion", "point.topleft.down.to.point.bottomright.curvepath", enabled: hasVideo && motion != .static) { self.editMotionAsKeyframes() }
        add("Freeze Frame at Playhead", "Edit", "snowflake", "⇧⌘F", enabled: canEdit) { self.freezeAtPlayhead(seconds: 2) }
        add("Delete Clip at Playhead", "Edit", "trash", "⌘⌫", enabled: canDeleteClip) { self.deleteClipAtPlayhead() }
        add("Add Music…", "Audio", "music.note", enabled: hasVideo) { self.chooseMusic() }
        add("Play or Pause", "Playback", "playpause", "Space", enabled: hasVideo) { self.preview.togglePlay() }
        for mode in AppMode.allCases {
            add("Go to \(mode.title)", "Mode", mode == .style ? "paintpalette" : mode == .edit ? "timeline.selection" : "square.and.arrow.up",
                "⌘\(mode.shortcut.character)", enabled: hasVideo) { self.switchMode(to: mode) }
        }
        for (aspect, label) in [(OutputAspect.landscape, "16:9 Landscape"), (.portrait, "9:16 Vertical"), (.social, "4:5 Feed"),
                                (.square, "1:1 Square"), (.appStore886, "App Store Preview")] {
            add("Format: \(label)", "Format", "aspectratio", enabled: hasVideo && self.aspect != aspect) { self.aspect = aspect }
        }
        for info in motionPresets {
            add("Motion: \(info.title)", "Motion", info.symbol, enabled: hasVideo && motion != info.preset) { self.applyMotion(info.preset) }
        }
        for look in Look.all {
            add("Look: \(look.name)", "Look", "sparkles.rectangle.stack", enabled: hasVideo) { self.apply(look) }
        }
        add("Export…", "Export", "square.and.arrow.up", "⌘E", enabled: hasVideo) { self.switchMode(to: .share) }
        add("Zoom Timeline to Fit", "View", "arrow.left.and.right", "⌘0", enabled: hasVideo) { self.timelineZoom = 1 }
        add(showInspector ? "Hide Inspector" : "Show Inspector", "View", "sidebar.trailing", "⌥⌘I", enabled: hasVideo && mode == .edit) { self.showInspector.toggle() }
        add(undoTitle, "Edit", "arrow.uturn.backward", "⌘Z", enabled: canUndo) { self.undo() }
        add(redoTitle, "Edit", "arrow.uturn.forward", "⇧⌘Z", enabled: canRedo) { self.redo() }
        add(showSafeZones ? "Hide Social Safe Zones" : "Show Social Safe Zones", "View", "rectangle.dashed", "⌘'") { self.showSafeZones.toggle() }
        add("Open Recording…", "File", "folder", "⌘O") { self.chooseVideo() }
        return c
    }
}

/// ⌘K: type to find any action; ↑ ↓ to choose, Return to run, Esc to close.
struct CommandPalette: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var highlighted = 0
    @FocusState private var fieldFocused: Bool

    private var results: [PaletteCommand] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        var all = model.paletteCommands.filter(\.enabled)
        if model.input != nil, NoteSession.unavailable() == nil {
            all.insert(PaletteCommand(title: "Give a Note…", group: "Say what to change, in the Notes tab", symbol: "text.bubble.fill", shortcut: "⇧⌘K") {
                model.openNote()
            }, at: 0)
        }
        guard !words.isEmpty else { return all }
        let scored = all.compactMap { cmd -> (PaletteCommand, Int)? in
            let hay = (cmd.title + " " + cmd.group).lowercased()
            guard words.allSatisfy({ hay.contains($0) }) else { return nil }
            // Titles that start with what you typed come first.
            return (cmd, cmd.title.lowercased().hasPrefix(words[0]) ? 0 : 1)
        }
        return scored.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// What's typed, as a note for Bezelcut: offered once it reads like a sentence (two words or
    /// more), under any actions it also matches, and on its own when it matches none.
    private var note: PaletteCommand? {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard model.input != nil, text.split(separator: " ").count >= 2 else { return nil }
        let busy = model.notes.working
        let aim = model.notes.spot != nil ? "about what you pointed at" : model.selectionInWords == nil ? "at the playhead" : "about the selection"
        return PaletteCommand(title: busy ? "Bezelcut is still on the last note" : "Give this note: “\(text)”",
                              group: busy ? "" : aim,
                              symbol: "text.bubble.fill", shortcut: "⌘↩", enabled: !busy) {
            model.notes.give(text, model: model)
        }
    }

    var body: some View {
        let note = note
        let list = results + (note.map { [$0] } ?? [])
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: note != nil && results.isEmpty ? "text.bubble" : "magnifyingglass").foregroundStyle(.secondary)
                    .frame(width: 18)
                TextField(model.input == nil ? "Search actions" : "Search actions, or tell Bezelcut what to change", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($fieldFocused)
                    .onSubmit { run(list) }
                    // ⌘↩ gives what's typed as a note, whatever is highlighted.
                    .onKeyPress(keys: [.return]) { press in
                        guard press.modifiers.contains(.command), let note, note.enabled else { return .ignored }
                        close()
                        DispatchQueue.main.async { note.run() }
                        return .handled
                    }
                    .onKeyPress(.downArrow) { highlighted = min(highlighted + 1, max(0, list.count - 1)); return .handled }
                    .onKeyPress(.upArrow) { highlighted = max(highlighted - 1, 0); return .handled }
                    .onKeyPress(.escape) { close(); return .handled }
                Text("esc").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            Divider()
            if list.isEmpty {
                Text("No actions match “\(query)”")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { i, cmd in
                                row(cmd, highlighted: i == highlighted)
                                    .id(cmd.id)
                                    .onTapGesture { highlighted = i; run(list) }
                                    // VoiceOver and other assistive presses run it too (a tap gesture alone doesn't).
                                    .accessibilityAction { highlighted = i; run(list) }
                                    .onHover { if $0 { highlighted = i } }
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 360)
                    .onChange(of: highlighted) { _, i in
                        if list.indices.contains(i) { proxy.scrollTo(list[i].id) }
                    }
                }
            }
        }
        .frame(width: 560)
        .floatingGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .materialEdge(RoundedRectangle(cornerRadius: 18, style: .continuous))
        // Not in onAppear: the overlay's field isn't in the window yet then, and the focus is dropped.
        .task { fieldFocused = true }
        .onChange(of: query) { _, _ in highlighted = 0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Search actions")
    }

    private func row(_ cmd: PaletteCommand, highlighted: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: cmd.symbol)
                .frame(width: 20)
                .foregroundStyle(highlighted ? Color.white : Color.secondary)
            Text(cmd.title)
            Text(cmd.group).font(.caption).foregroundStyle(highlighted ? Color.white.opacity(0.75) : Color.secondary)
            Spacer()
            if !cmd.shortcut.isEmpty {
                Text(cmd.shortcut).font(.callout.monospaced())
                    .foregroundStyle(highlighted ? Color.white.opacity(0.85) : Color.secondary)
            }
        }
        .foregroundStyle(highlighted ? Color.white : Color.primary)
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 8).fill(highlighted ? Color.accentColor : .clear))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func run(_ list: [PaletteCommand]) {
        guard list.indices.contains(highlighted) else { return }
        let cmd = list[highlighted]
        guard cmd.enabled else { return }
        close()
        DispatchQueue.main.async { cmd.run() }
    }

    private func close() {
        query = ""
        model.showCommands = false
    }
}

