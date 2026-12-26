import MothCore
import Observation
import SwiftUI

/// What the whole app shares: the bugs, the recorder, and where you are.
@MainActor @Observable final class MothModel {
    let services: Services
    var path = NavigationPath()
    var toast: Toast?
    /// How the editor leaves the screen: up and away when sent, down when deleted.
    var leaving = Leaving.deleted

    enum Leaving { case sent, deleted }

    init(services: Services) { self.services = services }

    var store: any BugStore { services.store }
    var recorder: any Recorder { services.recorder }

    /// One card per bug. After Still broken two issues belong to one bug, and only the newest is asked about.
    var bugs: [Bug] {
        let replaced = Set(store.bugs.compactMap(\.again))
        return store.bugs.filter { !replaced.contains($0.id) || $0.id == 0 }.sorted { $0.recordedAt > $1.recordedAt }
    }

    /// Apps to pick from: the ones he records most first.
    var apps: [String] {
        let known = ["delune", "Shutta", "Currents", "Flutio"]
        let used = Dictionary(grouping: store.bugs, by: \.app).mapValues(\.count)
        let extra = used.keys.filter { !known.contains($0) }.sorted()
        return (known + extra).sorted { used[$0, default: 0] > used[$1, default: 0] }
    }

    func record(again bug: Bug? = nil) {
        Task { await recorder.listen(again: bug) }
    }

    /// Between pressing Send and the store having its own copy.
    private(set) var handingOver = false

    func send(_ recording: Recording, video: URL) {
        leaving = .sent
        handingOver = true
        // The editor closes at once. A failed upload shows on the bug itself, with a way to retry.
        Task {
            await Thumbs.shared.make(for: recording.bug.localID, video: video, at: recording.moment)
            let sending = Task { try await store.send(recording, video: video) }
            guard await listed(recording.bug.localID) else {
                // The store never took it. Keep the editor open: this is the only copy.
                handingOver = false
                toast = Toast(kind: .trouble, text: "Not sent")
                return
            }
            handingOver = false
            recorder.discard()
            path = NavigationPath()
            do {
                try await sending.value
                toast = Toast(kind: .sent, text: "Sent")
            } catch {
                toast = Toast(kind: .trouble, text: "Not sent")
            }
        }
    }

    func resend(_ bug: Bug) async {
        do {
            let (recording, video) = try await store.recording(for: bug)
            try await store.send(recording, video: video)
            toast = Toast(kind: .sent, text: "Sent")
        } catch {
            toast = Toast(kind: .trouble, text: "Not sent")
        }
    }

    func delete() {
        leaving = .deleted
        Task {
            recorder.discard()
            toast = Toast(kind: .deleted, text: "Deleted")
        }
    }

    func works(_ bug: Bug) async -> Bool {
        do {
            try await store.works(bug)
            toast = Toast(kind: .done, text: "Done")
            return true
        } catch {
            toast = Toast(kind: .trouble, text: "Try again")
            return false
        }
    }

    /// The store takes its own copy of the video before it lists the bug, so wait for that before letting go of ours.
    private func listed(_ id: UUID) async -> Bool {
        for _ in 0..<100 {
            if store.bugs.contains(where: { $0.localID == id }) { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}

extension BugState {
    var title: LocalizedStringKey {
        switch self {
        case .draft: "Not sent"
        case .sending: "Sending"
        case .sent: "Sent"
        case .fixing: "Fixing"
        case .fixed: "Fixed"
        case .done: "Done"
        }
    }
}

extension Fix {
    /// "Fixed in build 58", or just "Fixed" when the build isn't known.
    var headline: LocalizedStringKey {
        if let build { "Fixed in build \(build)" } else { "Fixed" }
    }
}
