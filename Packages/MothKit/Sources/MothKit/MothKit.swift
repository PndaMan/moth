import Foundation
import MothCore
import MothWire
import OSLog
#if canImport(UIKit)
import SwiftUI
import UIKit
#endif

/// Gives Moth this app's logs, network calls, screens and taps while the screen is being recorded.
///
///     MothKit.start()
///
/// It does nothing at all unless Moth is on the same phone, signed by the same team: no hook is placed, nothing is
/// kept, nothing is sent. For everyone else who has the app it's one Keychain look-up at launch.
public enum MothKit {
    /// Call once, early.
    /// - Parameters:
    ///   - name: Goes on the bug. Without one it's the last part of the bundle identifier.
    ///   - skipping: `Logger` categories to leave out, for lines that would come twice, like an app's own log of its calls.
    @MainActor public static func start(name: String? = nil, skipping: Set<String> = []) {
        guard Hub.shared.key == nil, let key = LinkKey.read() else { return }
        let bundle = Bundle.main.bundleIdentifier ?? ""
        let facts = Bundle.main.infoDictionary ?? [:]
        let app = LinkApp(
            name: name ?? bundle.split(separator: ".").last.map(String.init) ?? "app", bundle: bundle,
            version: facts["CFBundleShortVersionString"] as? String ?? "", build: facts["CFBundleVersion"] as? String ?? ""
        )
        begin(key: key, app: app, skipping: skipping)
    }

    /// Everything after the key was found. Tests come in here, and say themselves when the screen is recorded.
    @MainActor static func begin(key: Data, app: LinkApp, skipping: Set<String> = [], port: UInt16 = LinkPlace.port, watching: Bool = true) {
        Hub.shared.set(.init(key: key, app: app, skipping: skipping, port: port))
        NetworkWatch.install()
        #if canImport(UIKit)
        TapWatch.install()
        ScreenWatch.install()
        if watching { RecordingWatch.shared.start() }
        #endif
    }

    public enum Level: String, Sendable { case debug, info, warn, error }

    /// A line for the log. `Logger` and `os_log` lines arrive by themselves; this is for anything else.
    public static func log(_ message: @autoclosure () -> String, level: Level = .info) {
        guard Hub.shared.isOn else { return }
        Hub.shared.add(Event(at: LinkPlace.hostTime, kind: .log, title: message(), level: level.rawValue))
    }

    /// The screen that just opened. Screens with a navigation title are noticed by themselves.
    public static func screen(_ name: @autoclosure () -> String) {
        guard Hub.shared.isOn else { return }
        Hub.shared.add(Event(at: LinkPlace.hostTime, kind: .screen, title: name()))
    }

    /// What the server said when a call failed, for calls whose contents MothKit can't see by itself, like those of a
    /// session with its own delegate. Ignored for a call that went well.
    public static func contents(_ data: Data, of response: URLResponse?) {
        guard Hub.shared.isOn, let response = response as? HTTPURLResponse, response.statusCode >= 400 else { return }
        NetworkWatch.keep(data, for: response)
    }
}

#if canImport(UIKit)
extension View {
    /// Names this screen on the bug's timeline.
    public func mothScreen(_ name: String) -> some View {
        onAppear { MothKit.screen(name) }
    }
}
#endif

/// Holds what happened until it's sent, and does the sending.
final class Hub: @unchecked Sendable {
    static let shared = Hub()
    /// If Moth doesn't answer, no more than this waits in memory.
    static let most = 2000

    private let lock = NSLock()
    struct Settings {
        var key: Data
        var app: LinkApp
        var skipping: Set<String>
        var port: UInt16
    }

    private var settings: Settings?
    private var on = false
    /// The log is read a little behind, so its last lines come in after the recording ended.
    private var isClosing = false
    private var waiting: [Event] = []
    private var work: Task<Void, Never>?
    /// Taking secrets out of a long line takes a moment, and the app may be drawing.
    private let cleaning = DispatchQueue(label: "com.pndaman.moth.clean", qos: .utility)
    /// The longest title worth reading. More than the sanitizer keeps, so a secret can't be cut in half unseen.
    static let longest = 4096

    var key: Data? { lock.withLock { settings?.key } }
    /// Whether the screen is being recorded. Everything asks this first.
    var isOn: Bool { lock.withLock { on } }

    func set(_ settings: Settings) { lock.withLock { self.settings = settings } }

    /// Cleans an event here, before anything of it is kept.
    func add(_ event: Event, late: Bool = false) {
        guard lock.withLock({ on || late && isClosing }) else { return }
        cleaning.async { [self] in
            var short = event
            if short.title.utf8.count > Self.longest { short.title = String(short.title.prefix(Self.longest).dropLast(400)) }
            let clean = Sanitizer.event(short)
            lock.withLock {
                guard on || isClosing else { return }
                if waiting.count >= Self.most { waiting.removeFirst(Self.most / 10) }
                waiting.append(clean)
            }
        }
    }

    /// Returns once everything added so far is clean.
    private func settle() async {
        await withCheckedContinuation { done in cleaning.async { done.resume() } }
    }

