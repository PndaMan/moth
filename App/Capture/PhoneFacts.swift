import Foundation
import MothCore
import Network
import UIKit

/// What goes under Info on a bug.
enum PhoneFacts {
    @MainActor static func info() async -> Info {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let battery = device.batteryLevel < 0 ? "" : "\(Int((device.batteryLevel * 100).rounded()))%"
        return Info(phone: model, os: "iOS \(device.systemVersion)", connection: await connection(), battery: battery)
    }

    /// "iPhone18,1": Apple gives apps no nicer name.
    private static var model: String {
        #if targetEnvironment(simulator)
        return "Simulator"
        #else
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
        #endif
    }

    private static func connection() async -> String {
        let monitor = NWPathMonitor()
        for await path in monitor {
            if path.status != .satisfied { return "Offline" }
            if path.usesInterfaceType(.wifi) { return "Wi-Fi" }
            if path.usesInterfaceType(.cellular) { return "Mobile data" }
            return "Online"
        }
        return ""
    }
}

/// A little more time from iOS after he leaves Moth. Gives it back when it runs out, or iOS would close the app for it.
@MainActor final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// Counts how often Moth left the front. iOS stops a lot of work there, so an odd result may only mean that.
@MainActor enum Away {
    private(set) static var times = 0
    private static var watch: Task<Void, Never>?

    static func start() {
        guard watch == nil else { return }
        watch = Task {
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didEnterBackgroundNotification).map({ _ in () }) { times += 1 }
        }
    }

    /// Whether Moth has left since `times` was this, or isn't in front now.
    static func happened(since before: Int) -> Bool { times != before || isAway }

    static var isAway: Bool { UIApplication.shared.applicationState == .background }
}

/// Moth left the front in the middle of it. Nothing is lost; it has to be done again.
struct Interrupted: Error {}

/// Which app the bug is in.
enum AppGuess {
    static let unknown = "Another app"

    /// An app that sent logs says so itself. Otherwise the one iPhone named most recently that isn't Moth.
    static func name(told: [String], seen: [String], own: String) -> String {
        if let most = Dictionary(grouping: told, by: \.self).max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) }) { return most.key }
        guard let bundle = seen.last(where: { $0 != own && !$0.hasPrefix("com.apple.") }), let last = bundle.split(separator: ".").last else {
            return unknown
        }
        return String(last)
    }
}
