import Foundation

/// Takes secrets out of text, addresses, headers and bodies.
///
/// It runs twice: in the recorded app before anything leaves it, and in Moth before anything is sent. It prefers
/// hiding too much. Running it on its own output changes nothing.
public enum Sanitizer {
    public static let hidden = "hidden"
    /// The most of a failed call's contents that is kept, in bytes.
    public static let maxDetail = 16 * 1024
    /// The most of a body worth reading before giving up on parsing it whole.
    static let maxInput = 256 * 1024

    // MARK: Text

    /// Any free text: a log line, an error, a body that isn't JSON.
    public static func text(_ raw: String) -> String {
        var text = plain(raw)
        text = Patterns.pem.replace(in: text, with: hidden)
        text = Patterns.cookieLine.replace(in: text, with: "$1: \(hidden)")
        text = Patterns.authLine.replace(in: text, with: "$1$2 \(hidden)")
        text = Patterns.scheme.replace(in: text) { scheme(in: $0) }
        text = Patterns.url.replace(in: text) { address(in: $0) }
        text = Patterns.tag.replaceGroups(in: text) { tag($0) }
        text = keyValues(in: text, Patterns.keyQuoted)
        text = keyValues(in: text, Patterns.keyPlain)
        text = Patterns.email.replace(in: text, with: hidden)
        text = Patterns.prefixed.replace(in: text, with: hidden)
        text = Patterns.longDigits.replace(in: text, with: hidden)
        text = Patterns.uuid.replace(in: text, with: hidden)
        text = Patterns.blob.replace(in: text) { looksRandom($0) ? hidden : $0 }
        return text
    }

    /// Folds away what could hide a secret from the patterns: invisible characters, look-alike full-width letters
    /// and percent or unicode escapes of the characters that mark one.
    private static func plain(_ raw: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars {
            switch scalar.value {
            case 0x00AD, 0x034F, 0x061C, 0x115F, 0x1160, 0x17B4, 0x17B5, 0x180B...0x180E, 0x200B...0x200F, 0x202A...0x202E,
                 0x2060...0x206F, 0x3164, 0xFE00...0xFE0F, 0xFEFF, 0xFFA0, 0xE0000...0xE0FFF:
                continue
            case 0..<0x09, 0x0B, 0x0C, 0x0E..<0x20, 0x7F:
                continue
            case 0xFF01...0xFF5E:
                scalars.append(Unicode.Scalar(scalar.value - 0xFEE0) ?? scalar)
            default:
                scalars.append(scalar)
            }
        }
        var text = String(scalars)
        // Twice, for what was escaped twice.
        for _ in 0..<2 {
            for (escaped, character) in escapes where text.range(of: escaped, options: .caseInsensitive) != nil {
                text = text.replacingOccurrences(of: escaped, with: character, options: .caseInsensitive)
            }
        }
        return text
    }

    private static let escapes = [
        ("%25", "%"), ("%40", "@"), ("%3F", "?"), ("%26", "&"), ("%3D", "="), ("%3A", ":"), ("%22", "\""), ("\\u0040", "@"), ("\\u003d", "="), ("\\u003a", ":"),
        ("\\u0022", "\""), ("&quot;", "\""), ("&#34;", "\""), ("&#64;", "@"),
    ]

    /// Hides the value next to every private name. A value next to a harmless one can hold a pair of its own, as in
    /// `error: password=…`, so that is searched again.
    private static func keyValues(in text: String, _ pattern: Patterns.Pattern, depth: Int = 0) -> String {
        guard depth < 12 else { return hidden }
        return pattern.replaceGroups(in: text) { parts in
            guard parts.count >= 3 else { return hidden }
            let match = parts[0], label = parts[1] + parts[2]
            guard match.hasPrefix(label) else { return hidden }
            let value = String(match.dropFirst(label.count))
            if value == "\"\(hidden)\"" { return match }
            if isSecret(key: parts[1], value: value) { return label + hidden }
            return label + keyValues(in: value, pattern, depth: depth + 1)
        }
    }

