import AVFoundation
import Foundation
import MothCore
import MothWire
import Testing
@testable import Moth

@Suite(.serialized) @MainActor struct RecorderTests {
    @Test func guessesTheApp() {
        #expect(AppGuess.name(told: ["delune", "Shutta", "delune"], seen: ["com.x.y"], own: "com.pndaman.moth") == "delune")
        #expect(AppGuess.name(told: [], seen: ["com.pndaman.shutta", "com.apple.springboard", "com.pndaman.moth"], own: "com.pndaman.moth") == "shutta")
        #expect(AppGuess.name(told: [], seen: [], own: "x") == AppGuess.unknown)
    }

    /// From pieces on disk to a draft: events land on the video, those outside are gone, and nothing secret is left.
    @Test func putsADraftTogether() async throws {
        let folder = try Film.folder(), drafts = Drafts(root: Film.file("drafts"))
        let notes = try await Film.screen(in: folder, seconds: 3)
        try Film.voice(in: folder, start: notes.start - 1, seconds: 5)
        let app = LinkApp(name: "delune", bundle: "com.pndaman.delune", version: "0.1.0", build: "57")
        let told = [
            Told(app: app, event: Event(at: notes.start - 60, kind: .log, title: "long before")),
            Told(app: app, event: Event(at: notes.start + 1, kind: .log, title: "password=hunter2", level: "error")),
        ]
        let (recording, video) = try await MothRecorder.make(
            folder: folder, told: told, again: nil, at: .now, info: Info(phone: "iPhone"), drafts: drafts
        )
        #expect(FileManager.default.fileExists(atPath: video.path()))
        #expect(recording.bug.app == "delune" && recording.info.build == "57" && recording.info.phone == "iPhone")
        #expect(recording.events.map(\.title) == ["password=hidden"])
        #expect(abs((recording.events.first?.at ?? 0) - 1) < 1.1)
        #expect(drafts.all().map(\.bug.localID) == [recording.bug.localID])
        drafts.remove(recording.bug.localID)
        #expect(drafts.all().isEmpty)
    }

    /// The film is gone, but he talked: that still becomes a bug, as long as he talked.
    @Test func keepsHisVoiceWithoutAFilm() async throws {
        let folder = try Film.folder(), drafts = Drafts(root: Film.file("drafts"))
        let start = Film.now - 6
        ScreenNotes(start: start).write(folder)
        try Data("not a film".utf8).write(to: folder.screen)
        try Film.voice(in: folder, start: start - 1, seconds: 5)
        let (recording, video) = try await MothRecorder.make(folder: folder, told: [], again: nil, at: .now, info: Info(), drafts: drafts)
        // A tone has no words, so what came before the film is kept by its sound.
        #expect(abs(recording.bug.duration - 5) < 0.2, "\(recording.bug.duration)")
        #expect(try await Composer.hasPicture(video))
        // The lost film stays as it was, in case it can be saved after all.
        #expect(try Data(contentsOf: folder.screen) == Data("not a film".utf8))
        #expect(await Loudness.bars(in: video, count: 5)[0] > 0.5)
    }

    @Test func findsWhereHeStartsToTalk() async throws {
        let quiet = try AVAudioFile.moth(Film.file("quiet.caf"), [Film.tone(seconds: 1, volume: 0.002)])
        #expect(await Loudness.firstSound(in: quiet) == nil)
        let late = try AVAudioFile.moth(Film.file("late.caf"), [Film.tone(seconds: 1, volume: 0.002), Film.tone(seconds: 1)])
        let found = await Loudness.firstSound(in: late)
        #expect(abs((found ?? 0) - 1) < 0.1)
    }

    @Test func recordingAgainKeepsTheBug() async throws {
        let folder = try Film.folder(), drafts = Drafts(root: Film.file("drafts"))
        _ = try await Film.screen(in: folder, seconds: 1)
        let old = Bug(id: 12, app: "Shutta", quote: "x", duration: 1, recordedAt: .now, state: .fixed)
        let (recording, _) = try await MothRecorder.make(folder: folder, told: [], again: old, at: .now, info: Info(), drafts: drafts)
        #expect(recording.bug.again == 12 && recording.bug.app == "Shutta" && recording.bug.id == 0)
    }

    /// The app was closed while the broadcast went on.
    @Test func recoversWhatWasLeft() async throws {
        let container = Film.file("container"), drafts = Drafts(root: Film.file("drafts"))
        let folder = try SessionFolder.create(in: SessionFolder.root(in: container))
        _ = try await Film.screen(in: folder, seconds: 1)
        let recorder = MothRecorder(drafts: drafts, engine: { FakeEngine(folder: $0) }, container: { container })
        for _ in 0..<100 where recorder.phase == .idle { try await Task.sleep(for: .milliseconds(100)) }
        guard case .ready = recorder.phase else { return #expect(Bool(false), "\(recorder.phase)") }
        #expect(drafts.all().count == 1)
        recorder.discard()
        #expect(recorder.phase == .idle)
        #expect(drafts.all().isEmpty)
    }

    @Test func currentFolderGoesStale() throws {
        let container = Film.file("container")
        let folder = try SessionFolder.create(in: SessionFolder.root(in: container))
        try folder.makeCurrent(in: container)
        #expect(SessionFolder.current(in: container)?.url.lastPathComponent == folder.url.lastPathComponent)
        #expect(SessionFolder.current(in: container, notOlderThan: 0) == nil)
        SessionFolder.clearCurrent(in: container)
        #expect(SessionFolder.current(in: container) == nil)
    }

    @Test func signalsArrive() async throws {
        await confirmation { heard in
            Signal.started.always { heard() }
            Signal.started.post()
            try? await Task.sleep(for: .milliseconds(500))
        }
    }
}

@MainActor private final class FakeEngine: CaptureEngine {
    var onEvent: (@MainActor (CaptureEvent) -> Void)?
    init(folder: SessionFolder) {}
    func present() async {}
    func stop() async {}
}

extension AVAudioFile {
    /// Writes buffers one after another and closes the file.
    static func moth(_ url: URL, _ buffers: [AVAudioPCMBuffer]) throws -> URL {
        let file = try AVAudioFile(forWriting: url, settings: buffers[0].format.settings)
        for buffer in buffers { try file.write(from: buffer) }
        return url
    }
}
