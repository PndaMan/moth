import Foundation
import MothCore
import Testing
@testable import Moth

@Suite(.serialized) @MainActor struct TitlerTests {
    nonisolated private static let words = "Okay so I tap the album and it's just blank."
        .split(separator: " ").enumerated().map { Word(text: String($1), start: Double($0) * 0.3, end: Double($0) * 0.3 + 0.25) }

    @Test nonisolated func asksOnceMore() async {
        var answers = ["The album page that I open is completely blank every time", "Album Opens Empty."], prompts: [String] = []
        let title = await Titler.ask(words: Self.words, quote: "It's just blank", app: "delune") { prompt in
            prompts.append(prompt)
            return answers.removeFirst()
        }
        #expect(title == "Album opens empty" && prompts.count == 2 && prompts[0].contains("tap the album"))
    }

    @Test nonisolated func refusalsAndErrorsAreNoTitle() async {
        #expect(await Titler.ask(words: Self.words, quote: "x", app: "a") { _ in "I'm sorry, I can't help with that." } == nil)
        #expect(await Titler.ask(words: Self.words, quote: "x", app: "a") { _ in throw CancellationError() } == nil)
    }

    @Test func aLongTalkIsCutToWhatMatters() {
        let many = (0..<4000).map { Word(text: $0 == 3000 ? "blank" : "word\($0)", start: Double($0), end: Double($0) + 0.5) }
        let prompt = Titler.prompt(many, "blank")
        #expect(prompt.count < 1400 && prompt.contains("word2999 blank word3001"))
    }

    /// Whatever this Mac's or phone's model does, a name comes back whole or not at all, and in time.
    @Test nonisolated func theRealModelIsSafeToAsk() async {
        let start = ContinuousClock.now, title = await Titler.phone(Self.words, "I tap the album and it's just blank", "delune")
        print("The model says: \(title ?? "nothing")")
        #expect((title?.count ?? 0) <= Title.longest && ContinuousClock.now - start < .seconds(25))
    }

    private func make(_ drafts: Drafts, _ titler: @escaping Titler.Write) async throws -> (Recording, URL) {
        let folder = try Film.folder()
        _ = try await Film.screen(in: folder, seconds: 1)
        return try await MothRecorder.make(folder: folder, told: [], again: nil, at: .now, info: Info(), drafts: drafts, titler: titler)
    }

    /// He said nothing here, so the draft gets its words by hand, and then the late title.
    @Test func aLateTitleLandsUnlessHeWasFaster() async throws {
        let drafts = Drafts(root: Film.file("drafts"))
        let store = GitHubStore(drafts: drafts, films: Films(root: Film.file("films")), token: nil)
        let (recording, _) = try await make(drafts) { _, _, _ in Issue.record("Nothing was said"); return nil }
        let id = recording.bug.localID
        drafts.name(id, "Album opens empty")
        for _ in 0..<100 where store.bugs.first?.name != "Album opens empty" { try await Task.sleep(for: .milliseconds(20)) }
        #expect(store.bugs.first?.name == "Album opens empty" && store.bugs.first?.titleBy == .phone)
        try await store.rename(recording.bug, to: "Cover is gone")
        drafts.name(id, "Something else")
        #expect(drafts.load(id)?.bug.title == "Cover is gone")
    }

    @Test nonisolated func nobodyWaitsForAStuckModel() async {
        let start = ContinuousClock.now
        let answer: String? = await Patience.answer(within: .milliseconds(100)) {
            // Deaf to being cancelled, like a model that hangs.
            await withCheckedContinuation { continuation in DispatchQueue.global().asyncAfter(deadline: .now() + 3) { continuation.resume(returning: "late") } }
        }
        #expect(answer == nil && ContinuousClock.now - start < .seconds(1))
    }
}
