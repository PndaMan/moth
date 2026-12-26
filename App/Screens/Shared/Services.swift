import MothCore
import SwiftUI

/// Everything the screens need from the rest of the app. `Services.live()` lives with the recorder,
/// `Services.demo()` in App/Demo.
@MainActor struct Services {
    var store: any BugStore
    var recorder: any Recorder
    var github: any GitHubLink
    /// Apple's own broadcast button. Shown while listening, in case Apple's sheet was closed.
    var startButton: @MainActor () -> AnyView
    /// Apps that have Moth's add-on and so can send logs.
    var appsWithLogs: @MainActor () -> [String]
    /// Links into the app: the Control Center button and a tap on the Live Activity.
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
    static let defaults = UserDefaults(suiteName: "group.com.pndaman.moth") ?? .standard
    static let days = "keepDays"
    static let language = "language"
    static let ready = "setupDone"
    static let language0 = "en-ZA"
}
