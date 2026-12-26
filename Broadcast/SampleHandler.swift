import AVFoundation
import ReplayKit

/// Films the screen on iOS 26. ReplayKit runs it in its own process from Start Broadcast until the end.
final class SampleHandler: RPBroadcastSampleHandler {
    private var writer: ScreenWriter?

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        guard let container = MothGroup.container else { return end(saying: "Moth isn’t set up on this iPhone yet.") }
        do {
            // Normally the app made a folder at the first tap. If he started the broadcast straight from Control Center,
            // there's none, so this makes one and Moth finds it later.
            var folder = SessionFolder.current(in: container)
            // One film per folder. Taken, so a later broadcast without Moth can't land on this one.
            SessionFolder.clearCurrent(in: container)
            if let taken = folder, FileManager.default.fileExists(atPath: taken.notes.path()) { folder = nil }
            if folder == nil {
                folder = try SessionFolder.create(in: SessionFolder.root(in: container))
            }
            guard let folder else { return }
            let writer = ScreenWriter(folder: folder)
            self.writer = writer
            let handler = Unchecked(self)
            Signal.stop.always {
                Task {
                    await writer.finish()
                    Signal.finished.post()
                    handler.value.endQuietly()
                }
            }
        } catch {
            end(saying: "Moth couldn’t save the recording.")
        }
    }

    override func broadcastAnnotated(withApplicationInfo applicationInfo: [AnyHashable: Any]) {
        if let app = applicationInfo[RPApplicationInfoBundleIdentifierKey] as? String { writer?.saw(app: app) }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard let writer else { return }
        switch sampleBufferType {
        case .video:
            let note = CMGetAttachment(sampleBuffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber
            let orientation = note.flatMap { CGImagePropertyOrientation(rawValue: $0.uint32Value) } ?? .up
            do {
                if try writer.add(picture: sampleBuffer, orientation: orientation) { Signal.started.post() }
            } catch {
                self.writer = nil
                close(writer, problem: "The recording stopped early.")
                end(saying: "Moth couldn’t save the recording.")
            }
        case .audioApp: writer.add(sound: sampleBuffer)
        case .audioMic: writer.add(voice: sampleBuffer)
        @unknown default: break
        }
    }

    /// He stopped it from the red pill or Control Center. The process ends when this returns.
    override func broadcastFinished() {
        if let writer { close(writer, problem: nil) }
    }

    private func close(_ writer: ScreenWriter, problem: String?) {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            await writer.finish(problem: problem)
            done.signal()
        }
        _ = done.wait(timeout: .now() + 8)
        Signal.finished.post()
    }

    private func end(saying sentence: String) {
        finishBroadcastWithError(NSError(domain: "Moth", code: 1, userInfo: [NSLocalizedFailureReasonErrorKey: sentence]))
    }

    /// Ending with an error is the only way for an extension to stop, and iOS shows an alert with it. With no error it
    /// shows none, but Swift's signature doesn't allow that.
    private func endQuietly() {
        perform(#selector(RPBroadcastSampleHandler.finishBroadcastWithError(_:)), with: nil)
    }
}

/// ReplayKit's handler lives as long as the process, and the one call made through this is safe from any thread.
private struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
