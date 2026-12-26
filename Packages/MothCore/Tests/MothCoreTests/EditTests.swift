import Foundation
import Testing
@testable import MothCore

@Suite struct EditTests {
    @Test func trimStaysInsideTheVideo() {
        #expect(Edit().kept(of: 10) == 0...10)
        #expect(Edit(trim: 2...8).kept(of: 10) == 2...8)
        #expect(Edit(trim: -3...80).kept(of: 10) == 0...10)
        #expect(Edit(trim: 9.9...9.9).kept(of: 10) == 9.5...10)
        #expect(Edit(trim: 4...4).kept(of: 10) == 4...4.5)
        #expect(Edit(trim: 50...60).kept(of: 10) == 9.5...10)
        #expect(Edit(trim: 0...5).kept(of: 0.2) == 0...0.2)
        #expect(Edit(trim: 0...5).kept(of: .nan) == 0...0)
    }

    @Test func burningMovesEverything() {
        var recording = Samples.recording
        recording.edit.trim = 5...12
        let burned = recording.burned()
        #expect(burned.bug.duration == 7)
        #expect(burned.edit.isEmpty)
        #expect(burned.words.first?.text == "and")
        #expect(abs((burned.words.first?.start ?? 0) - 0.9) < 0.0001)
        #expect(burned.events.map(\.title) == ["Low Tide", "/albums/{id}", "Track list failed to load", "/covers/{id}"])
        #expect(burned.events[0].at == 0)
        #expect(burned.bug.quote == "It’s just blank")
        #expect(abs((burned.drawnAt?.first ?? 0) - 0.9) < 0.0001 && burned.drawnAt?.count == 1)
        // Sending again burns nothing twice and forgets nothing.
        #expect(burned.burned().drawnAt == burned.drawnAt)
        recording.edit.trim = 7...12
        #expect(recording.burned().drawnAt == [0])
        recording.edit.trim = 1...5
        #expect(recording.burned().drawnAt == [])
    }

    /// Cutting the sentence out of the video takes it off the card too.
    @Test func cuttingTheQuoteChangesIt() {
        var recording = Samples.recording
        recording.edit.trim = 9...13
        #expect(recording.burned().bug.quote == "There should be songs here")
    }

    @Test func hidesCoverWholePixels() throws {
        let hide = Hide(x: 0.101, y: 0.101, width: 0.2, height: 0.2)
        let pixels = try #require(hide.pixels(width: 100, height: 100))
        #expect(pixels == (10, 10, 21, 21))
        #expect(Hide(x: 0.5, y: 0.5, width: -0.2, height: -0.2).clamped == Hide(x: 0.3, y: 0.3, width: 0.2, height: 0.2))
        #expect(Hide(x: 0.9, y: 0.9, width: 5, height: 5).pixels(width: 10, height: 10)! == (9, 9, 1, 1))
        #expect(Hide(x: 1.2, y: 0, width: 1, height: 1).clamped == nil)
        #expect(Hide(x: 0, y: 0, width: 0, height: 1).clamped == nil)
        #expect(Hide(x: .nan, y: 0, width: 1, height: 1).clamped == nil)
    }

    @Test(arguments: [(1206, 2622), (1320, 2868), (2622, 1206), (393, 852), (1, 1), (3000, 3001)])
    func exportFits(_ width: Int, _ height: Int) {
        let plan = ExportPlan(width: width, height: height)
        #expect(plan.width % 2 == 0 && plan.height % 2 == 0)
        #expect(max(plan.width, plan.height) <= 1920)
        #expect(plan.width <= max(width + 1, 2))
        #expect((plan.videoBitRate + ExportPlan.audioBitRate) * 60 / 8 < ExportPlan.bytesPerMinute * 3 / 4)
        if width > 2 { #expect(abs(Double(plan.width) / Double(plan.height) - Double(width) / Double(height)) < 0.01) }
    }
}

@Suite struct QuoteTests {
    private func words(_ text: String) -> [Word] {
        text.split(separator: " ").enumerated().map { Word(text: String($1), start: Double($0) * 0.4, end: Double($0) * 0.4 + 0.3) }
    }

    @Test(arguments: [
        ("Okay so I tap the album and it’s just blank. There should be songs here.", "I tap the album and it’s just blank"),
        ("I open the app. I press play. Play does nothing until I tap it twice.", "Play does nothing until I tap it twice"),
        ("look at this", "Look at this"),
        ("I vote once but it counted two", "I vote once but it counted two"),
        ("um so", "Um so"),
    ]) func saysWhatBroke(_ said: String, quote: String) {
        #expect(Quote.pick(from: words(said)) == quote)
    }

