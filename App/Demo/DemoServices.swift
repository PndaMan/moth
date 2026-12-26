#if DEBUG
import MothCore
import Observation
import SwiftUI

// Made-up bugs and a pretend recorder, so every screen runs with no network, no token and no real recording.
// Start it with the launch argument -demo. Add -screen <name> to open one screen for a picture.

extension Services {
    static func demo(_ mood: DemoStore.Mood = .normal, phase: RecorderPhase = .idle, connected: Bool = true) -> Services {
        let recorder = DemoRecorder(phase: phase)
        return Services(
            store: DemoStore(mood),
            recorder: recorder,
            github: DemoGitHub(connected: connected),
            startButton: {
                AnyView(Button("Start") { recorder.begin() }.buttonStyle(.main))
            },
            appsWithLogs: { ["delune"] }
        )
    }
}

struct DemoError: LocalizedError {
    var errorDescription: String? { "That token can’t open moth-bugs" }
}

@MainActor @Observable final class DemoStore: BugStore {
    enum Mood { case normal, empty, slow, broken }
    let mood: Mood
    private(set) var bugs: [Bug]
    private var kept: [UUID: (Recording, URL)] = [:]

    init(_ mood: Mood) {
        self.mood = mood
        bugs = mood == .empty ? [] : Demo.all.map(\.recording.bug)
        for clip in Demo.all { kept[clip.recording.bug.localID] = (clip.recording, clip.url) }
    }

    func refresh() async { try? await Task.sleep(for: .milliseconds(300)) }

    func recording(for bug: Bug) async throws -> (Recording, URL) {
        switch mood {
        case .slow: try await Task.sleep(for: .seconds(600))
        case .broken: throw DemoError()
        default: break
        }
        guard let found = kept[bug.localID] else { throw DemoError() }
        return found
    }

    func send(_ recording: Recording, video: URL) async throws {
        var sending = recording
        sending.bug.state = .sending
        kept[recording.bug.localID] = (sending, video)
        if let index = bugs.firstIndex(where: { $0.localID == recording.bug.localID }) {
            bugs[index] = sending.bug
        } else {
            bugs.insert(sending.bug, at: 0)
        }
        try await Task.sleep(for: .seconds(1.2))
        change(recording.bug) { bug in
            bug.state = mood == .broken ? .draft : .sent
            if mood != .broken { bug.id = 40 }
        }
        if mood == .broken { throw DemoError() }
    }

    func works(_ bug: Bug) async throws {
        try await Task.sleep(for: .milliseconds(250))
        if mood == .broken { throw DemoError() }
        change(bug) { $0.state = .done }
    }

    private func change(_ bug: Bug, _ edit: (inout Bug) -> Void) {
        guard let index = bugs.firstIndex(where: { $0.localID == bug.localID }) else { return }
        edit(&bugs[index])
    }
}

@MainActor @Observable final class DemoRecorder: Recorder {
    private(set) var phase: RecorderPhase
    private(set) var level: Float = 0
    @ObservationIgnored private var voice: Task<Void, Never>?

    init(phase: RecorderPhase) {
        self.phase = phase
        speak()
    }

    func listen(again bug: Bug?) async {
        phase = .listening
        speak()
    }

    func begin() { phase = .recording(since: .now) }

    func stop() async {
        phase = .finishing
        try? await Task.sleep(for: .seconds(1.1))
        phase = .ready(Demo.fresh.recording, Demo.fresh.url)
        voice?.cancel()
    }

    func discard() {
        phase = .idle
        voice?.cancel()
    }

    /// Something shaped like talking: bursts of syllables with breaths between.
    private func speak() {
        voice?.cancel()
        voice = Task { [weak self] in
            var beat = 0.0
            while !Task.isCancelled {
                beat += 0.055
                let talking = sin(beat * 1.3) > -0.45
                self?.level = talking ? Float(0.25 + 0.6 * abs(sin(beat * 7.1)) * abs(cos(beat * 2.3))) : 0.03
                try? await Task.sleep(for: .milliseconds(55))
            }
        }
    }
}

@MainActor @Observable final class DemoGitHub: GitHubLink {
    private(set) var repo: String?
    init(connected: Bool) { repo = connected ? "PndaMan/moth-bugs" : nil }

    func connect(token: String) async throws {
        try await Task.sleep(for: .seconds(0.8))
        guard token.hasPrefix("github_pat_") else { throw DemoError() }
        repo = "PndaMan/moth-bugs"
    }

    func disconnect() { repo = nil }
}
#endif
