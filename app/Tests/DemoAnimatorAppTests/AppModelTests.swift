import AnimatorKit
@testable import DemoAnimatorApp
import XCTest

@MainActor
final class AppModelTests: XCTestCase {

    private func makeModel() -> AppModel {
        let model = AppModel()
        model.startUndo()
        return model
    }

    private func makeTitle(_ text: String, start: Double = 0, duration: Double = 2) -> Title {
        var t = Title()
        t.text = text
        t.start = start
        t.duration = duration
        return t
    }

    // MARK: - Undo, Redo & Agent Isolation

    func testUndoRedoRestoresStateAndIncrementsRevision() {
        let model = makeModel()
        let initialRev = model.revision
        let initialScale = model.style.deviceScale

        model.style.deviceScale = 1.15
        model.checkpoint()

        XCTAssertTrue(model.canUndo)
        XCTAssertGreaterThan(model.revision, initialRev)
        XCTAssertEqual(model.style.deviceScale, 1.15, accuracy: 0.001)

        let revAfterEdit = model.revision
        model.undo()
        XCTAssertEqual(model.style.deviceScale, initialScale, accuracy: 0.001)
        XCTAssertGreaterThan(model.revision, revAfterEdit)
        XCTAssertTrue(model.canRedo)

        model.redo()
        XCTAssertEqual(model.style.deviceScale, 1.15, accuracy: 0.001)
    }

    func testAgentStepCoalescesGroupsAndRefusesUndoingUserEdits() async throws {
        let model = makeModel()

        // Two calls in the same group collapse into a single undoable step.
        let changed1 = try await model.agentStep("Set Scale", agent: "Claude", group: "Style Pass") {
            model.style.deviceScale = 1.1
        }
        let changed2 = try await model.agentStep("Set Reflection", agent: "Claude", group: "Style Pass") {
            model.style.reflection = 0.6
        }
        XCTAssertTrue(changed1)
        XCTAssertTrue(changed2)
        XCTAssertEqual(model.undoTitle, "Undo Claude: Style Pass")

        // Agent can undo its own step.
        let undone = try model.agentUndo()
        XCTAssertEqual(undone, "Undo Claude: Style Pass")
        XCTAssertEqual(model.style.reflection, AppModel.startingStyle.reflection, accuracy: 0.001)

        // Agent can redo its own step.
        let redone = try model.agentRedo()
        XCTAssertEqual(redone, "Redo Claude: Style Pass")
        XCTAssertEqual(model.style.reflection, 0.6, accuracy: 0.001)

        // Once the user makes an edit, agentUndo refuses instead of reverting the user's change.
        model.style.shadowOpacity = 0.95
        model.checkpoint()
        XCTAssertThrowsError(try model.agentUndo()) { error in
            guard case AppModel.AgentStepError.userEditedSince = error else {
                return XCTFail("Expected userEditedSince, got \(error)")
            }
        }
        XCTAssertEqual(model.style.shadowOpacity, 0.95, accuracy: 0.001)
    }

    func testSealAgentGroupStartsNewUndoStep() async throws {
        let model = makeModel()
        _ = try await model.agentStep("Step 1", agent: "Claude", group: "Notes") {
            model.style.deviceScale = 1.05
        }
        model.sealAgentGroup()
        _ = try await model.agentStep("Step 2", agent: "Claude", group: "Notes") {
            model.style.reflection = 0.5
        }

        _ = try model.agentUndo()
        XCTAssertEqual(model.style.reflection, AppModel.startingStyle.reflection, accuracy: 0.001)
        XCTAssertEqual(model.style.deviceScale, 1.05, accuracy: 0.001, "Sealed group keeps earlier step intact")
    }

    func testAgentStepNoOpCreatesNoHistoryEntry() async throws {
        let model = makeModel()
        let rev = model.revision
        let changed = try await model.agentStep("No-op", agent: "Claude") {}
        XCTAssertFalse(changed)
        XCTAssertFalse(model.canUndo)
        XCTAssertEqual(model.revision, rev)
    }