    /// `<password>…`, and whatever a form had filled in.
    private static func tag(_ parts: [String]) -> String {
        guard parts.count == 4 else { return hidden }
        let attributes = Patterns.filled.replace(in: parts[2], with: "$1\(hidden)")
        let inside = isSecret(key: parts[1]) && !parts[3].allSatisfy(\.isWhitespace) ? hidden : parts[3]
        return "<\(parts[1])\(attributes)>\(inside)"
    }

    /// "Bearer abc123" loses the token; "basic functionality" is just words.
    private static func scheme(in match: String) -> String {
        guard let space = match.firstIndex(where: \.isWhitespace) else { return hidden }
        let name = match[..<space], value = match[space...].drop(while: \.isWhitespace)
        if name.lowercased() != "bearer", value.allSatisfy({ $0.isLowercase || ".-".contains($0) }) { return match }
        return "\(name) \(hidden)"
    }

    // MARK: Keys

    /// Whether a field with this name holds something private, whatever is in it.
    public static func isSecret(key: String) -> Bool {
        let name = key.lowercased().filter { $0.isLetter || $0.isNumber }
        if exactKeys.contains(name) { return true }
        return partKeys.contains { name.contains($0) }
    }

    /// The same, except that `code` is mostly an error's: 404, -1009 and NOT_FOUND stay, 483920 goes.
    static func isSecret(key: String, value: String) -> Bool {
        guard key.lowercased() == "code" else { return isSecret(key: key) }
        let value = value.trimmingCharacters(in: CharacterSet(charactersIn: " \t\\\"'."))
        let first = value.prefix(while: { !$0.isWhitespace })
        return first.contains(where: \.isNumber) && !first.hasPrefix("-") && first.count > 3
    }

    private static let exactKeys: Set<String> = [
        "auth", "sid", "pin", "otp", "totp", "mfa", "cvv", "cvc", "ssn", "pwd", "pw", "pass", "key", "sig", "jwt", "code",
        "nonce", "salt", "hash", "iban", "card", "pan", "phone", "mobile", "tel", "dob", "udid", "idfa", "idfv", "deviceid",
        "email", "mail", "username", "login", "firstname", "lastname", "surname", "fullname", "address", "street",
        "lat", "lng", "lon", "latitude", "longitude", "ip", "ipaddress",
    ]
    private static let partKeys = [
        "password", "passwd", "passphrase", "passcode", "secret", "token", "apikey", "accesskey", "privatekey", "authkey",
        "authoriz", "authoris", "authentic", "credential", "cookie", "session", "bearer", "csrf", "xsrf", "signature",
        "recoverycode", "verificationcode", "refreshkey", "clientkey", "emailaddress", "useremail", "phonenumber",
        "cardnumber", "accountnumber", "birth",
    ]

    // MARK: Random strings

    /// Whether a run of characters looks made by a machine rather than typed by a person.
    static func looksRandom(_ run: String) -> Bool {
        // Words joined with dots, dashes or underscores are judged one by one: com.pndaman.delune is not a token.
        let parts = run.split(whereSeparator: { "._-/=+~".contains($0) }).map(String.init)
        if parts.contains(where: randomPart) { return true }
        // Base64 breaks on + and /, so judge the whole thing as well once it has them.
        if run.count >= 20, run.contains(where: { "+=".contains($0) }) {
            return randomPart(run.filter { $0.isLetter || $0.isNumber })
        }
        // A secret chopped into short groups: AB12-CD34-EF56-GH78.
        let mixed = parts.filter { part in part.count >= 3 && part.contains(where: \.isNumber) && part.contains(where: \.isLetter) }
        return parts.count >= 3 && mixed.count >= 3
    }

