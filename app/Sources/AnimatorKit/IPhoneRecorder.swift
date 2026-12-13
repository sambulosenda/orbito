import AVFoundation
import CoreMediaIO
import Foundation

/// A screen being recorded: a Simulator's, or an iPhone's or iPad's connected by cable.
public protocol ScreenRecording: AnyObject, Sendable {
    var deviceName: String { get }
    var url: URL { get }
    /// Stops recording and returns the finished file.
    func stop() async throws -> URL
    /// Abandons the recording and its file.
    func cancel()
    /// The taps made while recording, when the recording knows them (a Mac window's clicks):
    /// they stand in for looking for touch indicators in the video.
    var recordedTouches: TouchSet? { get }
    /// The keyboard shortcuts pressed while recording, when the recording knows them (a Mac window's).
    var recordedKeys: [Keystroke] { get }
    /// The paired outer cover screen recording, when recording a dual-screen iPhone Duo simulator.
    var outerURL: URL? { get }
    /// Timestamped Duo fold poses recorded live during a foldable simulator take.
    var recordedFolds: [DeviceFold] { get }
    /// Whether this active recording is an iPhone Duo simulator (for live pose controls).
    var isDuo: Bool { get }
    /// Logs a live fold pose transition while recording an iPhone Duo.
    func triggerDuoPose(_ pose: DuoPose)
}

public extension ScreenRecording {
    var recordedTouches: TouchSet? { nil }
    var recordedKeys: [Keystroke] { [] }
    var outerURL: URL? { nil }
    var recordedFolds: [DeviceFold] { [] }
    var isDuo: Bool { false }
    func triggerDuoPose(_ pose: DuoPose) {}
}

extension SimulatorRecording: ScreenRecording {
    public var deviceName: String { device.name }
}

/// An iPhone or iPad connected by cable whose screen can be recorded (as QuickTime Player's
/// New Movie Recording does): unlocked, and trusting this Mac.
public struct IPhoneDevice: Identifiable, Equatable, Sendable {
    /// The capture device's unique ID.
    public let id: String
    /// The name the device was given ("Sam's iPhone").
    public let name: String

    /// "iPad" or "iPhone", for labels.
    public var kind: String { name.localizedCaseInsensitiveContains("ipad") ? "iPad" : "iPhone" }
}

public enum IPhoneRecorder {
    /// Lets iPhones and iPads connected by cable show up as capture devices. Off by default on a
    /// Mac; once on, a connected device appears a moment later (AVCaptureDevice's connected
    /// notification says when).
    public static func allowScreenCaptureDevices() {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var allow: UInt32 = 1
        CMIOObjectSetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil,
                                  UInt32(MemoryLayout<UInt32>.size), &allow)
    }

    /// The iPhones and iPads connected now. Their screens come with their sound ("muxed"), which
    /// is how they differ from a Continuity Camera or a webcam.
    public static func connected() -> [IPhoneDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .muxed, position: .unspecified)
            .devices
            .filter { $0.hasMediaType(.muxed) }
            .map { IPhoneDevice(id: $0.uniqueID, name: $0.localizedName) }
            .sorted { $0.name < $1.name }
    }
}

/// A recording of a connected iPhone's or iPad's screen and sound in progress, written to a
/// movie as it goes. Stopping finishes the file.
public final class IPhoneRecording: NSObject, ScreenRecording, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    public let device: IPhoneDevice
    public let url: URL
    public var deviceName: String { device.name }

    private let session = AVCaptureSession()
    private let output = AVCaptureMovieFileOutput()
    private let lock = NSLock()
    private var started: CheckedContinuation<Void, Error>?
    private var finished: CheckedContinuation<Error?, Never>?
    private var finishError: Error??

    private init(device: IPhoneDevice, url: URL) {
        self.device = device
        self.url = url
    }

    /// Starts recording `device` to `url` (a .mov), and returns once frames are being written.
    public static func start(_ device: IPhoneDevice, to url: URL) async throws -> IPhoneRecording {
        // The screen counts as a camera, and its sound as a microphone. Without the screen there's
        // nothing to record; without the sound, the picture still is.
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            throw SimulatorError.failed("Bezelcut isn't allowed to record \(device.kind) screens. Allow it under Camera in System Settings › Privacy & Security.")
        }
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        guard let capture = AVCaptureDevice(uniqueID: device.id) else {
            throw SimulatorError.failed("\(device.name) isn't connected any more.")
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: url)
        let recording = IPhoneRecording(device: device, url: url)
        try recording.configure(capture)
        try await recording.begin()
        return recording
    }

    private func configure(_ capture: AVCaptureDevice) throws {
        let input: AVCaptureDeviceInput
        do { input = try AVCaptureDeviceInput(device: capture) } catch {
            throw SimulatorError.failed("\(device.name) couldn't be recorded. Unlock it and tap Trust if it asks, then try again.")
        }
        session.beginConfiguration()
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            throw SimulatorError.failed("\(device.name) is being recorded by another app. Close it there (QuickTime Player, say) and try again.")
        }
        session.addInput(input)
        session.addOutput(output)
        // H.264: it opens everywhere, and App Store previews need it.
        if let video = output.connection(with: .video) {
            output.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.h264], for: video)
        }
        session.commitConfiguration()
    }

    private func begin() async throws {
        let session = session
        await Task.detached { session.startRunning() }.value
        do {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                lock.withLock { started = c }
                output.startRecording(to: url, recordingDelegate: self)
                // A locked screen sends no frames, so recording never begins.
                DispatchQueue.global().asyncAfter(deadline: .now() + 10) { [weak self] in
                    self?.resumeStarted(SimulatorError.failed("\(self?.device.name ?? "The iPhone") didn't start recording. Unlock it, keep it unlocked, and try again."))
                }
            }
        } catch {
            cancel()
            throw error
        }
    }

    private func resumeStarted(_ error: Error?) {
        let c = lock.withLock { () -> CheckedContinuation<Void, Error>? in
            defer { started = nil }
            return started
        }
        if let error { c?.resume(throwing: error) } else { c?.resume() }
    }

    public func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        resumeStarted(nil)
    }

    public func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                           from connections: [AVCaptureConnection], error: Error?) {
        // Stopping on purpose can still come with an error that says the file is fine.
        let fine = (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? (error == nil)
        let result: Error? = fine ? nil : error
        resumeStarted(result ?? SimulatorError.failed("\(device.name) stopped before recording began."))
        let c = lock.withLock { () -> CheckedContinuation<Error?, Never>? in
            finishError = .some(result)
            defer { finished = nil }
            return finished
        }
        c?.resume(returning: result)
    }

    public func stop() async throws -> URL {
        let error: Error? = await withCheckedContinuation { (c: CheckedContinuation<Error?, Never>) in
            let done = lock.withLock { () -> Error?? in
                if let finishError { return finishError }
                finished = c
                return nil
            }
            if let done { c.resume(returning: done) } else if output.isRecording { output.stopRecording() } else {
                // Never began: nothing will call back.
                let c = lock.withLock { () -> CheckedContinuation<Error?, Never>? in defer { finished = nil }; return finished }
                c?.resume(returning: nil)
            }
        }
        let session = session
        await Task.detached { session.stopRunning() }.value
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        if let error, size == 0 { throw SimulatorError.failed("\(device.name) wasn't recorded: \(error.localizedDescription)") }
        guard size > 0 else { throw SimulatorError.failed("Nothing was recorded. Was \(device.name) unplugged?") }
        return url
    }

    public func cancel() {
        if output.isRecording { output.stopRecording() }
        session.stopRunning()
        try? FileManager.default.removeItem(at: url)
    }
}
