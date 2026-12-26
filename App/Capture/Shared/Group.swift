import Foundation

/// The folder the app and its two extensions share.
enum MothGroup {
    static var id: String { Bundle.main.object(forInfoDictionaryKey: "MothAppGroup") as? String ?? "" }

    /// nil when the App Group isn't registered or the build isn't signed for it.
    static var container: URL? {
        id.isEmpty ? nil : FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
}

/// What he chose in Settings. The screens write it.
enum Choices {
    static var store: UserDefaults { MothGroup.container == nil ? .standard : UserDefaults(suiteName: MothGroup.id) ?? .standard }

    /// The language he speaks, or nil if he never chose.
    static var language: Locale? { store.string(forKey: "language").map(Locale.init(identifier:)) }
    /// How long films stay on the phone. 0 is for good.
    static var keepDays: Int { store.object(forKey: "keepDays") as? Int ?? 30 }
}

/// Where one recording's pieces live while it's being made. Each file has one writer.
struct SessionFolder: Sendable, Hashable {
    let url: URL

    /// A QuickTime film: only that kind can be read up to its last seconds when the writer was killed.
    var screen: URL { url.appending(path: "screen.mov") }
    /// Stands in for the film if that has no picture. The film itself is never written over.
    var still: URL { url.appending(path: "still.mov") }
    /// Touched every second by the extension while it films. A screen that stands still sends no frames, so the film's
    /// own date says nothing.
    var pulse: URL { url.appending(path: "pulse") }
    var sound: URL { url.appending(path: "sound.m4a") }
    var broadcastVoice: URL { url.appending(path: "broadcast.m4a") }
    /// Written by whoever films the screen.
    var notes: URL { url.appending(path: "screen.json") }
    /// Written by the app: the bug this records again, and when he tapped.
    var start: URL { url.appending(path: "start.json") }

    /// Written by the app: what other apps told it.
    var told: URL { url.appending(path: "told.json") }

    static func create(in root: URL) throws -> SessionFolder {
        let url = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // A recording can finish while the phone is locked, so the files stay writable after the first unlock.
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path())
        return SessionFolder(url: url)
    }

    static func root(in container: URL) -> URL { container.appending(path: "Recordings", directoryHint: .isDirectory) }

    // MARK: The one being recorded

    private struct Current: Codable { var folder: String; var at: Date }
    private static func pointer(in container: URL) -> URL { container.appending(path: "current.json") }

    /// Tells the broadcast extension where to write.
    func makeCurrent(in container: URL) throws {
        try JSONEncoder().encode(Current(folder: url.lastPathComponent, at: .now)).write(to: Self.pointer(in: container), options: .atomic)
    }

    static func clearCurrent(in container: URL) {
        try? FileManager.default.removeItem(at: pointer(in: container))
    }

    /// The recording the app is waiting to film, unless that was so long ago that it must have been left behind.
    static func current(in container: URL, notOlderThan age: TimeInterval = 15 * 60) -> SessionFolder? {
        guard let data = try? Data(contentsOf: pointer(in: container)), let current = try? JSONDecoder().decode(Current.self, from: data),
              abs(current.at.timeIntervalSinceNow) < age else { return nil }
        let folder = root(in: container).appending(path: current.folder, directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: folder.path()) ? SessionFolder(url: folder) : nil
    }

    /// Whether the extension is filming into this folder right now.
    func isFilming(within age: TimeInterval = 4) -> Bool {
        (quietFor ?? .infinity) < age
    }

    /// How long the extension hasn't touched its pulse, or nil if it never did.
    var quietFor: TimeInterval? {
        ((try? FileManager.default.attributesOfItem(atPath: pulse.path())[.modificationDate]) as? Date).map { -$0.timeIntervalSinceNow }
    }

    var age: TimeInterval {
        ((try? FileManager.default.attributesOfItem(atPath: url.path())[.creationDate]) as? Date).map { -$0.timeIntervalSinceNow } ?? .infinity
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}

/// What the film's writer knows about it. Times are on the phone's host clock, like every frame's.
struct ScreenNotes: Codable, Sendable, Hashable {
    struct Span: Codable, Sendable, Hashable { var start, duration: TimeInterval }
    /// An app seen in front, by bundle identifier.
    struct Seen: Codable, Sendable, Hashable { var app: String; var at: TimeInterval }

    var start: TimeInterval = 0
    var duration: TimeInterval = 0
    var finished = false
    /// Only if Apple's sheet had its own microphone on.
    var voice: Span?
    /// What the recorded app played. Its own file on iOS 26, and part of the film on iOS 27.
    var sound: Span?
    var apps: [Seen] = []
    /// One plain sentence.
    var problem: String?

    static func read(_ folder: SessionFolder) -> ScreenNotes? {
        guard let data = try? Data(contentsOf: folder.notes) else { return nil }
        return try? JSONDecoder().decode(ScreenNotes.self, from: data)
    }

    func write(_ folder: SessionFolder) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: folder.notes, options: .atomic)
    }
}