    private static func randomPart(_ part: String) -> Bool {
        let characters = Array(part)
        let count = characters.count
        guard count >= 10 else { return false }
        let digits = characters.count(where: \.isNumber)
        let isHex = characters.allSatisfy(\.isHexDigit)
        if isHex, digits > 0, digits < count, count >= 12 { return true }
        if digits == count { return count >= 13 }

        var switches = 0, caseFlips = 0
        for (a, b) in zip(characters, characters.dropFirst()) {
            if a.isNumber != b.isNumber { switches += 1 }
            // HelloWorld goes lower to upper at each word; aBcD goes back and forth all the time.
            if a.isLowercase, b.isUppercase { caseFlips += 1 }
        }
        if digits > 0, switches >= 3, count >= 10 { return true }
        if digits > 0, count >= 20 { return true }
        guard count >= 16 else { return false }
        if Double(caseFlips) / Double(count) > 0.2 { return true }
        // Letters only: real words have vowels at a steady rate and few long runs of consonants.
        let vowels = characters.count(where: { "aeiouyAEIOUY".contains($0) })
        var run = 0, longest = 0
        for character in characters {
            run = "aeiouyAEIOUY".contains(character) ? 0 : run + 1
            longest = max(longest, run)
        }
        return Double(vowels) / Double(count) < 0.2 || longest >= 6
    }

    // MARK: Addresses

