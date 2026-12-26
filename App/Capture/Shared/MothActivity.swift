import ActivityKit
import Foundation

/// The Live Activity while Moth listens and records.
struct MothActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Stage: String, Codable, Hashable { case listening, recording, finishing, ready }
        var stage: Stage
        /// When the screen started, for a clock that runs by itself.
        var since: Date
        /// The last moments of his voice, 0...1, oldest first.
        var wave: [Float]
    }

    static let bars = 12
}

/// Addresses that open Moth at the right place.
enum MothLink {
    static let stop = URL(string: "moth://stop")!
    static let open = URL(string: "moth://open")!
}
