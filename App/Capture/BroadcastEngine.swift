import AVFoundation
import ReplayKit
import UIKit

/// iOS 26: a ReplayKit broadcast to Moth's own extension, which writes the film into the App Group.
///
/// The extension is another process. The two talk through files and three signals, and because a signal can get lost,
/// this also looks at the files by itself.
@MainActor final class BroadcastEngine: CaptureEngine {
    var onEvent: (@MainActor (CaptureEvent) -> Void)?
    private let folder: SessionFolder
    private var picker: RPSystemBroadcastPickerView?
    private var watch: Task<Void, Never>?
    private var hasStarted = false
    private var isDone = false
    /// Since when the extension has given no sign of life although the phone is in use.
    private var quietSince: Date?

    init(folder: SessionFolder) {
        self.folder = folder
        watch = Task { [weak self] in
            while !Task.isCancelled {
                self?.look()
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
        Signal.started.always { [weak self] in Task { @MainActor in self?.look() } }
        Signal.finished.always { [weak self] in Task { @MainActor in self?.look() } }
    }

    /// There's no call that opens the sheet, only Apple's button. So the button sits behind the screen and gets pressed
    /// for him; that's what makes it two taps and not three. If a future iOS ignores it, `BroadcastButton` still works.
    func present() async {
        guard !hasStarted, !isDone, let window = await Self.window() else { return }
        picker?.removeFromSuperview()
        let picker = BroadcastButton.make()
        picker.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        window.insertSubview(picker, at: 0)
        self.picker = picker
        BroadcastButton.press(picker)
    }

    func stop() async {
        guard !isDone else { return }
        guard hasStarted else { return finish(.failed("The screen wasn’t recording.")) }
        Signal.stop.post()
        for _ in 0..<40 where !isDone {
            try? await Task.sleep(for: .milliseconds(200))
            look()
        }
        guard !isDone else { return }
        // The extension is gone. What it wrote is still a film, because it's written in fragments.
        if await Self.rescue(folder) { finish(.finished) } else { finish(.failed("The screen recording got lost.")) }
    }

    private func look() {
        guard !isDone, let notes = ScreenNotes.read(folder) else { return }
        if !hasStarted, notes.start > 0 {
            hasStarted = true
            picker?.removeFromSuperview()
            picker = nil
            let ago = max(0, CMClockGetTime(CMClockGetHostTimeClock()).seconds - notes.start)
            onEvent?(.started(Date(timeIntervalSinceNow: -min(ago, 24 * 3600))))
        }
        if notes.finished {
            if notes.duration > 0 { return finish(.finished) }
            // The film never got a picture, but he may have talked.
            Task { finish(await Self.rescue(folder) ? .finished : .failed(notes.problem ?? "The screen recording is empty.")) }
            return
        }
        // iOS closed the extension. He must not go on talking to a film that ended. A locked phone lets it sleep, so
        // it gets a few seconds after that.
        guard hasStarted, let quiet = folder.quietFor, quiet > 10, UIApplication.shared.isProtectedDataAvailable else { return quietSince = nil }
        let since = quietSince ?? .now
        quietSince = since
        guard since.timeIntervalSinceNow < -5 else { return }
        Task { finish(await Self.rescue(folder) ? .finished : .failed("The screen recording got lost.")) }
    }

    private func finish(_ event: CaptureEvent) {
        guard !isDone else { return }
        isDone = true
        watch?.cancel()
        picker?.removeFromSuperview()
        picker = nil
        onEvent?(event)
    }

    /// Writes the notes the extension didn't get to. Returns false if there's no film worth keeping.
    static func rescue(_ folder: SessionFolder) async -> Bool {
        guard var notes = ScreenNotes.read(folder), notes.start > 0 else { return false }
        if notes.finished, notes.duration > 0 { return true }
        // Nothing readable in the film still leaves his voice, and that's the main part.
        let film = (try? await AVURLAsset(url: folder.screen).load(.duration).seconds) ?? 0
        let voice = VoiceRecorder.pieces(in: folder.url).map { $0.start + $0.duration }.max() ?? 0
        let duration = max(film, voice - notes.start)
        guard duration > 0.3, duration.isFinite else { return false }
        notes.duration = duration
        notes.finished = true
        notes.write(folder)
        return true
    }

    /// The window he sees. From Control Center the app is still on its way to the front, so this waits a moment.
    private static func window() async -> UIWindow? {
        for _ in 0..<60 {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            if let scene = scenes.first(where: { $0.activationState == .foregroundActive }), let window = scene.keyWindow ?? scene.windows.first {
                return window
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }
}

/// Apple's own broadcast button, set to Moth.
@MainActor enum BroadcastButton {
    static func make() -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 60, height: 60))
        picker.preferredExtension = Bundle.main.object(forInfoDictionaryKey: "MothBroadcastID") as? String
        // Moth records his voice itself, from before this sheet. Two apps on one microphone is asking for trouble.
        picker.showsMicrophoneButton = false
        return picker
    }

    static func press(_ picker: RPSystemBroadcastPickerView) {
        func button(in view: UIView) -> UIButton? {
            (view as? UIButton) ?? view.subviews.lazy.compactMap(button).first
        }
        button(in: picker)?.sendActions(for: .touchUpInside)
    }
}
