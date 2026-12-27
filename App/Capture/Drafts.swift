import Foundation
import MothCore

/// Recordings that aren't on GitHub yet, and films of those that are. Everything stays on this phone.
struct Drafts: Sendable {
    let root: URL

    init(root: URL? = nil) {
        self.root = root ?? URL.applicationSupportDirectory.appending(path: "Bugs", directoryHint: .isDirectory)
    }

    private func folder(_ id: UUID) -> URL { root.appending(path: id.uuidString, directoryHint: .isDirectory) }
    private func json(_ id: UUID) -> URL { folder(id).appending(path: "recording.json") }
    /// The film as recorded, before any edit.
    func video(_ id: UUID) -> URL { folder(id).appending(path: "video.mov") }
    func export(_ id: UUID) -> URL { folder(id).appending(path: "export.mp4") }

    func make(_ id: UUID) throws {
        try FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
        guardRoot()
    }

    private func guardRoot() {
        // Films are large, and may show anything: not in the backup.
        var root = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? root.setResourceValues(values)
    }

    /// Something about all bugs, beside the drafts.
    func write(_ data: Data, as name: String) {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        guardRoot()
        try? data.write(to: root.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func save(_ recording: Recording) throws {
        try make(recording.bug.localID)
        try MothJSON.encode(recording).write(to: json(recording.bug.localID), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func load(_ id: UUID) -> Recording? {
        guard let data = try? Data(contentsOf: json(id)), let recording = try? MothJSON.decode(Recording.self, from: data),
              FileManager.default.fileExists(atPath: video(id).path()) else { return nil }
        return recording
    }

    /// Tells the list that a recording got its title later.
    static let named = Notification.Name("MothDraftNamed")

    /// The phone's title came after the recording was saved. Too late if he wrote one or has sent it already.
    @MainActor func name(_ id: UUID, _ title: String) {
        guard var recording = load(id), recording.bug.titleBy != .him, recording.bug.title != title, !wantsSending(id) else { return }
        (recording.bug.title, recording.bug.titleBy) = (title, .phone)
        guard (try? save(recording)) != nil else { return }
        NotificationCenter.default.post(name: Self.named, object: nil)
    }

    /// Newest first.
    func all() -> [Recording] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path())) ?? []
        return names.compactMap(UUID.init).compactMap(load).sorted { $0.bug.recordedAt > $1.bug.recordedAt }
    }

    /// He pressed Send, and it hasn't got through yet.
    private func mark(_ id: UUID) -> URL { folder(id).appending(path: "send") }
    func wantsSending(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: mark(id).path()) }
    func setWantsSending(_ id: UUID, _ wants: Bool = true) {
        if wants { try? Data().write(to: mark(id)) } else { try? FileManager.default.removeItem(at: mark(id)) }
    }

    /// Something of it may be on GitHub already, even if no answer ever came.
    private func trace(_ id: UUID) -> URL { folder(id).appending(path: "tried") }
    func hasTried(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: trace(id).path()) }
    func setTried(_ id: UUID) { try? Data().write(to: trace(id)) }

    /// The edit that `export.mp4` holds, once it's whole.
    private func exported(_ id: UUID) -> URL { folder(id).appending(path: "export.json") }
    func isExported(_ id: UUID, as edit: Edit) -> Bool {
        guard FileManager.default.fileExists(atPath: export(id).path()), let data = try? Data(contentsOf: exported(id)) else { return false }
        return (try? MothJSON.decode(Edit.self, from: data)) == edit
    }
    func setExported(_ id: UUID, as edit: Edit?) {
        try? FileManager.default.removeItem(at: exported(id))
        if let edit { try? MothJSON.encode(edit).write(to: exported(id), options: .atomic) }
    }

    func remove(_ id: UUID) { try? FileManager.default.removeItem(at: folder(id)) }
}

/// Films fetched from GitHub or just sent, so a bug opens at once.
struct Films: Sendable {
    let root: URL

    init(root: URL? = nil) {
        self.root = root ?? URL.cachesDirectory.appending(path: "Films", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: self.root, withIntermediateDirectories: true)
    }

    func video(_ number: Int) -> URL { root.appending(path: "bug-\(number).mp4") }
    func picture(_ number: Int) -> URL { root.appending(path: "bug-\(number)-after.png") }
    private func json(_ number: Int) -> URL { root.appending(path: "bug-\(number).json") }

    func load(_ number: Int) -> Recording? {
        guard FileManager.default.fileExists(atPath: video(number).path()), let data = try? Data(contentsOf: json(number)) else { return nil }
        return try? MothJSON.decode(Recording.self, from: data)
    }

    func save(_ recording: Recording, number: Int) {
        try? MothJSON.encode(recording).write(to: json(number), options: .atomic)
    }

    func remove(_ number: Int) {
        for file in [video(number), picture(number), json(number)] { try? FileManager.default.removeItem(at: file) }
    }

    func clean(olderThan days: Int) {
        let limit = Date(timeIntervalSinceNow: -Double(days) * 86_400)
        let files = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files {
            if let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, date < limit {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }
}