    @Test func pausesSplitSentences() {
        #expect(Quote.pick(from: Samples.words) == "And it’s just blank" || Quote.pick(from: Samples.words) == "It’s just blank")
        #expect(Quote.pick(from: []) == nil)
        #expect(Quote.pick(from: [Word(text: "  ", start: 0, end: 1)]) == nil)
    }

    @Test func staysShort() throws {
        let quote = try #require(Quote.pick(from: words(String(repeating: "broken page ", count: 60))))
        #expect(quote.count <= Quote.longest)
    }
}

@Suite struct TimelineTests {
    @Test func silentStartIsLeftOut() {
        let line = Timeline(videoStart: 105, videoDuration: 10, pieces: [VoicePiece(file: "a", start: 100, duration: 20, source: .app)], spokeAt: 107)
        #expect(line.zero == 105 && line.held == 0 && line.duration == 10)
        #expect(line.voice == [.init(file: "a", from: 5, duration: 10, at: 0)])
        #expect(line.place(106) == 1)
        #expect(line.place(104) == nil && line.place(116) == nil)
        #expect(line.place(104.9) == 0 && line.place(115.1) == 10)
    }

    /// He talks while Apple's sheet is up: the video waits for the screen, holding its first frame.
    @Test func earlyWordsAreKept() {
        let line = Timeline(videoStart: 105, videoDuration: 10, pieces: [VoicePiece(file: "a", start: 100, duration: 20, source: .app)], spokeAt: 101.35)
        #expect(abs(line.zero - 101) < 1e-9 && abs(line.held - 4) < 1e-9 && abs(line.duration - 14) < 1e-9)
        #expect(line.voice.count == 1 && abs(line.voice[0].from - 1) < 1e-9 && line.voice[0].at == 0)
        #expect(Timeline(videoStart: 105, videoDuration: 1, pieces: [], spokeAt: 90).held == 0)
    }

    /// A phone call or another app takes the microphone for a while; the broadcast's own fills the hole.
    @Test func broadcastFillsGaps() {
        let line = Timeline(videoStart: 100, videoDuration: 10, pieces: [
            VoicePiece(file: "b", start: 99, duration: 20, source: .broadcast),
            VoicePiece(file: "a1", start: 98, duration: 4, source: .app),
            VoicePiece(file: "a2", start: 106, duration: 10, source: .app),
        ], spokeAt: nil)
        #expect(line.voice == [
            .init(file: "a1", from: 2, duration: 2, at: 0), .init(file: "b", from: 3, duration: 4, at: 2),
            .init(file: "a2", from: 0, duration: 4, at: 6),
        ])
    }

    @Test func piecesNeverOverlap() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            let pieces = (0..<Int.random(in: 0...6, using: &random)).map { n in
                VoicePiece(file: "\(n)", start: .random(in: 90...115), duration: .random(in: 0...12), source: Bool.random() ? .app : .broadcast)
            }
            let line = Timeline(videoStart: 100, videoDuration: 10, pieces: pieces, spokeAt: Bool.random() ? .random(in: 90...112) : nil)
            #expect(line.held >= 0 && line.duration >= 10)
            var end = 0.0
            for insert in line.voice {
                #expect(insert.at >= end - 1e-9 && insert.from >= 0 && insert.duration > 0)
                end = insert.at + insert.duration
                let piece = pieces.first { $0.file == insert.file }!
                #expect(insert.from + insert.duration <= piece.duration + 1e-9)
            }
            #expect(end <= line.duration + 1e-9)
        }
    }
}

@Suite struct JSONTests {
    static let fixture = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/recording.json")

    /// The file `tools/moth.py` and Moth agree on. Run with MOTH_WRITE_FIXTURE=1 to write it again after a change.
    @Test func matchesTheFixture() throws {
        let data = try MothJSON.encode(Samples.recording)
        if ProcessInfo.processInfo.environment["MOTH_WRITE_FIXTURE"] == "1" { try data.write(to: Self.fixture) }
        let saved = try Data(contentsOf: Self.fixture)
        #expect(try MothJSON.decode(Recording.self, from: saved) == Samples.recording)
        #expect(String(decoding: data, as: UTF8.self) == String(decoding: saved, as: UTF8.self))
    }
}
