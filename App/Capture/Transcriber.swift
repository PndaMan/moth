import AVFoundation
import MothCore
import Speech

/// Writes down what he said, with the time of every word. It all happens on the phone.
enum Transcriber {
    /// Downloads the speech model if it isn't on the phone yet. Worth calling once, early.
    static func prepare() async {
        guard let (module, _) = await module() else { return }
        try? await AssetInventory.assetInstallationRequest(supporting: [module])?.downloadAndInstall()
    }

    /// The words in a sound file, timed from its start. Empty if there are none, nil if it didn't work.
    static func words(in file: URL) async -> [Word]? {
        guard let (module, results) = await module(), let sound = try? AVAudioFile(forReading: file), sound.length > 0 else { return nil }
        let length = Double(sound.length) / sound.processingFormat.sampleRate
        let work = Task { await write(file, module, results) }
        // A missing model without a network must not keep the recording from him. The race isn't a task group, because
        // that would wait for the loser too, and a download that's stuck doesn't always listen when it's cancelled.
        return await withCheckedContinuation { continuation in
            let answer = First(continuation)
            Task { answer.give(await work.value) }
            Task {
                // This clock stands still while the phone sleeps, and so does the work.
                try? await Task.sleep(for: .seconds(max(20, length)), clock: .suspending)
                answer.give(nil)
                work.cancel()
            }
        }
    }

    private static func write(_ file: URL, _ module: any SpeechModule, _ results: Texts) async -> [Word]? {
        do {
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                try await request.downloadAndInstall()
            }
            async let words = collect(results)
            let analyzer = SpeechAnalyzer(modules: [module])
            if let end = try await analyzer.analyzeSequence(from: AVAudioFile(forReading: file)) {
                try await analyzer.finalizeAndFinish(through: end)
            } else {
                await analyzer.cancelAndFinishNow()
            }
            return try await words
        } catch { return nil }
    }

    /// The closest language this phone can write down: his own, else any English.
    ///
    /// Apple has no South African English, and calls American the closest to it. British hears it better, so any English
    /// from outside North America goes there first.
    static func order(for own: Locale) -> [Locale] {
        let region = own.region?.identifier ?? ""
        let british = Locale(identifier: "en_GB"), american = Locale(identifier: "en_US")
        guard own.language.languageCode?.identifier == "en" else { return [own, british, american] }
        return ["US", "CA", "AU", "IN", "GB", "IE", "NZ"].contains(region) ? [own, british, american] : [british, own, american]
    }

    private static func locale(_ supported: (Locale) async -> Locale?) async -> Locale? {
        for wanted in order(for: Choices.language ?? .current) {
            if let found = await supported(wanted) { return found }
        }
        return nil
    }

    private typealias Texts = AsyncThrowingStream<AttributedString, any Error>

    private static func module() async -> (any SpeechModule, Texts)? {
        if SpeechTranscriber.isAvailable, let locale = await locale({ await SpeechTranscriber.supportedLocale(equivalentTo: $0) }) {
            let module = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
            return (module, texts(module.results) { $0.text })
        }
        if let locale = await locale({ await DictationTranscriber.supportedLocale(equivalentTo: $0) }) {
            let module = DictationTranscriber(
                locale: locale, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [], attributeOptions: [.audioTimeRange]
            )
            return (module, texts(module.results) { $0.text })
        }
        return nil
    }

    private static func texts<Results: AsyncSequence & Sendable>(
        _ results: Results, _ text: @escaping @Sendable (Results.Element) -> AttributedString
    ) -> Texts where Results.Element: Sendable {
        Texts { continuation in
            let task = Task {
                do {
                    for try await result in results { continuation.yield(text(result)) }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func collect(_ texts: Texts) async throws -> [Word] {
        var words: [Word] = []
        for try await text in texts {
            for run in text.runs {
                guard let range = run[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self] else { continue }
                words += split(String(text[run.range].characters), from: range.start.seconds, to: range.end.seconds)
            }
        }
        return joined(words)
    }

    /// A stretch can hold several words; they share its time by their length.
    static func split(_ text: String, from start: TimeInterval, to end: TimeInterval) -> [Word] {
        let parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let letters = parts.reduce(0) { $0 + $1.count }
        guard letters > 0, start.isFinite, end >= start else { return [] }
        var at = start
        return parts.map { part in
            let next = at + (end - start) * Double(part.count) / Double(letters)
            defer { at = next }
            return Word(text: part, start: at, end: next)
        }
    }

    /// Puts a full stop that came as its own stretch back on its word.
    static func joined(_ words: [Word]) -> [Word] {
        words.reduce(into: []) { result, word in
            if let last = result.last, !word.text.contains(where: { $0.isLetter || $0.isNumber }) {
                result[result.count - 1] = Word(text: last.text + word.text, start: last.start, end: max(last.end, word.end))
            } else {
                result.append(word)
            }
        }
    }
}

/// Takes the first answer and ignores the rest.
private final class First: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<[Word]?, Never>?

    init(_ continuation: CheckedContinuation<[Word]?, Never>) { self.continuation = continuation }

    func give(_ words: [Word]?) {
        let waiting = lock.withLock { () -> CheckedContinuation<[Word]?, Never>? in
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(returning: words)
    }
}
