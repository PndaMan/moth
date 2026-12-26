import Foundation
import MothCore

extension Services {
    static func live() -> Services {
        let store = GitHubStore.shared, recorder = MothRecorder.shared
        return Services(
            store: store,
            recorder: recorder,
            github: store,
            appsWithLogs: { ["delune"] },
            letGo: { recorder.clear() },
            remove: { store.remove($0) },
            hold: { store.hold($0) },
            progress: { store.progress[$0.localID] },
            problem: { store.problem },
            after: { try? await store.after(for: $0) },
            open: { recorder.open($0) }
        )
    }
}

extension GitHubStore: GitHubLink {
    var repo: String? { isConnected ? "PndaMan/moth-bugs" : nil }
}
