import Foundation
import MothCore
import Speech

print("available", SpeechTranscriber.isAvailable, "supported", await SpeechTranscriber.supportedLocales.map(\.identifier).sorted())
print("dictation", await DictationTranscriber.supportedLocales.map(\.identifier).sorted().filter { $0.hasPrefix("en") })
print("za", String(describing: await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en_ZA"))), String(describing: await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en_ZA"))))
let clock = ContinuousClock()
for file in CommandLine.arguments.dropFirst() {
    let start = clock.now
    let words = await Transcriber.words(in: URL(filePath: file))
    print(file, clock.now - start, words.map { "\($0.text)@\(String(format: "%.2f-%.2f", $0.start, $0.end))" })
    print("QUOTE", Quote.pick(from: words) ?? "nil")
}
