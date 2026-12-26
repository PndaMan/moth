import ActivityKit
import Foundation

/// Keeps the Live Activity going: his voice as bars, the clock, and how far it is.
@MainActor final class LiveWave {
    private var activity: Activity<MothActivity>?
    private var state = MothActivity.ContentState(stage: .listening, since: .now, wave: [Float](repeating: 0, count: MothActivity.bars))
    private var beat: Task<Void, Never>?
    private var loudest: Float = 0

    func start() {
        // One left over from a crash would sit there for hours.
        for old in Activity<MothActivity>.activities { Task { await old.end(nil, dismissalPolicy: .immediate) } }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(attributes: MothActivity(), content: .init(state: state, staleDate: nil))
        beat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                await self?.tick()
            }
        }
    }

    func hear(_ level: Float) { loudest = max(loudest, level) }

    func show(_ stage: MothActivity.ContentState.Stage, since: Date? = nil) {
        state.stage = stage
        if let since { state.since = since }
        if stage == .finishing || stage == .ready { beat?.cancel() }
        let state = state, activity = activity
        Task { await activity?.update(.init(state: state, staleDate: nil)) }
    }

    /// Leaves "Ready" up for a while if he's elsewhere; otherwise it goes at once.
    func end(ready: Bool) {
        beat?.cancel()
        if ready { state.stage = .ready }
        let state = state, activity = activity
        self.activity = nil
        Task { await activity?.end(.init(state: state, staleDate: nil), dismissalPolicy: ready ? .after(.now + 15 * 60) : .immediate) }
    }

    private func tick() async {
        state.wave = Array((state.wave + [loudest]).suffix(MothActivity.bars))
        loudest = 0
        await activity?.update(.init(state: state, staleDate: nil))
    }
}
