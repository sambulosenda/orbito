import AnimatorKit
import AppKit

/// A copied timeline item (⌘C / ⌘V).
enum TimelineItem {
    case title(Title)
    case shot(CameraShot)
    case censor(Censor)
    case audio(AudioClip)
    case caption(CaptionCue)
}

/// Selecting several timeline items, copying, pasting and duplicating them, and the short
/// messages the timeline shows when something can't be done.
extension AppModel {
    /// Everything selected: the main selection first, then the rest of the group.
    var allSelected: [Selection] {
        var out: [Selection] = []
        for s in [selection].compactMap({ $0 }) + alsoSelected where !out.contains(s) { out.append(s) }
        return out
    }

    func isSelected(_ s: Selection) -> Bool { selection == s || alsoSelected.contains(s) }

    /// Shift- or ⌘-click: adds `s` to the selection, or takes it out if it's already in.
    func toggleInSelection(_ s: Selection) {
        var group = allSelected
        if let i = group.firstIndex(of: s) { group.remove(at: i) } else { group.append(s) }
        setSelection(group)
    }

    /// Selects `group`, the last one as the main selection (the one the inspector shows).
    func setSelection(_ group: [Selection]) {
        let group = group.filter { !isLocked(selection: $0) } // nothing locked (see `selection`)
        extendingSelection = true
        selection = group.last
        alsoSelected = Array(group.dropLast())
        extendingSelection = false
    }

    /// Every title, move, blur and audio clip on the timeline.
    func selectAllTimelineItems() {
        // Nothing in a locked row: it isn't to be changed.
        let unlockedShots = shots.filter { !isLocked($0.isDevice ? .device : .camera) }
        setSelection((isLocked(.titles) ? [] : titles.map { .title($0.id) } + callouts.map { .callout($0.id) })
            + unlockedShots.map { .shot($0.id) }
            + (isLocked(.blur) ? [] : censors.map { .censor($0.id) })
            + (isLocked(.captions) ? [] : captions.cues.map { .caption($0.id) })
            + audio.clips.filter { !isLocked(TrackLane($0.lane)) }.map { .audio($0.id) })
    }

    /// True when ⌘C, ⌘X, ⌘D and ⌫ act on timeline items.
    var hasTimelineSelection: Bool { !selectedItems.isEmpty }

    private var selectedItems: [TimelineItem] {
        allSelected.compactMap { s -> TimelineItem? in
            switch s {
            case .title(let id): return titles.first { $0.id == id }.map(TimelineItem.title)
            case .shot(let id): return shots.first { $0.id == id }.map(TimelineItem.shot)
            case .censor(let id): return censors.first { $0.id == id }.map(TimelineItem.censor)
            case .audio(let id): return audio.clips.first { $0.id == id }.map(TimelineItem.audio)
            case .caption(let id): return captions.cues.first { $0.id == id }.map(TimelineItem.caption)
            case .tap, .music, .deviceTrack, .rotation, .fold, .cover, .card, .callout, .hand, .typing: return nil
            }
        }
    }

    /// Start and end of an item in output seconds (from the trim start).
    private func span(_ item: TimelineItem) -> (Double, Double) {
        switch item {
        case .title(let t): return (t.start, t.start + t.duration)
        case .shot(let s): return (s.start, s.start + s.duration)
        case .audio(let c): return (c.start, c.start + length(of: c))
        case .caption(let c): return (c.start - preview.trimStart, c.end - preview.trimStart)
        case .censor(let c):
            let a = (editedTime(ofSource: c.start) ?? c.start) - preview.trimStart
            let b = (editedTime(ofSource: c.end) ?? c.end) - preview.trimStart
            return (a, b)
        }
    }

    func copyTimelineSelection() {
        let items = selectedItems
        guard !items.isEmpty else { NSSound.beep(); return }
        timelineClipboard = items
        notify(items.count == 1 ? "Copied. Move the playhead and press ⌘V to paste." : "Copied \(items.count) items. ⌘V pastes them at the playhead.")
    }

    func cutTimelineSelection() {
        let items = selectedItems
        guard !items.isEmpty else { NSSound.beep(); return }
        timelineClipboard = items
        deleteAllSelected()
    }

    var canPasteTimeline: Bool { !timelineClipboard.isEmpty && input != nil }

    /// Pastes the copied items with the earliest at the playhead, keeping their spacing.
    func pasteTimeline() {
        guard canPasteTimeline else { NSSound.beep(); return }
        place(timelineClipboard, at: max(0, preview.time - preview.trimStart))
    }

    /// Copies of the selected items, right after the last of them.
    func duplicateTimelineSelection() {
        let items = selectedItems
        guard !items.isEmpty else { NSSound.beep(); return }
        place(items, at: items.map { span($0).1 }.max() ?? 0)
    }

