import AnimatorKit
import SwiftUI

/// The photoreal room behind the project's desk, which is downloaded the first time one is used.
/// Until it's here the desk is the simpler drawn one, and the canvas says so.
enum DeskRoom: Equatable {
    /// On this Mac, or not needed.
    case here
    case coming(String, Double)
    case failed(String)
}

extension AppModel {
    /// Downloads the room the desk is in if it isn't on this Mac. Called as anything on the desk
    /// changes, so it waits for that to settle; one that failed is only tried again when asked.
    func lookForRoom(again: Bool = false) {
        if style.stage == .none || !style.stageRoom {
            roomTask?.cancel()
            if room != .here { room = .here }
            return
        }
        // A stage pointed at in the inspector is only a look.
        guard livePreviewName == nil else { return }
        roomTask?.cancel()
        roomTask = Task { [weak self] in
            // (Nor is one pointed at while it waits: the room to look for is the project's.)
            repeat {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
            } while self?.livePreviewName != nil
            guard let self else { return }
            guard let name = self.preview.missingRoom else {
                if self.room != .here { self.room = .here }
                return
            }
            if case .failed(name) = self.room, !again { return }
            if case .coming(name, _) = self.room {} else { self.room = .coming(name, 0) }
            do {
                try await Rooms.fetch(name) { done in
                    Task { @MainActor [weak self] in
                        if case .coming(name, let before) = self?.room, done > before { self?.room = .coming(name, done) }
                    }
                }
                guard !Task.isCancelled else { return }
                self.preview.roomArrived()
                // One that's here and still isn't drawn can't be read.
                self.room = self.preview.missingRoom == nil ? .here : .failed(name)
                self.drawDeskTemplates()
                self.stageImagesKey = nil
                // (Asked for, if not drawn yet.)
                if self.stageImagesTask != nil { self.refreshStageImages() }
            } catch {
                guard !Task.isCancelled else { return }
                documentLog.error("room \(name, privacy: .public): \("\(error)", privacy: .public)")
                self.room = .failed(name)
            }
        }
    }
}

/// Over the canvas while the desk's room is on its way, or when it couldn't come.
struct DeskRoomNote: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.room {
        case .here: EmptyView()
        case .coming(_, let done):
            HStack(spacing: 10) {
                ProgressView(value: done).progressViewStyle(.circular).controlSize(.small)
                Text("Downloading this desk's room. Showing a simpler desk for now.").font(.callout)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .floatingGlass(in: Capsule())
            .accessibilityElement(children: .combine)
        case .failed:
            HStack(spacing: 10) {
                Label("Couldn't download this desk's room. Showing a simpler desk.", systemImage: "wifi.exclamationmark")
                    .font(.callout)
                Button("Try Again") { model.lookForRoom(again: true) }
                    .controlSize(.small)
                Button("Keep Simple Desk") {
                    model.checkpoint()
                    model.style.stageRoom = false
                }
                .controlSize(.small)
            }
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .padding(.vertical, 6)
            .floatingGlass(in: Capsule())
        }
    }
}
