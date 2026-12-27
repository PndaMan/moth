import Foundation

extension Edit {
    /// The shortest video a trim may leave.
    public static let shortest: TimeInterval = 0.5

    /// The part of a video of this length that stays: inside the video, in order, and never too short to play.
    public func kept(of duration: TimeInterval) -> ClosedRange<TimeInterval> {
        let end = duration.isFinite ? max(duration, 0) : 0
        guard let trim, trim.lowerBound.isFinite, trim.upperBound.isFinite else { return 0...end }
        var lower = min(max(trim.lowerBound, 0), end)
        var upper = min(max(trim.upperBound, 0), end)
        let shortest = min(Self.shortest, end)
        if upper - lower < shortest {
            upper = min(lower + shortest, end)
            lower = max(upper - shortest, 0)
        }
        return lower...upper
    }
}

extension Hide {
    /// The same rectangle with a positive size and inside the picture, or nil if nothing of it is left.
    public var clamped: Hide? {
        guard [x, y, width, height].allSatisfy(\.isFinite) else { return nil }
        let left = max(min(x, x + width), 0), right = min(max(x, x + width), 1)
        let top = max(min(y, y + height), 0), bottom = min(max(y, y + height), 1)
        guard right > left, bottom > top else { return nil }
        return Hide(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// Whole pixels that cover the rectangle in a picture of this size. Rounds outwards, so no edge stays readable.
    public func pixels(width w: Int, height h: Int) -> (x: Int, y: Int, width: Int, height: Int)? {
        guard let hide = clamped, w > 0, h > 0 else { return nil }
        let left = Int((hide.x * Double(w)).rounded(.down)), top = Int((hide.y * Double(h)).rounded(.down))
        let right = min(Int(((hide.x + hide.width) * Double(w)).rounded(.up)), w)
        let bottom = min(Int(((hide.y + hide.height) * Double(h)).rounded(.up)), h)
        guard right > left, bottom > top else { return nil }
        return (left, top, right - left, bottom - top)
    }
}

extension Recording {
    /// The recording as it is once the edit is burned into the video: times count from the new start, and
    /// whatever was cut away is gone from the words and events too, not only from the picture.
    public func burned() -> Recording {
        let kept = edit.kept(of: bug.duration)
        var copy = self
        let left = words.compactMap { word -> Word? in
            let start = max(word.start, kept.lowerBound), end = min(word.end, kept.upperBound)
            // A word that's mostly outside was cut on purpose.
            guard end > start, end - start >= (word.end - word.start) / 2 else { return nil }
            return Word(text: word.text, start: start, end: end)
        }
        copy.words = left.map { Word(text: $0.text, start: $0.start - kept.lowerBound, end: $0.end - kept.lowerBound) }
        copy.events = events.compactMap { event in
            guard kept.contains(event.at) else { return nil }
            var moved = event
            moved.at = event.at - kept.lowerBound
            return moved
        }
        copy.bug.duration = kept.upperBound - kept.lowerBound
        if edit.trim != nil {
            // What he cut away can't stay behind in the quote, in a name the phone made from it, or as the screen's name.
            let isNew = !words.isEmpty && !copy.spoke(bug.quote)
            if isNew { copy.bug.quote = Quote.pick(from: left) ?? "" }
            // Recorded again, the name is from the first time.
            if bug.titleBy == .phone, bug.again == nil, let title = bug.title {
                let gone = title.split(separator: " ").contains { part in
                    words.contains { Title.alike(String(part), $0.text) } && !left.contains { Title.alike(String(part), $0.text) }
                }
                if isNew || gone {
                    copy.bug.title = Title.fallback(copy.bug.quote)
                    copy.bug.titleBy = copy.bug.title == nil ? nil : .phone
                }
            }
            if bug.place != nil { copy.bug.place = Quote.place(words: left, events: events.filter { $0.at <= kept.upperBound }) }
        }
        if !edit.strokes.isEmpty {
            // A line from before the cut shows from the first moment that's left.
            copy.drawnAt = edit.strokes.filter { !$0.points.isEmpty && $0.from < kept.upperBound }
                .map { max($0.from, kept.lowerBound) - kept.lowerBound }.sorted()
        }
        copy.edit = Edit()
        return copy
    }

    /// Whether the quote's words are still all in what's left.
    private func spoke(_ quote: String) -> Bool {
        let left = Quote.letters(words.map(\.text).joined(separator: " "))
        return left.contains(Quote.letters(quote))
    }
}

/// The size and bitrate of the video that gets sent.
public struct ExportPlan: Sendable, Hashable {
    public var width, height: Int
    public var videoBitRate: Int
    public static let audioBitRate = 96_000
    /// A minute stays under this many bytes.
    public static let bytesPerMinute = 60_000_000

    /// Fits a video of this size inside `longest` pixels, with even sides as encoders need, and never enlarges it.
    public init(width: Int, height: Int, longest: Int = 1920) {
        let w = max(width, 2), h = max(height, 2)
        let scale = min(1, Double(longest) / Double(max(w, h)))
        func even(_ side: Int) -> Int { max(2, Int((Double(side) * scale / 2).rounded()) * 2) }
        self.width = even(w)
        self.height = even(h)
        // Encoders treat the rate as an average and overshoot on busy screens, so aim for 70% of the room.
        let room = Double(Self.bytesPerMinute) * 8 / 60 * 0.7 - Double(Self.audioBitRate)
        // Small text needs about 0.1 bit per pixel at 30 frames a second.
        let wanted = Double(self.width * self.height) * 30 * 0.1
        videoBitRate = Int(min(room, max(wanted, 1_000_000)))
    }
}
