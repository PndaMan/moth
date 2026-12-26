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
