import Foundation

/// Who named a bug. What he wrote is never replaced.
public enum TitleSource: String, Codable, Sendable, CaseIterable {
    case phone, agent, him
}

/// A bug's short name: "Album opens empty".
public enum Title {
    /// In characters. The phone, the edit field and `tools/moth.py` all keep to it, so a title fits everywhere whole.
    public static let longest = 40
    /// For a recording without words and without a title.
    public static let none = "Untitled bug"

    /// What he typed, as it's kept: one line, never too long. nil if nothing is left.
    public static func typed(_ text: String) -> String? {
        let line = words(in: text).joined(separator: " ")
        return line.isEmpty ? nil : cut(line)
    }

    /// Checks what a model or an agent came up with. nil if it isn't a usable title, never a shortened one, because
    /// half a sentence is a worse name than his own words.
    public static func checked(_ text: String, app: String, said: [Word] = []) -> String? {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.count == 1, var line = lines.first else { return nil }
        if let label = line.range(of: "title:", options: [.anchored, .caseInsensitive]) { line.removeSubrange(label) }
        line = line.trimmingCharacters(in: around)
        line = without(app, in: line).trimmingCharacters(in: around)
        let parts = sentenceCase(words(in: line), said: said)
        guard (2...6).contains(parts.count) else { return nil }
        let title = parts.joined(separator: " ")
        guard title.count <= longest, !title.contains(where: { ".…?!`*".contains($0) }) else { return nil }
        // A name that shares no word with what he said is made up, or a refusal.
        guard said.isEmpty || parts.contains(where: { part in said.contains { alike(part, $0.text) } }) else { return nil }
        return title
    }

    /// "Albums" and "album": the same start, and neither is a word like "the".
    private static func alike(_ one: String, _ other: String) -> Bool {
        let one = Quote.letters(one), other = Quote.letters(other), start = min(4, one.count, other.count)
        return start >= 2 && !weak.contains(one) && !weak.contains(other) && one.prefix(start) == other.prefix(start)
            && abs(one.count - other.count) <= (start < 4 ? 1 : 4)
    }

    /// A title from his own words, for when nothing better is there. The part that says what broke stays in.
    public static func fallback(_ quote: String) -> String? {
        let all = words(in: quote)
        guard !all.isEmpty else { return nil }
        let trouble = all.lastIndex { Quote.isTrouble($0) } ?? 0
        // From the start of a clause if it fits, else as many words before the trouble as fit.
        let starts = (0...trouble).filter { length(all[$0...trouble]) <= longest }
        let start = starts.first { $0 == 0 || all[$0 - 1].last.map { ",;:".contains($0) } == true || joining.contains(Quote.letters(all[$0])) }
            ?? starts.first ?? trouble
        var end = start
        while end + 1 < all.count, length(all[start...end + 1]) <= longest { end += 1 }
        var kept = Array(all[start...end])
        while kept.count > 2, let first = kept.first, joining.contains(Quote.letters(first)) || Quote.isFiller(first) { kept.removeFirst() }
        // Cut off in the middle, it shouldn't end on "the".
        if end + 1 < all.count { while kept.count > 2, let last = kept.last, weak.contains(Quote.letters(last)) { kept.removeLast() } }
        let line = cut(kept.joined(separator: " ").trimmingCharacters(in: around))
        return line.isEmpty ? nil : line.prefix(1).uppercased() + line.dropFirst()
    }

    // MARK: Parts

    private static let around = CharacterSet(charactersIn: " .,;:!?…\"'“”‘’«»`*_#-–—").union(.controlCharacters)
    private static let joining: Set<String> = ["and", "but", "because", "so", "then", "when", "if", "that"]
    private static let weak: Set<String> = joining.union([
        "a", "an", "the", "is", "its", "it", "are", "was", "just", "to", "of", "in", "on", "at", "for", "with", "from", "my",
        "this", "i", "or", "as", "not", "there", "really", "very", "still", "into", "after", "before", "while",
    ])

    private static func length(_ words: ArraySlice<String>) -> Int { words.reduce(words.count - 1) { $0 + $1.count } }

    /// "…" never survives, on its own or at the end of a word.
    private static func words(in text: String) -> [String] {
        text.replacingOccurrences(of: "…", with: " ").replacingOccurrences(of: "...", with: " ")
            .components(separatedBy: .controlCharacters).joined(separator: " ")
            .split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// At a whole word. Only one single endless word is cut inside.
    private static func cut(_ line: String) -> String {
        guard line.count > longest else { return line }
        let head = line.prefix(longest + 1)
        guard let space = head.lastIndex(of: " ") else { return String(line.prefix(longest)) }
        let kept = head[..<space].trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–—"))
        return kept.isEmpty ? String(line.prefix(longest)) : kept
    }

    /// Every card has the app's icon already.
    private static func without(_ app: String, in line: String) -> String {
        guard !app.isEmpty else { return line }
        let name = NSRegularExpression.escapedPattern(for: app)
        let start = "^\(name)(’s|'s)?\\b[\\s:,–—-]*", end = "[\\s,–—-]*(\\b(in|on|of)\\s+)?(the\\s+)?\\b\(name)(\\s+app)?[.!]*$"
        return [start, end].reduce(line) { $0.replacingOccurrences(of: $1, with: "", options: [.regularExpression, .caseInsensitive]) }
    }

    /// "Album Opens Empty" becomes "Album opens empty". Names he said with a capital keep theirs.
    private static func sentenceCase(_ words: [String], said: [Word]) -> [String] {
        guard let first = words.first else { return [] }
        func isCapital(_ word: String) -> Bool { word.first?.isUppercase == true && word.dropFirst().allSatisfy { !$0.isUppercase } && word != "I" }
        let rest = words.dropFirst()
        var names: Set<String> = []
        for (before, word) in zip(said, said.dropFirst()) where before.text.last.map({ !".?!".contains($0) }) == true && isCapital(word.text) {
            names.insert(Quote.letters(word.text))
        }
        let shouts = rest.filter { $0.count > 3 }.allSatisfy(isCapital)
        let lower = rest.map { shouts && isCapital($0) && !names.contains(Quote.letters($0)) ? $0.lowercased() : $0 }
        // "iPhone" and the like start small on purpose.
        let mixed = first.dropFirst().contains(where: \.isUppercase)
        return [mixed ? first : first.prefix(1).uppercased() + first.dropFirst()] + lower
    }
}

extension Bug {
    /// What every screen calls this bug.
    public var name: String { title ?? Title.fallback(quote) ?? Title.none }
}