    func turn(on wanted: Bool) {
        lock.withLock {
            guard on != wanted, let settings else { return }
            on = wanted
            isClosing = !wanted
            if wanted {
                waiting = []
                work?.cancel()
                work = Task.detached(priority: .utility) { [weak self] in await self?.run(settings) }
            }
            // Turned off, the loop sends what's left and ends by itself.
        }
    }

    private func take() -> [Event] {
        lock.withLock {
            defer { waiting = [] }
            return waiting
        }
    }

    private func run(_ settings: Settings) async {
        let queue = DispatchQueue(label: "com.pndaman.moth.kit", qos: .utility)
        let watch = LogWatch(skipping: settings.skipping)
        var misses = 0
        while isOn, !Task.isCancelled {
            let connection = LinkConnection(port: settings.port)
            var logs: Task<Void, Never>?
            defer { logs?.cancel() }
            do {
                try await connection.open(on: queue)
                // Proves it's Moth before a word about this app is said.
                let sender = try await connection.greet(key: settings.key)
                try await sender.send(.about(settings.app))
                misses = 0
                // Only now, because reading the system log costs something and it may have been anyone's recording.
                // Reading can take seconds, and nothing else may wait for it.
                let reading = Task.detached(priority: .utility) { [weak self] in
                    while let self, !Task.isCancelled {
                        let last = !self.isOn
                        watch.collect { self.add($0, late: true) }
                        if last { return }
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                }
                logs = reading
                var beats = 0
                while isOn, !Task.isCancelled {
                    try await flush(to: sender)
                    beats += 1
                    // With nothing to say, this is how it notices that Moth has stopped listening.
                    if beats % 10 == 0 { try await sender.send(.events([])) }
                    try await Task.sleep(for: .milliseconds(300))
                }
                await settle()
                try await flush(to: sender)
                await reading.value
                await settle()
                try await flush(to: sender)
                await sender.close()
            } catch {
                connection.close()
                logs?.cancel()
                await logs?.value
                misses += 1
                // Behind another app it can't see that the recording ended. Back in front, it looks again.
                if misses >= 2, await !Self.isInFront() { turn(on: false) }
                // The app may have been recorded by something else, like Apple's own recorder. Knock again now and then.
                try? await Task.sleep(for: .seconds(misses < 5 ? 2 : 10))
            }
        }
        lock.withLock { if !on { (isClosing, waiting) = (false, []) } }
    }

    @MainActor private static func isInFront() -> Bool {
        #if canImport(UIKit)
        UIApplication.shared.applicationState == .active
        #else
        true
        #endif
    }

    /// The frame has to stay well under the link's limit, whatever is in the events.
    private func flush(to sender: LinkSender) async throws {
        for batch in Self.batches(take()) { try await sender.send(.events(batch)) }
    }

    static func batches(_ events: [Event], most: Int = 300_000) -> [[Event]] {
        var result: [[Event]] = [], size = 0
        for event in events {
            let own = 300 + event.title.utf8.count * 2 + (event.detail?.utf8.count ?? 0) * 2
            if result.isEmpty || size + own > most {
                result.append([])
                size = 0
            }
            result[result.count - 1].append(event)
            size += own
        }
        return result
    }
}

/// Reads this app's own lines from the system log, without touching how it logs.
final class LogWatch: @unchecked Sendable {
    // One reader at a time: the next one starts after the last has ended.
    private let store = try? OSLogStore(scope: .currentProcessIdentifier)
    private let skipping: Set<String>
    private var last = Date.now.addingTimeInterval(-0.5)
    private var seen: Set<Int> = []
    /// Apple's frameworks log hundreds of lines a second in every app. Left in, one read can take ten seconds.
    private let ours = NSPredicate(format: "NOT (subsystem BEGINSWITH 'com.apple.')")

    init(skipping: Set<String> = []) { self.skipping = skipping }

    func collect(_ found: (Event) -> Void) {
        guard let store, let entries = try? store.getEntries(at: store.position(date: last), matching: ours) else { return }
        let now = Date.now, host = LinkPlace.hostTime
        var newest = last, atNewest: Set<Int> = []
        for case let entry as OSLogEntryLog in entries where entry.date >= last {
            // The store can start a little early, and gives the last moment's lines again.
            var hasher = Hasher()
            hasher.combine(entry.date)
            hasher.combine(entry.composedMessage)
            let mark = hasher.finalize()
            if seen.contains(mark) { atNewest.insert(mark); continue }
            if entry.date > newest { (newest, atNewest) = (entry.date, []) }
            if entry.date == newest { atNewest.insert(mark) }
            guard !skipping.contains(entry.category), !entry.subsystem.hasPrefix("com.apple."), !entry.subsystem.isEmpty || entry.sender == ProcessInfo.processInfo.processName else { continue }
            let level: MothKit.Level = switch entry.level {
            case .debug: .debug
            case .error, .fault: .error
            default: .info
            }
            found(Event(at: host - now.timeIntervalSince(entry.date), kind: .log, title: entry.composedMessage, level: level.rawValue))
        }
        (last, seen) = (newest, atNewest)
    }
}
