import Foundation
import MothCore
import Observation
import Security
import UIKit

/// His bugs, on GitHub and on this phone.
@MainActor @Observable final class GitHubStore: BugStore {
    static let shared = GitHubStore()
    private static let file = "list.json"

    private(set) var bugs: [Bug] = []
    /// One plain sentence when the last refresh didn't work.
    private(set) var problem: String?
    /// 0...1 for a bug on its way, by `localID`.
    private(set) var progress: [UUID: Double] = [:]

    /// Why a bug didn't get through, by `localID`. It's still here and can be sent again.
    private(set) var failed: [UUID: String] = [:]

    var isConnected: Bool { token != nil }
    private var token: String?

    @ObservationIgnored private let drafts: Drafts
    @ObservationIgnored private let films: Films
    @ObservationIgnored private let transport: any Transport
    @ObservationIgnored private var remote = BugList()
    @ObservationIgnored private var sending: [UUID: (edit: Edit, work: Task<Void, any Error>)] = [:]
    @ObservationIgnored private var isRetrying = false
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// Renames go out one after another, so the last one is the last to arrive.
    @ObservationIgnored private var renaming: [Int: Task<Void, any Error>] = [:]
    /// The name GitHub had before he began.
    @ObservationIgnored private var oldNames: [Int: (title: String?, by: TitleSource?)] = [:]

