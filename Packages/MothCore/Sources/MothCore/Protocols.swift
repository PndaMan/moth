import Foundation
import Observation

@MainActor public protocol BugStore: AnyObject, Observable {
    var bugs: [Bug] { get }
    func refresh() async
    /// The URL is the local video.
    func recording(for bug: Bug) async throws -> (Recording, URL)
    func send(_ recording: Recording, video: URL) async throws
    func works(_ bug: Bug) async throws
    /// Before and after sending. The new title shows at once, and the old one comes back if this throws.
    func rename(_ bug: Bug, to title: String) async throws
    /// Takes a bug off the list for good. A sent one is closed on GitHub, where it stays.
    func delete(_ bug: Bug) async throws
}

public enum RecorderPhase: Sendable, Hashable {
    case idle
    /// The microphone is on; Apple's sheet is up or about to be.
    case listening
    case recording(since: Date)
    case finishing
    case ready(Recording, URL)
    /// One plain sentence for the screen.
    case failed(String)
}

@MainActor public protocol Recorder: AnyObject, Observable {
    var phase: RecorderPhase { get }
    /// Live voice level, 0...1.
    var level: Float { get }
    /// The mic starts now, before Apple's sheet. Calling it again while listening brings the sheet back.
    func listen(again bug: Bug?) async
    func stop() async
    func discard()
}
