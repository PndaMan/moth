import ActivityKit
import Foundation

/// Keeps the Live Activity going: his voice as bars, the clock, and how far it is.
@MainActor final class LiveWave {
    /// The activity's own object can't cross to where it updates, so its id stands in.
    private var activity: String?
    private var state = MothActivity.ContentState(stage: .listening, since: .now, wave: [Float](repeating: 0, count: MothActivity.bars))
    private var beat: Task<Void, Never>?
    private var loudest: Float = 0

    func start() {
        Self.clear()
        request()
        beat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                // Cancelled in its sleep: one more tick would put up an activity nobody ends.
                guard !Task.isCancelled else { return }
                await self?.tick()
            }
        }
    }

    /// One left over from a crash would sit there for hours.
    static func clear() {
        for old in Activity<MothActivity>.activities.map(\.id) { Task { await end(old, nil, .immediate) } }
    }

    private func request() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(attributes: MothActivity(), content: .init(state: state, staleDate: nil)).id
    }

    func hear(_ level: Float) { loudest = max(loudest, level) }

    /// Whether Moth has the microphone right now.
    var isHearing: @MainActor () -> Bool = { true }

    func show(_ stage: MothActivity.ContentState.Stage, since: Date? = nil) {
        state.stage = stage
        if let since { state.since = since }
        if stage == .finishing || stage == .ready { beat?.cancel() }
        let state = state, activity = activity
        Task { await Self.update(activity, state) }
    }

    /// Leaves "Ready" up for a while if he's elsewhere; otherwise it goes at once.
    func end(ready: Bool) {
        beat?.cancel()
        if ready { state.stage = .ready }
        let state = state, activity = activity
        self.activity = nil
        Task { await Self.end(activity, state, ready ? .after(.now + 15 * 60) : .immediate) }
    }

    private func tick() async {
        state.wave = Array((state.wave + [loudest]).suffix(MothActivity.bars))
        loudest = 0
        state.deaf = !isHearing()
        // Opened from Control Center, the app may not have been in front yet when it first asked.
        if activity == nil { request() }
        await Self.update(activity, state)
    }

    private nonisolated static func update(_ id: String?, _ state: MothActivity.ContentState) async {
        await Activity<MothActivity>.activities.first { $0.id == id }?.update(.init(state: state, staleDate: nil))
    }

    private nonisolated static func end(_ id: String?, _ state: MothActivity.ContentState?, _ policy: ActivityUIDismissalPolicy) async {
        await Activity<MothActivity>.activities.first { $0.id == id }?.end(state.map { .init(state: $0, staleDate: nil) }, dismissalPolicy: policy)
    }
}
