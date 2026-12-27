import MothCore
import SwiftUI

/// A bug's title, always whole. It wraps, and the card or row around it grows; it never gets "…" and never shrinks.
struct BugTitle: View {
    var bug: Bug
    @Environment(\.dynamicTypeSize) private var type

    init(_ bug: Bug) { self.bug = bug }

    var body: some View {
        // In large type one long word can be wider than its card. Then it breaks with a hyphen.
        Text(verbatim: type.isRoomy ? bug.headline.hyphenated : bug.headline)
            .multilineTextAlignment(.leading)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(Text(verbatim: bug.headline))
    }
}

extension DynamicTypeSize {
    /// Large enough that words need more room than the usual layout gives them.
    var isRoomy: Bool { self >= .xxLarge }
}

extension Bug {
    /// The title, or when he said nothing, when it was.
    var headline: String { name.isEmpty ? recordedAt.friendly : name }

    /// What to say under the title in a list: how it was fixed, or else his words.
    var underline: String? {
        if state == .done, let summary = fix?.summary, !summary.isEmpty { return summary }
        return spoken
    }

    /// His words in quote marks, unless the title already is his words.
    var spoken: String? {
        quote.isEmpty || quote.caseInsensitiveCompare(headline) == .orderedSame ? nil : "“\(quote)”"
    }
}

extension String {
    /// Marks where long words may break. Nothing shows until a word has to.
    var hyphenated: String {
        let locale = Locale(identifier: "en_GB") as CFLocale
        guard CFStringIsHyphenationAvailableForLocale(locale) else { return self }
        return split(separator: " ", omittingEmptySubsequences: false).map { part in
            guard part.count > 7 else { return String(part) }
            let word = NSMutableString(string: String(part))
            let whole = String(part) as CFString, length = CFStringGetLength(whole)
            var at = CFStringGetHyphenationLocationBeforeIndex(whole, length, CFRange(location: 0, length: length), 0, locale, nil)
            while at != kCFNotFound, at > 1 {
                word.insert("\u{AD}", at: at)
                at = CFStringGetHyphenationLocationBeforeIndex(whole, at, CFRange(location: 0, length: length), 0, locale, nil)
            }
            return word as String
        }
        .joined(separator: " ")
    }
}
