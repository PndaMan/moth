import Foundation
import Testing
@testable import MothCore

@Suite struct TitleTests {
    @Test(arguments: [
        ("I tap the album and it’s just blank", "I tap the album and it’s just blank"),
        ("Okay so when I open the album the page is just blank", "I open the album the page is just blank"),
        ("The second photo never loads when I scroll back up to the top of the feed", "The second photo never loads"),
        ("Scrolling down the list of every artist, the whole app freezes for a second", "The whole app freezes for a second"),
        ("Blank.", "Blank"),
        ("Slow…", "Slow"),
    ])
    func fromHisWords(quote: String, title: String) {
        #expect(Title.fallback(quote) == title)
    }

    @Test func noWordsNoTitle() {
        #expect(Title.fallback("") == nil && Title.fallback(" … ") == nil && Title.fallback("...") == nil)
        #expect(MothCore.Bug(app: "delune", quote: "", duration: 1, recordedAt: .now).name == "Untitled bug")
    }

    /// Whatever goes in, what comes out fits and is whole.
    @Test func alwaysFits() {
        var random = SystemRandomNumberGenerator()
        let some = ["the", "album", "blank", "and", "when", "…", "it’s", "disappears,", "Donaudampfschifffahrtsgesellschaft", "a", "wrong.", "👩‍👩‍👧",
                    String(repeating: "x", count: 60), "\n", "but", "—", "歌单打开是空的"]
        for _ in 0..<4000 {
            let text = (0..<Int.random(in: 0...20, using: &random)).map { _ in some.randomElement(using: &random)! }.joined(separator: " ")
            for title in [Title.fallback(text), Title.typed(text), Title.checked(text, app: "delune"), MothCore.Bug(app: "a", quote: text, duration: 1, recordedAt: .now).name] {
                guard let title else { continue }
                #expect(!title.isEmpty && title.count <= Title.longest && !title.contains("…") && !title.contains("...") && !title.contains("\n"), "\(text)")
                #expect(title.split(separator: " ").allSatisfy { text.contains($0) || text.contains($0.dropFirst()) || title == Title.none || text.lowercased().contains($0.lowercased()) || $0.count == 40 }, "\(title) from \(text)")
            }
        }
    }

    @Test(arguments: [
        ("Album opens empty", "Album opens empty"),
        ("\"Album Opens Empty.\"", "Album opens empty"),
        ("Title: album opens empty\n", "Album opens empty"),
        ("**Album opens empty**", "Album opens empty"),
        ("Album opens empty in delune", "Album opens empty"),
        ("Delune: album opens empty", "Album opens empty"),
        ("Low Tide Opens Empty", "Low Tide opens empty"),
        ("iPhone gets hot", "iPhone gets hot"),
        ("Unable to help here", nil),
        ("Crash", nil),
        ("", nil),
        ("I'm sorry, but I can't help with that request.", nil),
        ("Album opens empty\nCover missing", nil),
        ("The album page shows nothing after tapping", nil),
        ("Album. It is empty", nil),
        ("Misinterpretation of synchronisation errors", nil),
    ] as [(String, String?)])
    func fromAModel(answer: String, title: String?) {
        let said = "I open an album on my iPhone like Low Tide and it's empty".split(separator: " ").map { Word(text: String($0), start: 0, end: 0) }
        #expect(Title.checked(answer, app: "delune", said: said) == title)
    }

    @Test func whatHeTypes() {
        #expect(Title.typed("  Cover \n is gone ") == "Cover is gone")
        #expect(Title.typed(" \n") == nil)
        #expect(Title.typed("What?!") == "What?!")
        #expect(Title.typed("One two three four five six seven eight nine") == "One two three four five six seven eight")
        #expect(Title.typed(String(repeating: "a", count: 50))?.count == 40)
    }

    @Test func whereItBroke() {
        func screen(_ at: Double, _ name: String) -> Event { Event(at: at, kind: .screen, title: name) }
        let events = [screen(0, "Library"), screen(6, "Album"), screen(12, "Settings"), Event(at: 6.5, kind: .tap, title: "x")]
        // "it’s just blank" ends at 7.1.
        #expect(Quote.place(words: Samples.words, events: events) == "Album")
        #expect(Quote.place(words: [], events: events) == "Settings")
        #expect(Quote.place(words: Samples.words, events: [screen(9, "Settings")]) == nil)
        #expect(Quote.place(words: Samples.words, events: []) == nil)
    }

    /// Lists and recordings from before titles.
    @Test func olderFilesOpen() throws {
        let old = #"{"app":"delune","duration":14,"id":7,"localID":"00000000-0000-4000-8000-000000000000","quote":"It’s just blank","recordedAt":"2026-12-26T19:04:00Z","state":"fixed","fix":{"summary":"Songs load."}}"#
        let bug = try MothJSON.decode([MothCore.Bug].self, from: Data("[\(old)]".utf8))[0]
        #expect(bug.title == nil && bug.titleBy == nil && bug.place == nil && bug.fix?.before == nil)
        #expect(bug.name == "It’s just blank")
        let recording = try MothJSON.decode(Recording.self, from: Data(#"{"bug":\#(old),"words":[],"events":[],"info":{"app":"","version":"","build":"","phone":"","os":"","connection":"","battery":""},"edit":{"strokes":[],"hides":[]}}"#.utf8))
        #expect(recording.bug == bug)
    }

    @Test func whatHeCutsLeavesTheTitle() {
        var recording = Samples.recording
        recording.edit = Edit(trim: 0...8)
        recording.bug.title = "No songs here"
        #expect(recording.burned().bug.title == "It’s just blank")
        recording.bug.title = "Album is blank"
        #expect(recording.burned().bug.title == "Album is blank")
        recording.bug.title = "Song is missing"
        #expect(recording.burned().bug.title == "It’s just blank", "He said songs, and that part is gone")
        recording.edit = Edit(trim: 7.5...9)
        #expect(recording.burned().bug.quote == "" && recording.burned().bug.title == nil && recording.burned().bug.name == Title.none)
        recording.edit = Edit(trim: 0...8)
        recording.events.append(Event(at: 11, kind: .screen, title: "Diary"))
        recording.bug.place = "Diary"
        #expect(recording.burned().bug.place == "Albums")
        (recording.bug.title, recording.bug.titleBy) = ("No songs here", .him)
        #expect(recording.burned().bug.title == "No songs here")
    }

    @Test func secretsStayOutOfTitles() {
        var recording = Samples.recording
        recording.bug.title = "Mail to aidan@example.com fails"
        let clean = Sanitizer.recording(recording)
        #expect(clean.bug.title?.contains("example.com") == false)
        #expect((clean.bug.title?.count ?? 0) <= Title.longest)

        // The label is gone in the title, so only what he said shows that it's a secret.
        let said = "I log in with password: hunter2zebra because login is broken"
        recording.words = said.split(separator: " ").enumerated().map { Word(text: String($1), start: Double($0), end: Double($0) + 0.5) }
        recording.bug.quote = said
        for title in [Title.fallback(said), "Hunter2zebra login broken"] {
            recording.bug.title = title
            #expect(Sanitizer.recording(recording).bug.name.lowercased().contains("hunter2") == false)
        }
        recording.bug.title = "Log in with password"
        #expect(Sanitizer.recording(recording).bug.title == "Log in with password")
    }
}
