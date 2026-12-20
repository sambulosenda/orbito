@testable import AnimatorKit
import XCTest

/// Slipping a clip and rolling a cut (EditList).
final class EditingTests: XCTestCase {
    /// Three clips of a 20 s recording: 2–6, 8–12 and 15–18 (the rest cut out).
    private func edits() -> EditList {
        var e = EditList(duration: 20)
        e.segments = [EditSegment(sourceStart: 2, sourceEnd: 6), EditSegment(sourceStart: 8, sourceEnd: 12),
                      EditSegment(sourceStart: 15, sourceEnd: 18)]
        return e
    }

    func testASlipShowsAnotherMomentInTheSamePlace() {
        var e = edits()
        let before = (e.starts, e.duration)
        XCTAssertTrue(e.slip(segment: 1, by: 1.5, recordingLength: 20))
        XCTAssertEqual(e.segments[1].sourceStart, 9.5, accuracy: 1e-9)
        XCTAssertEqual(e.segments[1].sourceEnd, 13.5, accuracy: 1e-9)
        XCTAssertEqual(e.starts, before.0)
        XCTAssertEqual(e.duration, before.1, accuracy: 1e-9)
    }

    /// Only into footage no other clip shows: as far as that goes, and no further.
    func testASlipStopsAtFootageAnotherClipShows() {
        var e = edits()
        XCTAssertTrue(e.slip(segment: 1, by: 10, recordingLength: 20))
        XCTAssertEqual(e.segments[1].sourceEnd, 15, accuracy: 1e-6)
        XCTAssertTrue(e.slip(segment: 0, by: -5, recordingLength: 20))
        XCTAssertEqual(e.segments[0].sourceStart, 0, accuracy: 1e-6)
        XCTAssertFalse(e.slip(segment: 0, by: -1, recordingLength: 20))
        var held = edits()
        held.segments.append(EditSegment(sourceStart: 18, sourceEnd: 18, freeze: true, hold: 2))
        XCTAssertFalse(held.slip(segment: 3, by: 1, recordingLength: 20))
    }

    func testARollMovesTheCutAndNothingAfterIt() {
        var e = edits()
        let third = e.starts[2], length = e.duration
        XCTAssertTrue(e.roll(cut: 0, by: 1, recordingLength: 20))
        XCTAssertEqual(e.segments[0].sourceEnd, 7, accuracy: 1e-9)
        XCTAssertEqual(e.segments[1].sourceStart, 9, accuracy: 1e-9)
        XCTAssertEqual(e.starts[1], 5, accuracy: 1e-9)
        XCTAssertEqual(e.starts[2], third, accuracy: 1e-9)
        XCTAssertEqual(e.duration, length, accuracy: 1e-9)
    }

    /// As far as the footage between the clips, and the shorter clip, allow.
    func testARollStopsWhereAClipWouldRunOut() {
        var e = edits()
        // Later, until the second clip is down to its last 0.1 s (its footage moves on as the
        // first's grows, so they never meet).
        XCTAssertTrue(e.roll(cut: 0, by: 10, recordingLength: 20))
        XCTAssertEqual(e.segments[0].sourceEnd, 9.9, accuracy: 1e-6)
        XCTAssertEqual(e.segments[1].sourceStart, 11.9, accuracy: 1e-6)
        // Back, the second clip grows into the cut-out 6–8 only as far as the first clip's end.
        var f = edits()
        XCTAssertTrue(f.roll(cut: 0, by: -10, recordingLength: 20))
        XCTAssertEqual(f.segments[0].sourceEnd, 2.1, accuracy: 1e-6)
        XCTAssertEqual(f.segments[1].sourceStart, 4.1, accuracy: 1e-6)
    }

    /// A clip shorter than 0.1 s elsewhere (the first pass can leave one) doesn't stop the others.
    func testAVeryShortClipElsewhereDoesntStopAnEdit() {
        var e = edits()
        e.segments.insert(EditSegment(sourceStart: 0, sourceEnd: 0.07), at: 0)
        XCTAssertTrue(e.roll(cut: 1, by: 0.5, recordingLength: 20))
        XCTAssertTrue(e.slip(segment: 2, by: 0.5, recordingLength: 20))
        XCTAssertEqual(e.segments[0].sourceEnd, 0.07, accuracy: 1e-9)
    }

    /// At different speeds each side moves by its own recording seconds.
    func testARollKeepsTheLengthAcrossSpeeds() {
        var e = edits()
        e.segments[1].speed = 2
        let length = e.duration
        XCTAssertTrue(e.roll(cut: 0, by: 0.5, recordingLength: 20))
        XCTAssertEqual(e.segments[0].sourceEnd, 6.5, accuracy: 1e-9)
        XCTAssertEqual(e.segments[1].sourceStart, 9, accuracy: 1e-9)
        XCTAssertEqual(e.duration, length, accuracy: 1e-9)
    }
}

