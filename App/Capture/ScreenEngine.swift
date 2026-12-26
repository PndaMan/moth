// iOS 27 lets an app film the screen itself. An older Xcode doesn't know this framework on iPhone and skips the file.
#if canImport(ScreenCaptureKit) && compiler(>=6.4)
import AVFoundation
import ScreenCaptureKit

@available(iOS 27.0, *)
@MainActor final class ScreenEngine: CaptureEngine {
    static var isAvailable: Bool { SCContentSharingPicker.shared.isAvailable }

    var onEvent: (@MainActor (CaptureEvent) -> Void)?
    private let folder: SessionFolder
    private let picker = SCContentSharingPicker.shared
    private lazy var ears = Ears(self)
    private var stream: SCStream?
    private var isDone = false
    private var start: TimeInterval?

    init(folder: SessionFolder) {
        self.folder = folder
    }

    func present() async {
        guard stream == nil, !isDone else { return }
        var configuration = SCContentSharingPickerConfiguration()
        // Moth has the microphone already.
        configuration.showsMicrophoneControl = false
        picker.defaultConfiguration = configuration
        picker.add(ears)
        picker.isActive = true
        picker.present()
    }

    func stop() async {
        guard !isDone else { return }
        guard let stream else { return finish(.failed("The screen wasn’t recording.")) }
        // Stopping the stream closes the file; the delegate says when.
        try? await stream.stopCapture()
        try? await Task.sleep(for: .seconds(8))
        await closed(problem: nil)
    }

    // MARK: What the system says

    fileprivate func picked(_ filter: SCContentFilter) async {
        guard stream == nil, !isDone else { return }
        let configuration = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        configuration.width = Int(filter.contentRect.width * scale) / 2 * 2
        configuration.height = Int(filter.contentRect.height * scale) / 2 * 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        let stream = SCStream(filter: filter, configuration: configuration, delegate: ears)
        self.stream = stream
        do {
            try? FileManager.default.removeItem(at: folder.screen)
            let recording = SCRecordingOutputConfiguration()
            recording.outputURL = folder.screen
            recording.outputFileType = .mp4
            // Added before the start, so the first frame of the stream is the first one in the file. Its time lines
            // the film up with his voice; the file itself doesn't say when it began.
            try stream.addRecordingOutput(SCRecordingOutput(configuration: recording, delegate: ears))
            try stream.addStreamOutput(ears, type: .screen, sampleHandlerQueue: ears.queue)
            try await stream.startCapture()
        } catch {
            finish(.failed("iPhone didn’t start the screen recording."))
        }
    }

    fileprivate func began(at time: TimeInterval) {
        guard start == nil, !isDone else { return }
        start = time
        var notes = ScreenNotes()
        notes.start = time
        notes.write(folder)
        onEvent?(.started(.now))
    }

    fileprivate func failed(_ sentence: String) { finish(.failed(sentence)) }

    /// The file is closed, by him, by the red pill or by the system.
    fileprivate func closed(problem: String?) async {
        guard !isDone else { return }
        guard let start, let duration = try? await AVURLAsset(url: folder.screen).load(.duration).seconds, duration > 0 else {
            return finish(.failed(problem ?? "The screen recording is empty."))
        }
        ScreenNotes(start: start, duration: duration, finished: true).write(folder)
        finish(.finished)
    }

    private func finish(_ event: CaptureEvent) {
        guard !isDone else { return }
        isDone = true
        stream = nil
        picker.remove(ears)
        picker.isActive = false
        onEvent?(event)
    }
}

/// Hears ScreenCaptureKit on whatever queue it likes and passes it on.
@available(iOS 27.0, *)
private final class Ears: NSObject, SCContentSharingPickerObserver, SCStreamDelegate, SCStreamOutput, SCRecordingOutputDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "com.pndaman.moth.screen")
    @MainActor private weak var engine: ScreenEngine?
    /// Only touched on `queue`.
    private var hasFrame = false

    @MainActor init(_ engine: ScreenEngine) { self.engine = engine }

    private func tell(_ action: @escaping @MainActor (ScreenEngine) async -> Void) {
        Task { @MainActor in if let engine = self.engine { await action(engine) } }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        nonisolated(unsafe) let filter = filter
        tell { await $0.picked(filter) }
    }

    /// He closed the sheet. Moth keeps listening and can bring it back.
    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {}

    func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        tell { $0.failed("iPhone didn’t open its recording sheet.") }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !hasFrame, CMSampleBufferGetImageBuffer(sampleBuffer) != nil else { return }
        hasFrame = true
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        tell { $0.began(at: time) }
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        // Also how the red pill ends it. The recording's own message normally comes first.
        tell { engine in
            try? await Task.sleep(for: .seconds(2))
            await engine.closed(problem: "The recording stopped early.")
        }
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) { tell { await $0.closed(problem: nil) } }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) {
        tell { await $0.closed(problem: "Moth couldn’t save the recording.") }
    }
}
#endif
