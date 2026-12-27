import Foundation

/// Finds the sentence that says what broke.
public enum Quote {
    /// Longest quote, in characters.
    public static let longest = 90

    public static func pick(from words: [Word]) -> String? { find(in: words)?.text }

    /// The quote, and when he had said it.
    public static func find(in words: [Word]) -> (text: String, end: TimeInterval)? {
        let sentences = timed(words)
        guard var best = sentences.first else { return nil }
        var bestScore = -Double.infinity
        for (index, sentence) in sentences.enumerated() {
            let value = score(sentence.text) - Double(index) * 0.01
            if value > bestScore { (best, bestScore) = (sentence, value) }
        }
        return (tidy(best.text), best.end)
    }

    /// The app's screen he was on when he said what broke, or the last one if he said nothing.
    public static func place(words: [Word], events: [Event]) -> String? {
        let end = find(in: words)?.end ?? .infinity
        let screen = events.filter { $0.kind == .screen && $0.at <= end }.max { $0.at < $1.at }
        let name = screen.map { $0.title.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(60) } ?? ""
        return name.isEmpty ? nil : String(name)
    }

    /// Splits at full stops and at pauses, since a transcript may have no punctuation.
    static func sentences(in words: [Word]) -> [String] { timed(words).map(\.text) }

    private static func timed(_ words: [Word], pause: TimeInterval = 0.9) -> [(text: String, end: TimeInterval)] {
        var result: [(String, TimeInterval)] = [], current: [String] = [], last: TimeInterval?
        func close() {
            if !current.isEmpty { result.append((current.joined(separator: " "), last ?? 0)) }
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

    static func isTrouble(_ word: String) -> Bool { broken.contains(letters(word)) }
    static func isFiller(_ word: String) -> Bool { filler.contains(letters(word)) }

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