    init(drafts: Drafts = Drafts(), films: Films = Films(), transport: any Transport = URLSessionTransport(), token: String? = TokenVault.read()) {
        self.drafts = drafts
        self.films = films
        self.transport = transport
        self.token = token
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification).map({ _ in () }) {
                self?.retry()
            }
        }
        // The phone found a better title for a recording that waits here.
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: Drafts.named).map({ _ in () }) { self?.show() }
        }
        // The list from last time, so the app never opens empty.
        if let data = try? Data(contentsOf: drafts.root.appending(path: Self.file)), let saved = try? MothJSON.decode(BugList.self, from: data) { remote = saved }
        show()
    }

    private var github: GitHub {
        let token = token
        return GitHub(transport: transport) { token }
    }

    /// Checks the token against the bug repository before keeping it.
    func connect(token: String) async throws {
        let clean = token.trimmingCharacters(in: .whitespacesAndNewlines)
        try await GitHub(transport: transport) { clean }.check()
        try TokenVault.save(clean)
        self.token = clean
        // One that still runs has the old token.
        await reading?.value
        await refresh()
    }

    func disconnect() {
        TokenVault.remove()
        token = nil
    }

    /// Reads what's new. Older bugs come in page by page the first time, and `bugs` grows with each.
    func refresh() async {
        if let reading { return await reading.value }
        let work = Task { await read() }
        reading = work
        await work.value
        reading = nil
    }

    private func read() async {
        if Choices.keepDays > 0 { films.clean(olderThan: Choices.keepDays) }
        defer { show() }
        guard token != nil else { return }
        defer { retry() }
        do {
            try await github.read(after: remote) { [weak self] page in
                self?.remote.take(page)
                self?.show()
            }
            problem = nil
            save()
            await catchUp()
        } catch let error as GitHubError {
            problem = error.sentence
        } catch is CancellationError {
        } catch {
            problem = "No connection."
        }
    }

    func recording(for bug: Bug) async throws -> (Recording, URL) {
        if let draft = drafts.load(bug.localID), bug.state == .draft || bug.state == .sending { return (draft, drafts.video(bug.localID)) }
        var recording: Recording
        if let saved = films.load(bug.id) { recording = saved } else {
            recording = try await github.recording(for: bug.id, video: films.video(bug.id))
            films.save(recording, number: bug.id)
        }
        // The file keeps the name it was sent with.
        (recording.bug.title, recording.bug.titleBy) = (bug.title, bug.titleBy)
        return (recording, films.video(bug.id))
    }

    /// Burns the edit in and sends it. If it fails, it stays as a draft with its edit, and sending again goes on where
    /// it stopped. Sending a bug that's on its way with another edit replaces it, so what he hid last stays hidden.
    func send(_ recording: Recording, video: URL) async throws {
        let id = recording.bug.localID
        while let old = sending[id] {
            if old.edit == recording.edit { return }
            old.work.cancel()
            _ = await old.work.result
        }
        var draft = recording
        let saved = drafts.load(id)?.bug
        draft.bug.id = max(draft.bug.id, saved?.id ?? 0)
        // The phone may have found a better name since the editor opened. One he gave there is the newest there is.
        if draft.bug.titleBy != .him, let saved, saved.title != nil { (draft.bug.title, draft.bug.titleBy) = (saved.title, saved.titleBy) }
        draft.bug.state = .draft
        if video.standardizedFileURL != drafts.video(id).standardizedFileURL {
            try drafts.make(id)
            try? FileManager.default.removeItem(at: drafts.video(id))
            try FileManager.default.copyItem(at: video, to: drafts.video(id))
        }
        try drafts.save(draft)
        drafts.setWantsSending(id)
        // His edit is safe, and it goes out by itself once he has connected GitHub.
        guard token != nil else {
            show()
            throw GitHubError.signedOut
        }
        progress[id] = 0
        failed[id] = nil
        show()
        let ready = draft, mayExist = drafts.hasTried(id)
        drafts.setTried(id)
        let work = Task { try await push(ready, mayExist: mayExist) }
        sending[id] = (ready.edit, work)
        let result = await work.result
        sending[id] = nil
        progress[id] = nil
        if case .failure(let error) = result, !(error is CancellationError), (error as? URLError)?.code != .cancelled {
            failed[id] = (error as? GitHubError)?.sentence ?? (error is URLError ? "No connection." : "Moth couldn’t make the video.")
        }
        show()
        try result.get()
    }

    /// He opened a bug that hasn't got through, to change it: nothing goes out until he presses Send again.
    func hold(_ bug: Bug) {
        drafts.setWantsSending(bug.localID, false)
        sending[bug.localID]?.work.cancel()
    }

    /// Goes on with what he sent before the phone was put away or the connection was gone.
    func retry() {
        guard token != nil, !isRetrying else { return }
        let waiting = drafts.all().map(\.bug.localID).filter { drafts.wantsSending($0) && sending[$0] == nil }
        guard !waiting.isEmpty else { return }
        isRetrying = true
        Task {
            defer { isRetrying = false }
            // Making the videos is work, so first see whether they can go anywhere.
            guard (try? await github.check()) != nil else { return }
            for id in waiting {
                guard drafts.wantsSending(id), sending[id] == nil, let draft = drafts.load(id) else { continue }
                try? await send(draft, video: drafts.video(id))
            }
        }
    }

    /// The picture of the fixed screen, fetched once.
    func after(for bug: Bug) async throws -> URL? {
        guard let fix = bug.fix, fix.after != nil else { return nil }
        let place = films.picture(bug.id)
        if FileManager.default.fileExists(atPath: place.path()) { return place }
        return try await github.picture(of: fix, to: place)
    }

    private func push(_ draft: Recording, mayExist: Bool) async throws {
        let id = draft.bug.localID
        // He sends it and puts the phone away.
        let background = BackgroundTime()
        defer { background.end() }
        let film = drafts.export(id), drafts = drafts
        if !drafts.isExported(id, as: draft.edit) {
            drafts.setExported(id, as: nil)
            try await Exporter.export(drafts.video(id), edit: draft.edit, to: film) { [weak self] done in
                Task { @MainActor in if self?.progress[id] != nil { self?.progress[id] = done * 0.6 } }
            }
            drafts.setExported(id, as: draft.edit)
        }
        progress[id] = 0.6
        try Task.checkCancellation()
        let arrived = try await github.send(draft, video: film, mayExist: mayExist) { number in
            await MainActor.run {
                guard var copy = drafts.load(id) else { return }
                copy.bug.id = number
                try? drafts.save(copy)
            }
        }
        // From here to the end nothing waits, so nothing he does can fall between the draft and the list.
        progress[id] = 1
        let number = arrived.number, now = drafts.load(id)?.bug
        var sent = Sanitizer.recording(draft.burned())
        sent.bug.id = number
        sent.bug.state = .sent
        try? FileManager.default.removeItem(at: films.video(number))
        if (try? FileManager.default.moveItem(at: film, to: films.video(number))) != nil { films.save(sent, number: number) }
        drafts.remove(id)
        remote.add(sent.bug, at: arrived.at)
        // He gave it another name while it was on its way.
        if let now, now.titleBy == .him, let title = now.title, title != sent.bug.title || sent.bug.titleBy != .him {
            remote.rename(number, to: title)
            Task { await catchUp() }
        }
        if let again = sent.bug.again { remote.change(again) { ($0.state, $0.fix) = (.sent, nil) } }
        save()
    }

    func works(_ bug: Bug) async throws {
        remote.change(bug.id, at: try await github.close(bug.id)) { $0.state = .done }
        // The recordings before this one are the same bug.
        var older = bug.again
        while let number = older, let next = remote[number], next.state != .done {
            remote.change(number, at: try await github.close(number)) { $0.state = .done }
            older = next.again
        }
        save()
        show()
    }

    func rename(_ bug: Bug, to title: String) async throws {
        guard let title = Title.typed(Sanitizer.text(title)) else { return }
        if var draft = drafts.load(bug.localID) {
            (draft.bug.title, draft.bug.titleBy) = (title, .him)
            try drafts.save(draft)
            return show()
        }
        // The list has the number: `bug` may be from before it was sent.
        guard let old = remote.bugs.first(where: { $0.localID == bug.localID }), old.title != title || old.titleBy != .him else { return }
        let number = old.id
        if remote.renamed[number] == nil { oldNames[number] = (old.title, old.titleBy) }
        remote.rename(number, to: title)
        save()
        show()
        do {
            try await deliverName(number)
        } catch {
            // Unless he has already typed the next one.
            if remote.renamed[number] == title {
                remote.settleName(number, back: oldNames[number])
                save()
                show()
            }
            throw error
        }
    }

    private func deliverName(_ number: Int) async throws {
        let before = renaming[number]
        let work = Task {
            _ = await before?.result
            while let title = remote.renamed[number] {
                let at = try await github.rename(number, to: title, by: .him)
                oldNames[number] = (title, .him)
                if remote.renamed[number] == title { remote.settleName(number, at: at) }
            }
            save()
        }
        renaming[number] = work
        try await work.value
    }

    /// What he did here and GitHub hasn't heard of yet.
    private func catchUp() async {
        for number in remote.leaving {
            if let at = try? await github.dismiss(number) { remote.remove(number, at: at) }
        }
        for number in remote.renamed.keys { try? await deliverName(number) }
        save()
        show()
    }

    func delete(_ bug: Bug) async throws {
        if drafts.load(bug.localID) != nil { return await forget(bug.localID) }
        guard bug.id > 0 else { return }
        // The recordings before this one are the same bug, and would turn up in its place.
        var chain = [bug.id]
        while let older = remote[chain[0]]?.again, !chain.contains(older) { chain.insert(older, at: 0) }
        for number in chain {
            remote.remove(number, at: try await github.dismiss(number))
            films.remove(number)
        }
        save()
        show()
    }

    /// Throws away a recording that was never sent.
    func remove(_ bug: Bug) {
        guard bug.state == .draft else { return }
        Task { await forget(bug.localID) }
    }

    /// A draft always goes at once. What GitHub already has of it follows when it can.
    private func forget(_ id: UUID) async {
        let mayBeThere = drafts.hasTried(id)
        drafts.setWantsSending(id, false)
        sending[id]?.work.cancel()
        _ = await sending[id]?.work.result
        // The number it has now: it may have got through just before it was stopped.
        let number = max(drafts.load(id)?.bug.id ?? 0, remote.bugs.first { $0.localID == id }?.id ?? 0)
        drafts.remove(id)
        failed[id] = nil
        if mayBeThere || number > 0 { remote.drop(id, number: number) }
        if number > 0 { films.remove(number) }
        save()
        show()
        guard mayBeThere || number > 0, token != nil else { return }
        Task { number > 0 ? await catchUp() : await refresh() }
    }

    private func save() {
        if let data = try? MothJSON.encode(remote, pretty: false) { drafts.write(data, as: Self.file) }
    }

    private func show() {
        let waiting = drafts.all().map { recording -> Bug in
            var bug = recording.bug
            bug.state = progress[bug.localID] == nil ? .draft : .sending
            return bug
        }
        let local = Set(waiting.map(\.localID))
        // An issue whose upload broke off is still a draft here, not a second card.
        // And a bug he recorded again shows once, as the newest recording.
        let recordedAgain = Set((waiting + remote.bugs).compactMap(\.again))
        bugs = waiting + remote.bugs.filter { !local.contains($0.localID) && !recordedAgain.contains($0.id) }
    }
}

/// The GitHub token, in the Keychain of Moth alone and never in a backup.
enum TokenVault {
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.pndaman.moth.github", kSecAttrAccount: "token"]
    }

    static func read() -> String? {
        var item: CFTypeRef?
        guard SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ token: String) throws {
        remove()
        // No group is named, so it goes to the first one Moth is entitled to: its own, not the one shared with his other apps.
        let status = SecItemAdd(query.merging([
            kSecValueData: Data(token.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 } as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    static func remove() { SecItemDelete(query as CFDictionary) }
}
