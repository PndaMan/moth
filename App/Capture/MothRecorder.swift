import AVFoundation
import MothCore
import MothWire
import Observation
import UIKit

/// Makes one recording at a time: voice from the first tap, the screen from Start Broadcast, logs from his own apps,
/// and at the end one video with the words he said.
@MainActor @Observable final class MothRecorder: Recorder {
    static let shared: MothRecorder = {
        // Gets the speech model before his first recording needs it.
        Task.detached(priority: .utility) { await Transcriber.prepare() }
        return MothRecorder()
    }()

    private(set) var phase: RecorderPhase = .idle
    private(set) var level: Float = 0

    @ObservationIgnored private var session: Session?
    @ObservationIgnored private var isRecovering = false
    /// Folders on their way out. The broadcast still ends properly in there, and that mustn't look like a find.
    @ObservationIgnored private var leaving: Set<String> = []
    @ObservationIgnored private let drafts: Drafts
    @ObservationIgnored private let engine: CaptureEngines.Make
    /// Where recordings are made. The App Group, or on iOS 27 anywhere.
    @ObservationIgnored private let container: @MainActor () -> URL?

    /// Everything about the recording that's running.
    @MainActor private final class Session {
        let folder: SessionFolder
        let again: Bug?
        let at: Date
        let wave = LiveWave()
        var voice: VoiceRecorder?
        var engine: (any CaptureEngine)?
        var listener: LinkListener?
        var hasFilmed = false

        init(folder: SessionFolder, again: Bug?, at: Date) {
            self.folder = folder
            self.again = again
            self.at = at
        }
    }

