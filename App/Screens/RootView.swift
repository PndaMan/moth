import MothCore
import SwiftUI

/// Decides what you see: the bugs, or whatever the recorder is doing right now.
struct RootView: View {
    @Bindable var model: MothModel
    @AppStorage(Keep.ready, store: Keep.defaults) private var ready = false

    var body: some View {
        ZStack {
            if ready {
                home.transition(.opacity)
                recorder
            } else {
                SetupView { withAnimation(.smooth) { ready = true } }
                    .transition(.asymmetric(insertion: .identity, removal: .opacity.combined(with: .scale(scale: 1.06))))
            }
        }
        .toast($model.toast)
        .environment(model)
        .preferredColorScheme(.dark)
        .tint(.lime)
    }

    private var home: some View {
        NavigationStack(path: $model.path) {
            BugsView()
                .navigationDestination(for: Bug.self) { BugPage(bug: $0) }
                .navigationDestination(for: Place.self) { _ in SettingsView() }
        }
        .accessibilityHidden(busy)
    }

    @ViewBuilder private var recorder: some View {
        ZStack {
            switch model.recorder.phase {
            case .idle:
                EmptyView()
            case .listening:
                ListeningView().transition(.opacity)
            case .recording(let since):
                RecordingView(since: since).transition(.opacity)
            case .finishing:
                RecordingView(since: nil).transition(.opacity)
            case .ready(let recording, let url):
                EditorView(recording: recording, video: url)
                    .id(recording.bug.localID)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.04)),
                                            removal: model.leaving == .sent ? .flyAway : .move(edge: .bottom).combined(with: .opacity)))
            case .failed(let reason):
                RecordFailedView(reason: reason).transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.4), value: stage)
    }

    private var busy: Bool { stage != 0 }

    private var stage: Int {
        switch model.recorder.phase {
        case .idle: 0
        case .listening: 1
        case .recording: 2
        case .finishing: 3
        case .ready: 4
        case .failed: 5
        }
    }
}

/// Places in the app that aren't a bug.
enum Place: Hashable { case settings }

private struct FlyAway: ViewModifier {
    var gone: Double

    func body(content: Content) -> some View {
        content
            .clipShape(.rect(cornerRadius: 56 * gone, style: .continuous))
            .scaleEffect(1 - 0.72 * gone)
            .offset(y: -560 * gone)
            .opacity(1 - gone * gone)
            .ignoresSafeArea()
    }
}

extension AnyTransition {
    /// The video shrinks and flies up to where "Sent" then shows.
    static var flyAway: AnyTransition {
        .modifier(active: FlyAway(gone: 1), identity: FlyAway(gone: 0))
    }
}
