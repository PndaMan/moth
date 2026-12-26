import Foundation

/// Finds the sentence that says what broke.
public enum Quote {
    /// Longest quote, in characters. It's the title of a card and of an issue.
    public static let longest = 90

    public static func pick(from words: [Word]) -> String? {
        let sentences = sentences(in: words)
        guard !sentences.isEmpty else { return nil }
        var best = sentences[0], bestScore = -Double.infinity
        for (index, sentence) in sentences.enumerated() {
            let value = score(sentence) - Double(index) * 0.01
            if value > bestScore { (best, bestScore) = (sentence, value) }
        }
        return tidy(best)
    }

    /// Splits at full stops and at pauses, since a transcript may have no punctuation.
    static func sentences(in words: [Word], pause: TimeInterval = 0.9) -> [String] {
        var result: [String] = [], current: [String] = [], last: TimeInterval?
        func close() {
            if !current.isEmpty { result.append(current.joined(separator: " ")) }
            current = []
        }
        for word in words {
            let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if let last, word.start - last > pause { close() }
            current.append(text)
            last = word.end
            if let end = text.last, ".?!".contains(end) { close() }
        }
        close()
        return result
    }

    private static let broken: Set<String> = [
        "blank", "broken", "breaks", "broke", "wrong", "nothing", "empty", "crash", "crashes", "crashed", "stuck",
        "frozen", "freezes", "froze", "slow", "missing", "gone", "twice", "bug", "error", "fails", "failed", "weird",
        "doesnt", "dont", "didnt", "isnt", "wont", "cant", "wasnt", "arent", "not", "never", "still", "jumps",
        "flickers", "disappears", "disappeared", "overlaps", "cut", "lag", "lags", "laggy", "ugly", "duplicate",
    ]
    private static let mild: Set<String> = ["should", "but", "instead", "just", "supposed", "why", "expected", "no"]
    private static let filler: Set<String> = ["okay", "ok", "so", "um", "uh", "and", "right", "alright", "well", "hi", "hey", "yeah", "now", "like"]

    private static func score(_ sentence: String) -> Double {
        let words = sentence.split(separator: " ").map { letters(String($0)) }
        var score = 0.0
        for word in words {
            if broken.contains(word) { score += 3 } else if mild.contains(word) { score += 1 }
        }
        // Two words rarely say what broke; a ramble says it badly.
        if words.count < 3 { score -= 1.5 }
        if words.count > 24 { score -= 1 }
        return score
    }

    static func letters(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }
    }

    private static func tidy(_ sentence: String) -> String {
        var words = sentence.split(separator: " ").map(String.init)
        while words.count > 3, let first = words.first, filler.contains(letters(first)) { words.removeFirst() }
        var text = ""
        for word in words {
            if text.count + word.count + 1 > longest, !text.isEmpty { break }
            text += text.isEmpty ? word : " " + word
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:"))
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }
}