    init(
        drafts: Drafts = Drafts(), engine: @escaping CaptureEngines.Make = CaptureEngines.make,
        container: @escaping @MainActor () -> URL? = { MothGroup.container ?? CaptureEngines.ownContainer }
    ) {
        self.drafts = drafts
        self.engine = engine
        self.container = container
        Away.start()
        // A broadcast can also begin without Moth, from Control Center, or outlive it.
        Signal.finished.always { [weak self] in Task { @MainActor in await self?.recover() } }
        Task { [weak self] in
            await self?.recover()
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification).map({ _ in () }) {
                await self?.recover()
            }
        }
    }

    // MARK: The three things he can do

    func listen(again bug: Bug?) async {
        switch phase {
        case .listening:
            if let session, let container = container() { try? session.folder.makeCurrent(in: container) }
            await session?.engine?.present()
            return
        case .recording: return
        // He stopped from the red pill and already wants the next one. The last one is on disk and `recover` makes it.
        case .finishing: if let session { close(session, removing: false) }
        case .idle, .ready, .failed: break
        }
        // One left ready isn't lost: it's saved as a draft and stays in the list.
        phase = .listening
        guard await VoiceRecorder.allowed() else { return fail("Moth can’t hear you. Allow the microphone in Settings.") }
        guard let container = container() else { return fail("Moth isn’t set up on this iPhone yet.") }
        do {
            let folder = try SessionFolder.create(in: SessionFolder.root(in: container))
            let session = Session(folder: folder, again: bug, at: .now)
            self.session = session
            // The microphone first; everything below can take its time.
            let voice = VoiceRecorder(folder: folder.url) { [weak self, weak session] level in
                self?.level = level
                session?.wave.hear(level)
            }
            try voice.start()
            session.voice = voice
            session.wave.isHearing = { [weak voice] in voice?.isHearing == true }
            session.wave.start()
            try StartNote(at: session.at, again: bug).write(folder)
            try folder.makeCurrent(in: container)
            film(session)
            await listenToApps(session)
            await session.engine?.present()
        } catch {
            fail("The microphone is busy. Try again.")
        }
    }

    func stop() async {
        guard let session else {
            // Moth was closed while the broadcast went on, and this Stop is what woke it up. `finished` follows.
            Signal.stop.post()
            return LiveWave.clear()
        }
        switch phase {
        case .listening: discard()
        case .recording:
            phase = .finishing
            session.wave.show(.finishing)
            await session.engine?.stop()
        case .idle, .finishing, .ready, .failed: break
        }
    }

    func discard() {
        if case .ready(let recording, _) = phase { drafts.remove(recording.bug.localID) }
        if let session { close(session, removing: true) }
        level = 0
        phase = .idle
    }

    /// `moth://stop` and `moth://open`, from the Live Activity.
    func open(_ url: URL) {
        guard url.scheme == "moth", url.host() == MothLink.stop.host() else { return }
        Task { await stop() }
    }

    /// After he sent or left the recording in the editor.
    func clear() {
        if case .ready = phase { phase = .idle }
        if case .failed = phase { phase = .idle }
    }

    // MARK: Along the way

    private func film(_ session: Session) {
        let engine = engine(session.folder)
        session.engine = engine
        engine.onEvent = { [weak self, weak session] event in
            guard let self, let session, self.session === session else { return }
            switch event {
            case .started(let since):
                guard self.phase == .listening else { return }
                session.hasFilmed = true
                self.phase = .recording(since: since)
                session.wave.show(.recording, since: since)
            case .finished:
                Task { await self.finish(session) }
            case .failed where session.hasFilmed:
                // Without the film there's still his voice.
                Task { await self.finish(session) }
            case .failed(let sentence):
                self.close(session, removing: true)
                self.fail(sentence)
            }
        }
    }

    /// Only works between apps signed by his team; anywhere else there's no key and Moth records without logs.
    private func listenToApps(_ session: Session) async {
        let prefix = Bundle.main.object(forInfoDictionaryKey: "MothKeychainPrefix") as? String ?? ""
        guard let key = LinkKey.readOrMake(prefix: prefix) else { return }
        let listener = LinkListener(key: key)
        session.listener = listener
        _ = try? await listener.start()
    }

    private func finish(_ session: Session) async {
        guard self.session === session else { return }
        phase = .finishing
        session.wave.show(.finishing)
        // He may be in another app, so ask iOS for the time to end this properly.
        let background = BackgroundTime()
        defer { background.end() }
        session.voice?.stop()
        level = 0
        // The other app sends every few hundred milliseconds, so what happened last is still on its way.
        if session.listener != nil { try? await Task.sleep(for: .milliseconds(600)) }
        let told = await session.listener?.stop().map { Told(app: $0.app, event: $0.event) } ?? []
        Told.write(told, to: session.folder)
        if UIApplication.shared.applicationState == .background {
            // Stopped from the red pill. Everything is on disk, and writing his words down needs the app in front, so
            // that waits until he opens it. If iOS closes Moth meanwhile, `recover` does it.
            session.wave.show(.ready)
            // Long enough for the Live Activity to change; then iOS may put Moth to sleep.
            try? await Task.sleep(for: .seconds(1))
            background.end()
            // Asleep this costs nothing, and it can't miss the moment he comes back.
            while UIApplication.shared.applicationState == .background { try? await Task.sleep(for: .milliseconds(250)) }
            guard self.session === session else { return }
        }
        do {
            var made: (Recording, URL)?
            while made == nil {
                do {
                    let time = BackgroundTime()
                    defer { time.end() }
                    made = try await Self.make(
                        folder: session.folder, told: told, again: session.again, at: session.at, info: PhoneFacts.info(), drafts: drafts
                    )
                } catch is Interrupted {
                    while Away.isAway { try? await Task.sleep(for: .milliseconds(250)) }
                    guard self.session === session else { return }
                }
            }
            guard let (recording, video) = made else { return }
            guard self.session === session else { return drafts.remove(recording.bug.localID) }
            session.wave.end(ready: UIApplication.shared.applicationState != .active)
            close(session, removing: true)
            phase = .ready(recording, video)
        } catch {
            guard self.session === session else { return }
            // The pieces stay on the phone, and Moth tries again when it next opens.
            close(session, removing: false)
            fail("Moth couldn’t put the recording together.")
        }
    }

    private func close(_ session: Session, removing: Bool) {
        if self.session === session { self.session = nil }
        session.engine?.onEvent = nil
        let engine = session.engine, listener = session.listener, name = session.folder.url.lastPathComponent
        if removing { leaving.insert(name) }
        Task {
            let told = await listener?.stop() ?? []
            // What `finish` didn't get to take, for whoever puts this together later.
            if !removing, !told.isEmpty { Told.write(told.map { Told(app: $0.app, event: $0.event) }, to: session.folder) }
            await engine?.stop()
            if removing { session.folder.remove() }
            leaving.remove(name)
        }
        session.voice?.stop()
        session.wave.end(ready: false)
        if removing, let container = container() { SessionFolder.clearCurrent(in: container) }
    }

    private func fail(_ sentence: String) {
        if let session { close(session, removing: true) }
        level = 0
        phase = .failed(sentence)
    }

    // MARK: Putting it together

    /// Turns the pieces in a folder into a saved draft.
    nonisolated static func make(
        folder: SessionFolder, told: [Told], again: Bug?, at: Date, info: Info, drafts: Drafts, titler: @escaping Titler.Write = Titler.phone
    ) async throws -> (Recording, URL) {
        var pieces = VoiceRecorder.pieces(in: folder.url)
        guard await BroadcastEngine.rescue(folder), let notes = ScreenNotes.read(folder) else { throw CocoaError(.fileReadNoSuchFile) }
        let away = await Away.times
        if try await !Composer.hasPicture(folder.screen) {
            guard !pieces.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            try await Composer.still(in: folder)
        }
        if let voice = notes.voice {
            pieces.append(VoicePiece(file: folder.broadcastVoice.lastPathComponent, start: voice.start, duration: voice.duration, source: .broadcast))
        }
        // First without the early words, only to know which pieces count at all.
        let used = Set(Timeline(videoStart: pieces.map(\.start).min().map { min($0, notes.start) } ?? notes.start,
                                videoDuration: .greatestFiniteMagnitude.squareRoot(), pieces: pieces, spokeAt: nil).voice.map(\.file))
        var spoken: [String: [Word]] = [:]
        for piece in pieces where used.contains(piece.file) {
            let words = await Transcriber.words(in: folder.url.appending(path: piece.file))
            // His words are worth a second try if it was only iOS that stopped the first.
            if words == nil, await Away.happened(since: away) { throw Interrupted() }
            spoken[piece.file] = words ?? []
        }
        var first = pieces.compactMap { piece in spoken[piece.file]?.first.map { piece.start + $0.start } }.min()
        if spoken.values.allSatisfy(\.isEmpty) {
            // Nothing could be written down, so go by the sound: what he said before the screen was on has to stay.
            for piece in pieces where first == nil && piece.start < notes.start {
                first = await Loudness.firstSound(in: folder.url.appending(path: piece.file)).map { piece.start + $0 }
            }
        }
        let line = Timeline(videoStart: notes.start, videoDuration: notes.duration, pieces: pieces, spokeAt: first)

        let words = line.voice.flatMap { insert -> [Word] in
            let move = insert.at - insert.from
            return (spoken[insert.file] ?? []).filter { ($0.start + $0.end) / 2 >= insert.from && ($0.start + $0.end) / 2 < insert.from + insert.duration }
                .map { Word(text: $0.text, start: max($0.start + move, 0), end: min($0.end + move, line.duration)) }
        }
        let there = told.filter { line.place($0.event.at) != nil }
        let events = there.compactMap { item -> Event? in
            var event = item.event
            guard let at = line.place(event.at) else { return nil }
            event.at = at
            return Sanitizer.event(event)
        }
        let own = Bundle.main.bundleIdentifier ?? ""
        let app = AppGuess.name(told: there.map(\.app.name), seen: notes.apps.map(\.app), own: own)
        var info = info
        info.app = app
        if let source = there.first(where: { $0.app.name == app })?.app { (info.version, info.build) = (source.version, source.build) }

        let quote = Quote.pick(from: words) ?? ""
        // Recorded again it's still the same bug, so it keeps its name.
        let fallback = Title.fallback(quote), title = again?.title ?? fallback
        var bug = Bug(
            app: again?.app ?? app, title: title, titleBy: again?.title == nil ? .phone : again?.titleBy, quote: quote,
            duration: line.duration, recordedAt: at, again: again.flatMap { $0.id > 0 ? $0.id : nil },
            place: Quote.place(words: words, events: events)
        )
        // The phone thinks of a better name while the film is put together. He doesn't wait for it.
        let naming = again?.title == nil && !words.isEmpty ? Task { [app = bug.app] in await titler(words, quote, app) } : nil
        let id = bug.localID, video = drafts.video(bug.localID)
        var recording = Recording(bug: bug, words: words, events: events, info: info)
        do {
            try drafts.make(id)
            try await Composer.join(folder: folder, notes: notes, line: line, to: video)
            if let naming {
                if let title = await Patience.answer(within: Titler.moment, { await naming.value }) {
                    bug.title = title
                    recording.bug = bug
                }
            }
            try drafts.save(recording)
            // Too slow just now, but it may still come.
            if let naming, recording.bug.title == fallback { Task { if let title = await naming.value { await drafts.name(id, title) } } }
        } catch {
            naming?.cancel()
            drafts.remove(id)
            throw error
        }
        return (recording, video)
    }

    /// What a closed or crashed app left behind, and broadcasts started without Moth, become drafts.
    private func recover() async {
        // Writing words down and joining films needs the app in front.
        guard let container = container(), !isRecovering, UIApplication.shared.applicationState != .background else { return }
        isRecovering = true
        defer { isRecovering = false }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: SessionFolder.root(in: container).path())) ?? []
        for name in names where !Away.isAway {
            let folder = SessionFolder(url: SessionFolder.root(in: container).appending(path: name, directoryHint: .isDirectory))
            guard session?.folder.url.lastPathComponent != name, !leaving.contains(name) else { continue }
            let touched = (try? FileManager.default.attributesOfItem(atPath: folder.screen.path())[.modificationDate]) as? Date
            if ScreenNotes.read(folder)?.finished != true {
                // Still filming? The extension sleeps while the phone is locked, so it gets a moment to wake up.
                if !folder.isFilming(), folder.isFilming(within: 24 * 3600) { try? await Task.sleep(for: .seconds(2.5)) }
                if folder.isFilming() { continue }
            }
            guard await BroadcastEngine.rescue(folder) else {
                // A broadcast that has only just begun has no picture yet, and his voice alone isn't thrown away at once.
                let keep: TimeInterval = VoiceRecorder.pieces(in: folder.url).isEmpty ? 60 : 7 * 86_400
                if session?.folder.url.lastPathComponent != name, !leaving.contains(name), folder.age > keep { folder.remove() }
                continue
            }
            let start = StartNote.read(folder)
            let time = BackgroundTime()
            defer { time.end() }
            if let (recording, video) = try? await Self.make(
                folder: folder, told: Told.read(folder), again: start?.again, at: start?.at ?? touched ?? .now, info: PhoneFacts.info(), drafts: drafts
            ) {
                folder.remove()
                if case .idle = phase { phase = .ready(recording, video) }
            } else if let start, start.at.timeIntervalSinceNow < -7 * 86_400 {
                folder.remove()
            }
        }
    }
}

/// Something another app said, and which one. The time is still on the host clock.
struct Told: Codable, Sendable {
    var app: LinkApp
    var event: Event

    static func write(_ told: [Told], to folder: SessionFolder) {
        try? JSONEncoder().encode(told).write(to: folder.told, options: .atomic)
    }

    static func read(_ folder: SessionFolder) -> [Told] {
        (try? Data(contentsOf: folder.told)).flatMap { try? JSONDecoder().decode([Told].self, from: $0) } ?? []
    }
}

/// What the app knew at the first tap.
private struct StartNote: Codable {
    var at: Date
    var again: Bug?

    func write(_ folder: SessionFolder) throws { try MothJSON.encode(self).write(to: folder.start, options: .atomic) }

    static func read(_ folder: SessionFolder) -> StartNote? {
        (try? Data(contentsOf: folder.start)).flatMap { try? MothJSON.decode(StartNote.self, from: $0) }
    }
}