    func testAgentStepRollsBackCleanlyOnFailure() async {
        let model = makeModel()
        let beforeTitleCount = model.titles.count
        let beforeScale = model.style.deviceScale
        struct Boom: Error {}

        do {
            _ = try await model.agentStep("Partial Edit", agent: "Claude") {
                model.style.deviceScale = 1.4
                model.titles.append(self.makeTitle("Half-applied"))
                throw Boom()
            }
            XCTFail("Expected agentStep to rethrow")
        } catch is Boom {
            // Expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertEqual(model.titles.count, beforeTitleCount)
        XCTAssertEqual(model.style.deviceScale, beforeScale, accuracy: 0.001)
        XCTAssertFalse(model.canUndo)
    }

    func testUserStepsSinceAgentMarkTracksUserEditsOnly() async throws {
        let model = makeModel()
        _ = try await model.agentStep("Add Title", agent: "Claude") {
            model.titles.append(self.makeTitle("Intro"))
        }
        let mark = model.agentMark()
        XCTAssertEqual(model.userSteps(since: mark), [])

        model.style.bloom = 0.4
        model.checkpoint()

        let changes = model.userSteps(since: mark)
        XCTAssertNotNil(changes)
        XCTAssertEqual(changes?.count, 1)
    }

    // MARK: - App Store Rules & Mode Switching

    func testAppStoreAspectEnforcesH264And30Fps() {
        for aspect in [OutputAspect.appStore886, OutputAspect.appStore1080] {
            let model = makeModel()
            model.codec = .hevc
            model.fps = 60
            model.tenBit = true

            model.aspect = aspect

            XCTAssertEqual(model.codec, .h264)
            XCTAssertEqual(model.fps, 30)
            XCTAssertFalse(model.tenBit)
        }
    }

    func testSwitchModeWithoutInputIsNoOp() {
        let model = makeModel()
        let title = makeTitle("Hello")
        model.titles = [title]
        model.select(.title(title.id))
        model.editingTitle = title.id

        model.switchMode(to: .share)
        XCTAssertEqual(model.mode, .style)
    }

    // MARK: - Timeline Locks & Gaps

    func testLockedVideoTrackRefusesGapDeletion() {
        let model = makeModel()
        var list = EditList(duration: 10)
        XCTAssertTrue(list.split(at: 4))
        XCTAssertTrue(list.split(at: 7))
        model.edits = list
        model.selectedClip = 1
        model.setLocked(.video, true)

        model.deleteClipLeavingGap()

        XCTAssertEqual(model.edits?.segments.count, 3)
        XCTAssertFalse(model.edits?.segments[1].isGap ?? true)
    }

    func testDeleteClipLeavingGapAndCloseGap() {
        let model = makeModel()
        var list = EditList(duration: 10)
        XCTAssertTrue(list.split(at: 3))
        XCTAssertTrue(list.split(at: 6))
        model.edits = list
        model.selectedClip = 1

        model.deleteClipLeavingGap()
        XCTAssertEqual(model.edits?.segments.count, 3)
        XCTAssertTrue(model.edits?.segments[1].isGap ?? false)

        model.deleteGap(1)
        XCTAssertEqual(model.edits?.segments.count, 2)
        XCTAssertFalse(model.edits?.segments.contains(where: \.isGap) ?? true)
    }

    // MARK: - Prompt-Injection Containment in Notes

    func testNoteSessionAllowedAndRefusedToolsStayDisjointAndSafe() {
        let allowed = Set(NoteSession.allowed)
        let refused = Set(NoteSession.refused)

        XCTAssertTrue(allowed.isDisjoint(with: refused), "A tool cannot be both allowed and refused")

        // Critical safety invariant: text OCR'd from a user's screen recording reaches Notes,
        // so file-writing, export, and simulator-driving tools must never be allowed there.
        let highRiskTools = [
            "export_project",
            "save_project",
            "create_project",
            "open_project",
            "render_demo",
            "make_video",
            "make_videos_for_app",
            "record",
            "gesture",
            "simulator_app",
        ]
        for tool in highRiskTools {
            XCTAssertFalse(allowed.contains(tool), "\(tool) must not be allowed in NoteSession")
            XCTAssertTrue(refused.contains(tool), "\(tool) must be explicitly refused in NoteSession")
        }
    }

    // MARK: - Support & Diagnostics

    func testFeedbackMailURLIncludesAppAndOSDiagnostics() throws {
        let url = try XCTUnwrap(AppInfo.feedbackMailURL)
        XCTAssertEqual(url.scheme, "mailto")
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.path, AppInfo.supportEmail)
        let body = components.queryItems?.first(where: { $0.name == "body" })?.value ?? ""
        XCTAssertTrue(body.contains("macOS:"))
        XCTAssertTrue(body.contains("Mac:"))
        XCTAssertTrue(body.contains(AppInfo.name))
    }
}
