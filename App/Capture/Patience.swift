import Foundation

/// Waits for an answer, but only so long.
enum Patience {
    /// nil if there was no answer in time, and then the work is cancelled.
    ///
    /// This isn't a task group, because that would wait for the loser too, and work that's stuck doesn't always listen
    /// when it's cancelled.
    static func answer<T: Sendable>(within limit: Duration, _ work: @escaping @Sendable () async -> T?) async -> T? {
        let work = Task { await work() }
        return await withCheckedContinuation { continuation in
            let first = First(continuation)
            Task { first.give(await work.value) }
            Task {
                // This clock stands still while the phone sleeps, and so does the work.
                try? await Task.sleep(for: limit, clock: .suspending)
                first.give(nil)
                work.cancel()
            }
        }
    }

    /// Takes the first answer and ignores the rest.
    private final class First<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T?, Never>?

        init(_ continuation: CheckedContinuation<T?, Never>) { self.continuation = continuation }

        func give(_ answer: T?) {
            let waiting = lock.withLock { () -> CheckedContinuation<T?, Never>? in
                defer { continuation = nil }
                return continuation
            }
            waiting?.resume(returning: answer)
        }
    }
}
