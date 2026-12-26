import MothCore
import SwiftUI

/// Everything the screens need from the rest of the app. `Services.live()` is the real thing,
/// `Services.demo()` in App/Demo has made-up bugs.
@MainActor struct Services {
    var store: any BugStore
    var recorder: any Recorder
    var github: any GitHubLink
    /// Apps that have Moth's add-on and so can send logs.
    var appsWithLogs: @MainActor () -> [String]
    /// Lets go of a finished recording but keeps its draft, which `discard` would throw away.
    var letGo: @MainActor () -> Void
    /// Throws away a recording that was never sent.
    var remove: @MainActor (Bug) -> Void
    /// He's changing a bug that hasn't got through, so nothing of it may go out by itself.
    var hold: @MainActor (Bug) -> Void = { _ in }
    /// 0...1 for a bug on its way.
    var progress: @MainActor (Bug) -> Double? = { _ in nil }
    /// One plain sentence when the last refresh didn't work.
    var problem: @MainActor () -> String? = { nil }
    /// The picture of the fixed screen, once it is on the phone.
    var after: @MainActor (Bug) async -> URL? = { _ in nil }
    /// Links into the app: a tap on the Live Activity.
    var open: @MainActor (URL) -> Void = { _ in }
}

@MainActor protocol GitHubLink: AnyObject, Observable {
    /// "PndaMan/moth-bugs" once connected.
    var repo: String? { get }
    /// Checks that the token opens the repo before keeping it in the Keychain.
    func connect(token: String) async throws
    func disconnect()
}

/// Settings both sides read.
@MainActor enum Keep {
    static let defaults = MothGroup.container == nil ? .standard : UserDefaults(suiteName: MothGroup.id) ?? .standard
    static let days = "keepDays"
    static let language = "language"
    static let ready = "setupDone"
    static let language0 = "en-ZA"
}