final class RippleTests: XCTestCase {
    /// A video that plays its first 1.5 s again at the end (to loop): freezing a frame in that
    /// last clip keeps what's after the freeze at the end, not back at the start where the same
    /// recording moment first plays.
    func testAFreezeInARepeatedStretchKeepsTimesAtTheirOwnPlay() {
        var old = EditList(duration: 10)
        old.segments = [EditSegment(sourceStart: 0, sourceEnd: 8), EditSegment(sourceStart: 0, sourceEnd: 1.5)]
        var new = old
        new.freeze(at: 9.0, seconds: 1)
        // The end of the video (9.5) is in the split-off half of the last clip.
        XCTAssertEqual(old.moved(9.4, to: new), 10.4, accuracy: 1e-6, "after the freeze, still at the end")
        XCTAssertEqual(old.moved(8.5, to: new), 8.5, accuracy: 1e-6, "before the freeze, where it was")
        XCTAssertEqual(old.moved(1.0, to: new), 1.0, accuracy: 1e-6, "the first play stays")
        // The video's very end (the director's whole-video move ends there) stays the end.
        XCTAssertEqual(old.moved(9.5, to: new), 10.5, accuracy: 1e-6, "the end, still the end")
    }

    /// A board that ends on its opening footage frames that last shot where it plays.
    func testALaterUseOfFootageIsFoundAfterTheShotBefore() {
        var e = EditList(duration: 10)
        e.segments = [EditSegment(sourceStart: 0, sourceEnd: 8), EditSegment(sourceStart: 0, sourceEnd: 1.5)]
        XCTAssertEqual(e.editedTime(ofSource: 0.4, from: 6) ?? -1, 8.4, accuracy: 1e-6)
        XCTAssertEqual(e.editedTime(ofSource: 0.4, from: 0) ?? -1, 0.4, accuracy: 1e-6)
        XCTAssertEqual(e.editedTime(ofSource: 5, from: 9) ?? -1, 5, accuracy: 1e-6, "no later play: its first")
        XCTAssertNil(e.editedTime(ofSource: 9, from: 0), "not in the video")
    }
}

final class FreezeAtTheEndTests: XCTestCase {
    /// A freeze on the recording's very last moment (the playhead at the end) exports: its one
    /// frame comes from inside the recording, not past its end.
    func testAFreezeOnTheLastFrameExports() async throws {
        let folder = try scratchFolder(self)
        let clip = folder.appendingPathComponent("clip.mp4")
        try await writeVideo(width: 600, height: 1300, seconds: 1, to: clip)
        var edits = EditList(duration: 1)
        edits.freeze(at: 1.0, seconds: 0.5)
        XCTAssertEqual(edits.segments.last?.freeze, true)
        var options = ExportOptions()
        options.preset = .hd1080
        options.motion = .static
        options.edits = edits
        let out = folder.appendingPathComponent("frozen.mp4")
        let stats = try await Exporter().export(input: clip, output: out, options: options)
        XCTAssertGreaterThan(stats.frames, 40)
    }
}

final class RippledMoveTests: XCTestCase {
    /// A freeze near the end of a whole-video move: the framings before it stay where they were,
    /// those after it move on by the freeze, none stretch.
    func testAMovesKeyframesFollowTheirFootage() {
        var old = EditList(duration: 12.5)
        old.segments = [EditSegment(sourceStart: 0, sourceEnd: 10), EditSegment(sourceStart: 0, sourceEnd: 2.5)]
        var new = old
        new.freeze(at: 11.9, seconds: 1)
        var move = CameraShot(kind: .keyframes, start: 0, duration: 12.5)
        move.keys = [0, 9.85, 10.0, 12.0, 12.5].map { CameraKeyframe(at: $0 / 12.5) }
        let after = move.rippled { old.moved($0, to: new) }
        XCTAssertEqual(after.duration, 13.5, accuracy: 1e-6)
        let times = after.keys.map { $0.at * after.duration }
        XCTAssertEqual(times[1], 9.85, accuracy: 1e-6, "before the freeze: where it was")
        XCTAssertEqual(times[2], 10.0, accuracy: 1e-6, "the cut into the last clip: still on it")
        XCTAssertEqual(times[3], 13.0, accuracy: 1e-6, "after the freeze: a second on")
        XCTAssertEqual(times[4], 13.5, accuracy: 1e-6)
    }
}

final class PerValueKeyframeTests: XCTestCase {
    private func move() -> CameraShot {
        var m = CameraShot(kind: .keyframes, start: 2, duration: 4)
        var a = CameraKeyframe(at: 0), b = CameraKeyframe(at: 1)
        a.easing = .linear; b.easing = .linear
        b.yaw = 40; b.zoom = 2
        m.keys = [a, b]
        return m
    }

    /// Keying one value part way leaves the others travelling straight past the new keyframe.
    func testSettingOneValueKeysOnlyThatValue() {
        var m = move()
        let i = m.set(.zoom, to: 3, at: 0.5, snap: 0.01)
        XCTAssertEqual(m.keys.count, 3)
        XCTAssertEqual(m.keys[i].keyed, CameraChannel.zoom.bit)
        XCTAssertTrue(m.isKeyed(.zoom, at: 0.5, snap: 0.01))
        XCTAssertFalse(m.isKeyed(.yaw, at: 0.5, snap: 0.01))
        XCTAssertEqual(m.framing(at: 0.5).zoom, 3, accuracy: 1e-3)
        XCTAssertEqual(m.framing(at: 0.5).yaw, 20, accuracy: 1e-3, "yaw is still half way")
        XCTAssertEqual(m.framing(at: 0.25).yaw, 10, accuracy: 1e-3)
        XCTAssertEqual(m.keys[i].yaw, 20, accuracy: 1e-3, "the keyframe holds what yaw passes through as")
    }

