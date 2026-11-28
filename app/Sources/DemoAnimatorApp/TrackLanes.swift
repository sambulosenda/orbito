import AnimatorKit
import SwiftUI

/// A timeline row that can be switched off (left out of the preview and the export) or locked
/// against edits on the timeline, as Matte's tracks can. Extra device tracks have their own
/// switch (`DeviceTrack.hidden`) and lock (`AppModel.lockedDeviceTracks`).
enum TrackLane: String, Codable, CaseIterable, Sendable {
    case titles, captions, camera, device, rotation, blur, video, taps, music, voice, effects

    /// Whether the row has an off switch. Blurs don't: one switched off would export what it
    /// hides. The video is the scene itself.
    var canSwitchOff: Bool { self != .blur && self != .video }

    /// The row's name, for messages.
    var title: String {
        switch self {
        case .titles: return "Titles"
        case .captions: return "Captions"
        case .camera: return "Camera"
        case .device: return "Device"
        case .rotation: return "Rotation"
        case .blur: return "Blur"
        case .video: return "Video"
        case .taps: return "Taps"
        case .music: return "Music"
        case .voice: return "Voice"
        case .effects: return "Sound Effects"
        }
    }

    init(_ kind: EventKind) {
        switch kind {
        case .title: self = .titles
        case .caption: self = .captions
        case .camera: self = .camera
        case .device: self = .device
        case .rotation: self = .rotation
        case .blur: self = .blur
        }
    }

    init(_ lane: AudioLane) {
        switch lane {
        case .music: self = .music
        case .voice: self = .voice
        case .effects: self = .effects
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
                case .rotation: return lane != .rotation
                case .censor: return lane != .blur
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

    func isLocked(deviceTrack id: UUID) -> Bool { lockedDeviceTracks.contains(id) }

    /// The row a selected item sits in (nil for a device track, which has its own lock).
    func lane(of s: Selection) -> TrackLane? {
        switch s {
        case .title: return .titles
        case .caption: return .captions
        case .shot(let id): return shots.first { $0.id == id }.map { $0.isDevice ? .device : .camera }
        case .censor: return .blur
        case .audio(let id): return audio.clips.first { $0.id == id }.map { TrackLane($0.lane) }
        case .music: return .music
        case .tap: return .taps
        case .rotation: return .rotation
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
            if case .deviceTrack(id) = selection { select(nil) }
        } else {
            lockedDeviceTracks.remove(id)
        }
    }

    // What the preview and the export get: everything except what's switched off.

    var liveTitles: [Title] { offLanes.contains(.titles) ? [] : titles }

    var liveShots: [CameraShot] {
        offLanes.isDisjoint(with: [.camera, .device]) ? shots
            : shots.filter { !offLanes.contains($0.isDevice ? .device : .camera) }
    }

    var liveRotations: [DeviceRotation] { offLanes.contains(.rotation) ? [] : rotationMarkers }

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
        preview.setCameraShots(liveShots)
        preview.setPrimaryRotations(liveRotations)
        preview.setAudio(liveAudio)
    }
}
