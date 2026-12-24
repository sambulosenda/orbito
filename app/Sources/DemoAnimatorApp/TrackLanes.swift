import AnimatorKit
import SwiftUI

extension TrackLane {
    init(_ kind: EventKind) {
        switch kind {
        case .title, .callout: self = .titles
        case .caption: self = .captions
        case .camera: self = .camera
        case .device: self = .device
        case .rotation, .fold: self = .rotation
        case .hand, .typing: self = .hand
        case .blur: self = .blur
        }
    }
}

extension AppModel {
    /// Off: left out of the preview and the export. Captions and taps keep their own switches
    /// (Captions in the inspector, Hide Taps in the look), so there's one setting for each.
    func isOff(_ lane: TrackLane) -> Bool {
        switch lane {
        case .captions: return !captions.enabled
        case .taps: return style.hideIndicators
        default: return offLanes.contains(lane)
        }
    }

    /// Switches a row on or off, as one undo step.
    func setOff(_ lane: TrackLane, _ off: Bool) {
        guard lane.canSwitchOff, isOff(lane) != off else { return }
        checkpoint()
        switch lane {
        case .captions: captions.enabled = !off
        case .taps: style.hideIndicators = off
        default: if off { offLanes.insert(lane) } else { offLanes.remove(lane) }
        }
    }

    func isLocked(_ lane: TrackLane) -> Bool { lockedLanes.contains(lane) }

    /// Locks or unlocks a row. A lock is how the timeline behaves, not part of the video: no undo
    /// step. What's selected in a row being locked is let go, so nothing locked stays editable.
    func setLocked(_ lane: TrackLane, _ locked: Bool) {
        if locked {
            lockedLanes.insert(lane)
            let keep = allSelected.filter { s in
                switch s {
                case .title: return lane != .titles
                case .caption: return lane != .captions
                case .shot(let id): return lane != (shots.first { $0.id == id }?.isDevice == true ? .device : .camera)
                case .rotation, .fold: return lane != .rotation
                case .cover: return lane != .cover
                case .censor: return lane != .blur
                case .hand, .typing: return lane != .hand
                case .audio(let id): return lane != audio.clips.first { $0.id == id }.map { TrackLane($0.lane) }
                default: return true
                }
            }
            if keep.count != allSelected.count { setSelection(keep) }
            if lane == .video { selectedClip = nil }
        } else {
            lockedLanes.remove(lane)
        }
    }

    /// A clip is locked with its row (the lock beside the row's name).
    func isLocked(deviceTrack id: UUID) -> Bool {
        lockedDeviceTracks.contains(id) || extraTracks.first { $0.id == id }.map { lockedDeviceTracks.contains($0.row) } ?? false
    }

    /// The row a selected item sits in (nil for a device track, which has its own lock).
    func lane(of s: Selection) -> TrackLane? {
        switch s {
        case .title, .callout: return .titles
        case .caption: return .captions
        case .shot(let id): return shots.first { $0.id == id }.map { $0.isDevice ? .device : .camera }
        case .censor: return .blur
        case .hand, .typing: return .hand
        case .audio(let id): return audio.clips.first { $0.id == id }.map { TrackLane($0.lane) }
        case .music: return .music
        case .tap: return .taps
        case .rotation, .fold: return .rotation
        case .cover: return .cover
        case .deviceTrack, .card: return nil
        }
    }

    /// Whether `s` is in a locked row (or is a locked device track). Such an item can't be
    /// selected from anywhere, so the canvas and the inspector can't change it either.
    func isLocked(selection s: Selection) -> Bool {
        if case .deviceTrack(let id) = s { return isLocked(deviceTrack: id) }
        return lane(of: s).map { isLocked($0) } ?? false
    }

    /// Turns away a change to a locked row, saying why. True: turned away.
    @discardableResult
    func refuseLocked(_ lane: TrackLane) -> Bool {
        guard isLocked(lane) else { return false }
        notify("\(lane.title) is locked. Unlock it beside its name on the timeline to change it.")
        return true
    }

    func setLocked(deviceTrack id: UUID, _ locked: Bool) {
        if locked {
            lockedDeviceTracks.insert(id)
            if case .deviceTrack(let s) = selection, isLocked(deviceTrack: s) { select(nil) }
        } else {
            lockedDeviceTracks.remove(id)
        }
    }

    // What the preview and the export get: everything except what's switched off.

    var liveTitles: [Title] { offLanes.contains(.titles) ? [] : titles }

    /// Callouts are words on screen: they go with the titles' row.
    var liveCallouts: [Callout] { offLanes.contains(.titles) ? [] : callouts }

    var liveShots: [CameraShot] {
        offLanes.isDisjoint(with: [.camera, .device]) ? shots
            : shots.filter { !offLanes.contains($0.isDevice ? .device : .camera) }
    }

    var liveRotations: [DeviceRotation] { offLanes.contains(.rotation) ? [] : rotationMarkers }
    var liveFolds: [DeviceFold] { offLanes.contains(.rotation) ? [] : foldMarkers }
    /// A foldable's cover recording; switched off, the cover is as it is with none.
    var liveOuter: URL? { offLanes.contains(.cover) ? nil : outerVideo }

    var liveAudio: AudioSettings {
        guard !offLanes.isDisjoint(with: [.music, .voice, .effects]) else { return audio }
        var a = audio
        a.clips.removeAll { offLanes.contains(TrackLane($0.lane)) }
        if offLanes.contains(.music) { a.music = nil }
        return a
    }

    /// Sends what switching rows on or off changed to the preview.
    func pushLanes() {
        preview.setTitles(liveTitles, cards: cards)
        preview.setCallouts(liveCallouts)
        preview.setCameraShots(liveShots)
        preview.setPrimaryRotations(liveRotations)
        preview.setPrimaryFolds(liveFolds)
        preview.setOuterVideo(liveOuter, offset: outerVideoOffset)
        preview.setAudio(liveAudio)
    }
}
