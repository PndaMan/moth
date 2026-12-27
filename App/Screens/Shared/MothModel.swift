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

    /// Shows the GitHub steps: a bug had nowhere to go.
    var connecting = false

    enum Leaving { case sent, deleted }

    /// The bug whose title or whose life is being asked about.
    var renaming: Bug?
    var removing: Bug?

    /// A recording that waited unsent, open in the editor again.
    private(set) var draft: Draft?
    struct Draft { var recording: Recording; var video: URL }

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
            await Stills.shared.make(recording, video: video)
            let sending = Task { try await store.send(recording, video: video) }
            guard await listed(recording.bug.localID) else {
                // The store never took it. Keep the editor open: this is the only copy.
                handingOver = false
                toast = Toast(kind: .trouble, text: "Not sent")
                return
            }
            handingOver = false
            close(recording)
            path = NavigationPath()
            do {
                try await sending.value
                toast = Toast(kind: .sent, text: "Sent")
            } catch {
                notSent(error)
            }
        }
    }

    func resend(_ bug: Bug) async {
        do {
            let (recording, video) = try await store.recording(for: bug)
            try await store.send(recording, video: video)
            toast = Toast(kind: .sent, text: "Sent")
        } catch {
            notSent(error)
        }
    }

    private func notSent(_ error: any Error) {
        // Stopped because he opened it to change it.
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        toast = Toast(kind: .trouble, text: "Not sent")
        if let error = error as? GitHubError, error == .signedOut || error == .noAccess { connecting = true }
    }

    /// Opens an unsent recording in the editor.
    func edit(_ bug: Bug) {
        // First, or the version without what he is about to hide could still go out.
        services.hold(bug)
        Task {
            guard let (recording, video) = try? await store.recording(for: bug) else {
                toast = Toast(kind: .trouble, text: "Can’t open it")
                return
            }
            draft = Draft(recording: recording, video: video)
        }
    }

    /// Puts the editor away. The recording itself stays with the store.
    private func close(_ recording: Recording) {
        if draft?.recording.bug.localID == recording.bug.localID { draft = nil } else { services.letGo() }
    }

    func delete(_ recording: Recording) {
        leaving = .deleted
        Task {
            if draft?.recording.bug.localID == recording.bug.localID {
                services.remove(recording.bug)
                draft = nil
            } else {
                recorder.discard()
            }
            toast = Toast(kind: .deleted, text: "Deleted")
        }
    }

    func rename(_ bug: Bug, to title: String) {
        let title = String(title.trimmed.prefix(Title.longest)).trimmed
        guard !title.isEmpty, title != bug.name else { return }
        Task {
            do { try await store.rename(bug, to: title) } catch { toast = Toast(kind: .trouble, text: "Not renamed") }
        }
    }

    func remove(_ bug: Bug) {
        Task {
            do {
                try await store.remove(bug)
                toast = Toast(kind: .deleted, text: "Deleted")
            } catch {
                toast = Toast(kind: .trouble, text: "Not deleted")
            }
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

    /// The store takes its own copy before it says the bug is on its way, so wait for that before letting go of ours.
    /// A send that failed at once leaves a draft, and that's a copy too.
    private func listed(_ id: UUID) async -> Bool {
        for step in 0..<100 {
            if store.bugs.contains(where: { $0.localID == id && ($0.state != .draft || step > 10) }) { return true }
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
