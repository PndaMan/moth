import Foundation

/// A stretch of voice on disk. `start` is on the phone's host clock, the one video frames carry too.
public struct VoicePiece: Codable, Sendable, Hashable {
    public enum Source: String, Codable, Sendable { case app, broadcast }
    public var file: String
    public var start, duration: TimeInterval
    public var source: Source

    public init(file: String, start: TimeInterval, duration: TimeInterval, source: Source) {
        self.file = file
        self.start = start
        self.duration = duration
        self.source = source
    }

    var end: TimeInterval { start + duration }
}

/// How the voice and the screen go together into one video.
///
/// The voice starts at the first tap and the screen a few seconds later, after Apple's sheet. If he already said
/// something in between, the video opens on its first frame, held still, while he says it. If he said nothing, it
/// starts with the screen.
public struct Timeline: Sendable, Hashable {
    public struct Insert: Sendable, Hashable {
        public var file: String
        /// Where in the file, how long, and where in the video.
        public var from, duration, at: TimeInterval
    }

    /// The host time that is 0 in the video.
    public var zero: TimeInterval
    /// How long the first frame is held.
    public var held: TimeInterval
    public var duration: TimeInterval
    public var voice: [Insert]

    /// - Parameters:
    ///   - spokeAt: the host time of the first word, if there was one.
    public init(videoStart: TimeInterval, videoDuration: TimeInterval, pieces: [VoicePiece], spokeAt: TimeInterval?) {
        let videoDuration = max(videoDuration, 0)
        let good = pieces.filter { $0.duration > 0.02 && $0.start.isFinite && $0.duration.isFinite }
        var start = videoStart
        if let spokeAt, spokeAt < videoStart, let first = good.map(\.start).min() {
            // A little air before the first word.
            start = min(max(spokeAt - 0.35, first), videoStart)
        }
        let end = videoStart + videoDuration
        zero = start
        held = videoStart - start
        duration = end - start

        // The app's own microphone is the main source; the broadcast's only fills what it missed.
        var inserts: [Insert] = []
        var covered: [ClosedRange<TimeInterval>] = []
        for piece in good.sorted(by: { ($0.source == .app ? 0 : 1, $0.start) < ($1.source == .app ? 0 : 1, $1.start) }) {
            for gap in Self.gaps(in: max(piece.start, start)...max(max(piece.start, start), min(piece.end, end)), covered: covered) {
                // Tiny leftovers at a join would only click.
                guard gap.upperBound - gap.lowerBound > 0.05 else { continue }
                inserts.append(Insert(
                    file: piece.file, from: gap.lowerBound - piece.start, duration: gap.upperBound - gap.lowerBound,
                    at: gap.lowerBound - start
                ))
                covered.append(gap)
            }
        }
        voice = inserts.sorted { $0.at < $1.at }
    }

    /// Moves a host time onto the video, or nil if it's outside.
    public func place(_ host: TimeInterval, slack: TimeInterval = 0.25) -> TimeInterval? {
        let at = host - zero
        guard at >= -slack, at <= duration + slack else { return nil }
        return min(max(at, 0), duration)
    }

    private static func gaps(
        in range: ClosedRange<TimeInterval>, covered: [ClosedRange<TimeInterval>]
    ) -> [ClosedRange<TimeInterval>] {
        var left = [range]
        for block in covered {
            left = left.flatMap { part -> [ClosedRange<TimeInterval>] in
                guard block.lowerBound < part.upperBound, block.upperBound > part.lowerBound else { return [part] }
                var rest: [ClosedRange<TimeInterval>] = []
                if block.lowerBound > part.lowerBound { rest.append(part.lowerBound...block.lowerBound) }
                if block.upperBound < part.upperBound { rest.append(block.upperBound...part.upperBound) }
                return rest
            }
        }
        return left
    }
}
