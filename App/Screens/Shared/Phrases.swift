import Foundation
import MothCore

/// A few words said in one breath. Captions and the Voice tab show these, not single words.
struct Phrase: Identifiable, Hashable {
    var words: [Word]
    var id: TimeInterval { start }
    var start: TimeInterval { words.first?.start ?? 0 }
    var end: TimeInterval { words.last?.end ?? 0 }
    var text: String { words.map(\.text).joined(separator: " ") }

    static func split(_ words: [Word], pause: TimeInterval = 0.55, longest: Int = 9) -> [Phrase] {
        var phrases: [Phrase] = []
        for word in words {
            if let last = phrases.last?.words.last, word.start - last.end < pause,
               phrases[phrases.count - 1].words.count < longest, !last.text.hasSuffix(".") {
                phrases[phrases.count - 1].words.append(word)
            } else {
                phrases.append(Phrase(words: [word]))
            }
        }
        return phrases
    }
}

extension [Phrase] {
    /// The phrase being said, held on screen for a moment after it ends.
    func at(_ time: TimeInterval, hold: TimeInterval = 0.9) -> Phrase? {
        last { $0.start <= time + 0.05 && time <= $0.end + hold }
    }
}
