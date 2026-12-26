import Foundation
import Synchronization

/// Taps on the shoulder between the app and the broadcast extension. They carry nothing: whoever hears one looks in
/// the shared folder. Any app on the phone can post these, so none of them may do harm on its own.
enum Signal: String, CaseIterable, Sendable {
    /// Extension to app: the first frame is in.
    case started
    /// Extension to app: the film is closed.
    case finished
    /// App to extension: please stop.
    case stop

    var name: String { "com.pndaman.moth." + rawValue }

    func post() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true
        )
    }

    /// Runs `action` on every signal from now on, for as long as the process lives.
    func always(_ action: @escaping @Sendable () -> Void) {
        let first = Self.actions.withLock { actions in
            actions[name, default: []].append(action)
            return actions[name]?.count == 1
        }
        guard first else { return }
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), nil,
            { _, _, name, _, _ in
                guard let name = name?.rawValue as String? else { return }
                for action in Signal.actions.withLock({ $0[name] ?? [] }) { action() }
            },
            name as CFString, nil, .deliverImmediately
        )
    }

    private static let actions = Mutex<[String: [@Sendable () -> Void]]>([:])
}