    /// Unkeying the value gives the move back; Key All makes the keyframe a whole pose.
    func testUnkeyAndKeyAll() {
        var m = move()
        m.set(.zoom, to: 3, at: 0.5, snap: 0.01)
        var whole = m
        let i = whole.keyAll(at: 0.5, snap: 0.01)
        XCTAssertTrue(whole.keys[i].isWhole)
        XCTAssertEqual(whole.framing(at: 0.5).yaw, 20, accuracy: 1e-3)
        XCTAssertEqual(whole.framing(at: 0.5).zoom, 3, accuracy: 1e-3)
        XCTAssertTrue(m.unkey(.zoom, at: 0.5, snap: 0.01))
        XCTAssertEqual(m.keys.count, 2, "a keyframe that sets nothing goes")
        XCTAssertEqual(m.framing(at: 0.5).zoom, sqrt(2), accuracy: 1e-3)
        XCTAssertFalse(m.unkey(.zoom, at: 0.5, snap: 0.01))
    }

    /// Dragging one group's keyframe in its lane: those values split off and move; the rest of
    /// the keyframe stays; dropped on another keyframe they join it.
    func testAGroupOfValuesMovesOnItsOwn() {
        var m = move()
        _ = m.keyframe(at: 0.5, snap: 0)
        let mid = m.keys.first { $0.at == 0.5 }!.id
        let rotation = CameraChannel.yaw.bit | CameraChannel.pitch.bit | CameraChannel.roll.bit
        let split = m.moveChannels(rotation, ofKey: mid, to: 0.75)
        XCTAssertNotEqual(split, mid)
        XCTAssertEqual(m.keys.count, 4)
        XCTAssertEqual(m.keys.first { $0.id == split }!.keyed, rotation)
        XCTAssertEqual(m.keys.first { $0.id == mid }!.keyed, CameraChannel.all & ~rotation)
        XCTAssertEqual(m.framing(at: 0.75).yaw, 20, accuracy: 1e-3, "yaw's half-way value now lands at 0.75")
        XCTAssertEqual(m.framing(at: 0.5).zoom, sqrt(2), accuracy: 1e-3, "zoom's keyframe stayed")
        // Moving it again moves the same keyframe; back on the first one's time, they rejoin.
        XCTAssertEqual(m.moveChannels(rotation, ofKey: split, to: 0.5), split)
        XCTAssertEqual(m.mergeKey(split, snap: 0.01), mid)
        XCTAssertEqual(m.keys.count, 3)
        XCTAssertTrue(m.keys.first { $0.id == mid }!.isWhole)
    }

    /// Clearing a group from a keyframe keeps what nothing else sets, and deleting a keyframe
    /// hands a value only it set to its neighbour.
    func testClearingAndDeletingKeepValuesSet() {
        var m = move()
        let i = m.set(.blur, to: 0.5, at: 0.5, snap: 0.01)
        let id = m.keys[i].id
        XCTAssertTrue(m.clear(CameraChannel.blur.bit, ofKey: id), "the ends still set blur")
        XCTAssertEqual(m.keys.count, 2)
        var one = move()
        one.keys[0].keyed &= ~CameraChannel.yaw.bit
        XCTAssertFalse(one.clear(CameraChannel.yaw.bit, ofKey: one.keys[1].id), "the only keyframe setting yaw")
        var three = move()
        _ = three.keyframe(at: 0.5, snap: 0)
        three.keys[0].keyed &= ~CameraChannel.yaw.bit
        three.keys[2].keyed &= ~CameraChannel.yaw.bit
        three.settle()
        three.removeKey(three.keys[1].id)
        XCTAssertEqual(three.framing(at: 0.3).yaw, 40, accuracy: 1e-3, "yaw stays where its last keyframe had it")
    }

    func testTheWayOutRoundTrips() throws {
        var m = move()
        m.blendOut = 1.5
        XCTAssertEqual(try JSONDecoder().decode(CameraShot.self, from: JSONEncoder().encode(m)).blendOut, 1.5)
        XCTAssertEqual(m.move.blendOut, 1.5)
    }

    /// A project saved before keyframes could set single values reads as whole poses, and the
    /// new field round-trips.
    func testKeyedRoundTrips() throws {
        var m = move()
        m.set(.roll, to: 5, at: 0.3, snap: 0.01)
        let back = try JSONDecoder().decode(CameraShot.self, from: JSONEncoder().encode(m))
        XCTAssertEqual(back, m)
        let old = #"{"at":0.5,"yaw":3}"#.data(using: .utf8)!
        XCTAssertTrue(try JSONDecoder().decode(CameraKeyframe.self, from: old).isWhole)
    }
}