    /// `/albums/{id}?page` for `https://api.example.com/albums/8123?page=2`. No host, no values.
    public static func path(_ url: URL) -> String {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return "/" }
        var before = ""
        let segments = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: true).prefix(24).map { raw in
            defer { before = raw.lowercased() }
            // What follows names a person or opens a door, however ordinary it looks.
            if isSecret(key: before) || opaqueAfter.contains(before), raw != "me" { return "{id}" }
            return Self.segment(String(raw))
        }
        var result = "/" + segments.joined(separator: "/")
        let names = (parts.queryItems ?? []).map(\.name).filter { !$0.isEmpty }.prefix(12).map { name in
            let safe = text(String(name.prefix(40)))
            return safe == name && !looksRandom(name) ? name : hidden
        }
        if !names.isEmpty { result += "?" + names.joined(separator: "&") }
        return String(result.prefix(300))
    }

    private static let opaqueAfter: Set<String> = [
        "reset", "verify", "confirm", "invite", "invites", "invitation", "join", "magic", "unsubscribe", "activate",
        "user", "users", "u", "profile", "profiles", "member", "members", "account", "accounts",
    ]

    private static func segment(_ raw: String) -> String {
        let name = plain(raw.removingPercentEncoding ?? raw)
        if name.isEmpty { return "{id}" }
        if name.allSatisfy(\.isNumber) { return "{id}" }
        if name.contains("@") { return "{id}" }
        // ab-12, 0f3c, u_991: short, but still one row's name.
        let digits = name.count(where: \.isNumber)
        let version = name.count <= 4 && name.first?.lowercased() == "v" && name.dropFirst().allSatisfy(\.isNumber)
        if digits > 0, !version, name.allSatisfy({ $0.isHexDigit || $0 == "-" }), name.count >= 4 { return "{id}" }
        if digits >= 3, !version, !name.contains(".") { return "{id}" }
        if Patterns.uuid.matches(name) || Patterns.prefixed.matches(name) || looksRandom(name) { return "{id}" }
        // Anything a person could have typed, like a search in the path, isn't an address.
        if name.contains(where: { $0.isWhitespace || "=:,;&\"'<>{}".contains($0) }) || name.count > 60 { return "{id}" }
        let safe = text(name)
        return safe == name ? name : "{id}"
    }

    /// An address found inside text: scheme and host stay, the rest as in `path`.
    private static func address(in raw: String) -> String {
        guard let url = URL(string: raw), let scheme = url.scheme, let host = url.host() else { return hidden }
        let safeHost = looksRandom(host) ? hidden : host
        let port = url.port.map { ":\($0)" } ?? ""
        let path = Self.path(url)
        return "\(scheme)://\(safeHost)\(port)\(path == "/" && !raw.hasSuffix("/") ? "" : path)"
    }

    // MARK: Headers

    /// Only headers known to be harmless are kept; any other isn't even named.
    public static func headers(_ headers: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (name, value) in headers {
            let name = name.lowercased()
            guard keptHeaders.contains(name) else { continue }
            result[name] = String(text(String(value.prefix(200))).split(whereSeparator: \.isNewline).first ?? "")
        }
        return result
    }

    private static let keptHeaders: Set<String> = [
        "accept", "accept-language", "age", "allow", "cache-control", "content-encoding", "content-language", "content-length",
        "content-type", "date", "retry-after", "server", "x-ratelimit-limit", "x-ratelimit-remaining",
    ]

    // MARK: Bodies

    /// A body as text with its secrets hidden, at most `maxDetail` bytes. Never cuts first and looks later:
    /// a secret cut in half would no longer look like one.
    public static func body(_ data: Data, contentType: String?) -> String {
        guard !data.isEmpty else { return "" }
        let type = (contentType ?? "").lowercased()
        let binary = ["image/", "audio/", "video/", "font/", "octet-stream", "application/pdf", "application/zip"]
        if binary.contains(where: { type.contains($0) }) { return "\(data.count) bytes" }
        if data.count <= maxInput, let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
           object is [Any] || object is [String: Any] {
            let clean = json(object, depth: 0)
            if let out = try? JSONSerialization.data(withJSONObject: clean, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
                return cap(String(decoding: out, as: UTF8.self))
            }
        }
        // A form with files in it: the parts have no fixed shape, so nothing of it is kept.
        if type.contains("multipart/") { return "\(data.count) bytes" }
        guard let string = String(data: data.count <= maxInput ? data : cutAtCharacter(data.prefix(maxInput)), encoding: .utf8) else {
            return "\(data.count) bytes"
        }
        if type.contains("x-www-form-urlencoded") { return cap(form(string)) }
        // Leave out what a cut may have split.
        let whole = data.count <= maxInput ? string : String(string.dropLast(4096))
        return cap(text(whole))
    }

    private static func json(_ value: Any, depth: Int) -> Any {
        guard depth < 40 else { return hidden }
        switch value {
        case let object as [String: Any]:
            var result: [String: Any] = [:]
            for (key, value) in object {
                // The names can be data too: {"aidan@example.com": true}.
                let name = text(key)
                let secret = key.lowercased() == "code" ? isSecret(key: key, value: "\(value)") : isSecret(key: key)
                result[name] = secret && !(value is NSNull) ? hidden : json(value, depth: depth + 1)
            }
            // {"name": "password", "value": "hunter2"}
            if let label = labelled(object), isSecret(key: label) {
                for key in result.keys where ["value", "val", "data", "content", "text"].contains(key.lowercased()) { result[key] = hidden }
            }
            return result
        case let list as [Any]:
            // ["Authorization", "Bearer …"]
            if list.count == 2, let key = list[0] as? String, isSecret(key: key), key.count < 40 { return [text(key), hidden] }
            return list.map { json($0, depth: depth + 1) }
        case let string as String:
            // JSON packed inside a string.
            if let first = string.first(where: { !$0.isWhitespace }), "{[".contains(first), let inner = string.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: inner),
               let out = try? JSONSerialization.data(withJSONObject: json(object, depth: depth + 1), options: [.sortedKeys, .withoutEscapingSlashes]) {
                return String(decoding: out, as: UTF8.self)
            }
            return text(string)
        case let number as NSNumber:
            // A long number is an account, a card or a phone, not a count.
            return longNumber(number) ? hidden : number
        default:
            return value
        }
    }

    private static func longNumber(_ number: NSNumber) -> Bool {
        let digits = number.stringValue.prefix(while: { $0 != "." && $0 != "e" }).count(where: \.isNumber)
        return digits >= 13
    }

    private static func labelled(_ object: [String: Any]) -> String? {
        for (key, value) in object where ["name", "key", "field", "header", "type", "id"].contains(key.lowercased()) {
            if let label = value as? String, isSecret(key: label) { return label }
        }
        return nil
    }

    private static func form(_ string: String) -> String {
        string.split(separator: "&").map { pair in
            let name = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            return "\(text(name.removingPercentEncoding ?? name))=\(hidden)"
        }.joined(separator: "&")
    }

    /// Cuts to `maxDetail` bytes without breaking a character.
    static func cap(_ string: String) -> String {
        guard string.utf8.count > maxDetail else { return string }
        let end = "…"
        return String(decoding: cutAtCharacter(Data(string.utf8.prefix(maxDetail - end.utf8.count))), as: UTF8.self) + end
    }

    private static func cutAtCharacter(_ data: Data) -> Data {
        var data = Data(data)
        // Drop a trailing partial character: continuation bytes, then the byte that started it.
        var tail = data.count - 1, steps = 0
        while tail >= 0, steps < 4, data[tail] & 0b1100_0000 == 0b1000_0000 { tail -= 1; steps += 1 }
        guard tail >= 0 else { return data }
        let lead = data[tail]
        let length = lead < 0x80 ? 1 : lead >= 0xF0 ? 4 : lead >= 0xE0 ? 3 : lead >= 0xC0 ? 2 : 1
        if data.count - tail < length { data.removeSubrange(tail...) }
        return data
    }

    // MARK: Whole values

    public static func event(_ event: Event) -> Event {
        var clean = event
        clean.title = String(text(event.title).prefix(500))
        // Contents belong to failed calls and to logs that were already cut by the app.
        clean.detail = event.kind == .network && !event.isFailure ? nil : event.detail.map { cap(text($0)) }
        clean.level = event.level.flatMap { ["debug", "info", "warn", "error"].contains($0) ? $0 : nil }
        return clean
    }

    /// The last pass, over everything that would be sent.
    public static func recording(_ recording: Recording) -> Recording {
        var clean = recording
        clean.bug.quote = text(recording.bug.quote)
        clean.bug.title = recording.bug.title.flatMap { Title.typed(text($0)) }
        if recording.bug.titleBy == .phone, let title = clean.bug.title {
            // "password: x" is easy to spot in what he said, but not once a title has only the x.
            let said = [recording.bug.quote, recording.words.map(\.text).joined(separator: " ")]
            func all(_ texts: [String]) -> Set<String> { Set(texts.flatMap { $0.split(whereSeparator: \.isWhitespace) }.map { Quote.letters(String($0)) }) }
            let hidden = all(said).subtracting(all(said.map(text)))
            if title.split(separator: " ").contains(where: { hidden.contains(Quote.letters(String($0))) }) {
                clean.bug.title = Title.fallback(clean.bug.quote)
            }
        }
        clean.bug.titleBy = clean.bug.title == nil ? nil : recording.bug.titleBy
        clean.bug.place = recording.bug.place.map { String(text($0).prefix(60)) }
        clean.bug.app = text(recording.bug.app)
        clean.events = recording.events.map(event)
        clean.words = recording.words.map { Word(text: text($0.text), start: $0.start, end: $0.end) }
        clean.info = Info(
            app: text(recording.info.app), version: text(recording.info.version), build: String(recording.info.build.prefix(40)),
            phone: text(recording.info.phone), os: text(recording.info.os), connection: text(recording.info.connection),
            battery: text(recording.info.battery)
        )
        return clean
    }
}