    /// Adds fresh copies of `items`, the earliest starting at `at` (output seconds); selects them.
    private func place(_ items: [TimelineItem], at: Double) {
        // Nothing lands in a locked row: those are left out, and the first is named.
        func lane(_ item: TimelineItem) -> TrackLane {
            switch item {
            case .title: return .titles
            case .shot(let s): return s.isDevice ? .device : .camera
            case .censor: return .blur
            case .audio(let c): return TrackLane(c.lane)
            case .caption: return .captions
            }
        }
        if let locked = items.map(lane).first(where: { isLocked($0) }) { refuseLocked(locked) }
        let items = items.filter { !isLocked(lane($0)) }
        guard !items.isEmpty else { return }
        let first = items.map { span($0).0 }.min() ?? 0
        let room = outputLength
        checkpoint()
        var added: [Selection] = []
        for item in items {
            let (a, b) = span(item)
            let start = at + (a - first)
            guard start < room - 0.1 else { continue }
            switch item {
            case .title(var t):
                t.id = UUID(); t.start = start
                titles.append(t); added.append(.title(t.id))
            case .shot(var s):
                s.id = UUID(); s.start = start
                shots.append(s); added.append(.shot(s.id))
            case .audio(var c):
                c.id = UUID(); c.start = start
                audio.clips.append(c); added.append(.audio(c.id))
            case .caption(var c):
                let shift = (preview.trimStart + start) - c.start
                c.id = UUID()
                c.start += shift
                c.end += shift
                c.words = c.words.map { CaptionWord(text: $0.text, start: $0.start + shift, end: $0.end + shift) }
                captions.cues.append(c)
                captions.cues.sort { $0.start < $1.start }
                added.append(.caption(c.id))
            case .censor(var c):
                c.id = UUID()
                if c.wholeVideo {
                    // Nudge slightly so a copied whole-video blur is visible next to the original.
                    c.rect[0] = min(max(0, c.rect[0] + 0.04), max(0, 1 - c.rect[2]))
                    c.rect[1] = min(max(0, c.rect[1] + 0.04), max(0, 1 - c.rect[3]))
                } else {
                    let t0 = preview.trimStart
                    c.start = edits?.sourceTime(at: t0 + start) ?? t0 + start
                    c.end = edits?.sourceTime(at: t0 + start + (b - a)) ?? t0 + start + (b - a)
                    guard c.end - c.start > 0.1 else { continue }
                }
                censors.append(c); added.append(.censor(c.id))
            }
        }
        if added.isEmpty { notify("No room after the end of the video. Move the playhead earlier."); return }
        if added.count < items.count { notify("Some items didn't fit before the end of the video.") }
        setSelection(added)
    }

    /// Deletes the selected keyframe (if one is chosen on a single move) or every selected item as one undo step.
    func deleteAllSelected() {
        let group = allSelected
        if group.count == 1, case .shot(let id) = group[0], let key = selectedKeyframe,
           let i = shots.firstIndex(where: { $0.id == id }), shots[i].kind == .keyframes {
            guard shots[i].keys.count > 2 else {
                notify("A move needs at least 2 keyframes. Deselect the keyframe or right-click the bar to delete the move.")
                return
            }
            checkpoint()
            shots[i].removeKey(key)
            selectedKeyframe = nil
            return
        }
        guard group.count > 1 else { deleteSelection(); return }
        checkpoint()
        var tapIndices: [Int] = []
        for s in group {
            switch s {
            case .title(let id): titles.removeAll { $0.id == id }
            case .shot(let id): shots.removeAll { $0.id == id }
            case .censor(let id): censors.removeAll { $0.id == id }
            case .hand(let id): hands.removeAll { $0.id == id }
            case .typing(let id): setTyping(typing.filter { $0.id != id })
            case .audio(let id): audio.clips.removeAll { $0.id == id }
            case .tap(let t): if let i = tapIndex(atEdited: t) { tapIndices.append(i) }
            case .music: audio.music = nil
            case .deviceTrack(let id):
                extraTracks.removeAll { $0.id == id }
                shots.removeAll { $0.moves(track: id) }
            case .rotation(let id): rotationMarkers.removeAll { $0.id == id }
            case .fold(let id): foldMarkers.removeAll { $0.id == id }
            case .cover:
                outerVideo = nil
                outerVideoOffset = 0
            case .caption(let id): captions.cues.removeAll { $0.id == id }
            case .card(let kind): if kind == .intro { cards.intro = false } else { cards.outro = false }
            case .callout(let id): callouts.removeAll { $0.id == id }
            }
        }
        if !tapIndices.isEmpty {
            removeTaps(at: tapIndices, step: false)
        }
        if group.contains(where: { if case .deviceTrack = $0 { true } else { false } }) {
            resetPrimaryIfAlone()
            updateSummary()
        }
        setSelection([])
    }

    /// Shows `message` over the timeline for a few seconds.
    func notify(_ message: String) {
        timelineNotice = message
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.timelineNotice = nil
        }
    }
}