enum Patterns {
    /// A compiled pattern. Matching with one is safe from any thread.
    struct Pattern: @unchecked Sendable {
        let expression: NSRegularExpression

        init(_ pattern: String, _ options: NSRegularExpression.Options = [.caseInsensitive]) {
            // The patterns are constants in this file and every one runs in the tests.
            expression = try! NSRegularExpression(pattern: pattern, options: options)
        }

        func replace(in text: String, with template: String) -> String {
            expression.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
        }

        func replace(in text: String, _ change: (String) -> String) -> String {
            replaceGroups(in: text) { change($0[0]) }
        }

        /// Gives the whole match first, then its groups. Matching the piece again by itself could come out differently.
        func replaceGroups(in text: String, _ change: ([String]) -> String) -> String {
            let matches = expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
            guard !matches.isEmpty else { return text }
            var result = "", from = text.startIndex
            for match in matches {
                guard let range = Range(match.range, in: text) else { continue }
                let groups = (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
                result += text[from..<range.lowerBound] + change(groups)
                from = range.upperBound
            }
            return result + text[from...]
        }

        func matches(_ text: String) -> Bool {
            expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
    }

    static let pem = Pattern("-----BEGIN[^-]*-----[\\s\\S]*?(-----END[^-]*-----|\\z)")
    /// Cookies hold many values, so the whole line goes.
    static let cookieLine = Pattern("\\b((?:set-)?cookie)\"?\\s*[:=][^\\r\\n]*")
    static let authLine = Pattern("\\b((?:proxy-)?authorization|x-api-key|x-auth-token)(\"?\\s*[:=])[^\\r\\n]*")
    static let scheme = Pattern("\\b(bearer|basic|digest|negotiate)\\s+(?!hidden\\b)[A-Z0-9._~+/=:-]{6,}")
    static let url = Pattern("\\b[a-z][a-z0-9+.-]{1,15}://(?:\\{id\\}|[^\\s\"'<>\\\\)\\]}])+")
    static let tag = Pattern("<([A-Z][A-Z0-9_:.\\-]{0,60})((?:\\s[^<>]{0,2000})?)>([^<]*)")
    static let filled = Pattern("(\\svalue\\s*=\\s*)(?:\"[^\"]*\"|'[^']*'|[^\\s>]+)")
    /// "key": "value", also when it's escaped inside another string or cut off before the closing quote.
    /// The closing quote has as many backslashes as the opening one. With none, the rest of the text goes.
    static let keyQuoted = Pattern("(?<![A-Z0-9_.\\-])([A-Z0-9_.\\-]{2,}+)(\\\\*[\"']?\\)?\\s*(?:[:=]|=>)\\s*)(?:(\\\\*)\"[\\s\\S]*?(?:(?<!\\\\)\\3\"|\\z)|(\\\\*)'[\\s\\S]*?(?:(?<!\\\\)\\4'|\\z))")
    /// key=value, "key": value, and "password is value" unless that only says it was wrong.
    static let keyPlain = Pattern("(?<![A-Z0-9_.\\-])([A-Z0-9_.\\-]{2,}+)(\\\\*[\"']?\\)?\\s*(?:[:=]|=>)\\s*|\\s+is\\s+(?!(?:missing|wrong|incorrect|invalid|required|expired|empty|nil|null)\\s*(?:[.,;!\"'\\r\\n]|\\z)))(?!hidden\\b)[^\\s\"',;&}\\]\\\\)][^\\r\\n,;&\"'}\\])]*")
    static let email = Pattern("(?<![A-Z0-9._%+'\\-])[A-Z0-9._%+'\\-]++\\s?(?:@|\\(at\\)|\\[at\\])\\s?[A-Z0-9\\-]{1,63}(?:\\.[A-Z0-9\\-]{1,63})+")
    /// Tokens that say what they are.
    static let prefixed = Pattern("\\b(?:gh[pousr]_[A-Z0-9]{8,}|github_pat_[A-Z0-9_]{8,}|sk-[A-Z0-9_\\-]{8,}|[spr]k_(?:live|test)_[A-Z0-9]{6,}|xox[a-z]-[A-Z0-9\\-]{6,}|A[KS]IA[A-Z0-9]{12,}|AIza[A-Z0-9_\\-]{16,}|ya29\\.[A-Z0-9_\\-]{8,}|eyJ[A-Z0-9_\\-]{6,}(?:\\.[A-Z0-9_\\-]*){0,4}|glpat-[A-Z0-9_\\-]{8,}|sbp_[A-Z0-9]{8,}|sntr[a-z]+_[A-Z0-9_=\\-]{8,})")
    /// Cards, phones and accounts: 11 digits or more, however they're grouped.
    static let longDigits = Pattern("(?<![A-Z0-9.])\\+?\\d(?:[ \\-()]{0,2}\\d){10,}(?![A-Z0-9])")
    static let uuid = Pattern("[0-9a-f]{8}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{12}")
    static let blob = Pattern("[A-Z0-9_\\-.+/=~]{10,}")
}
