import AVFoundation
import MothCore
import Testing
@testable import Moth

@Suite(.serialized) struct VideoTests {
    @Test func filmsTheScreen() async throws {
        let folder = try Film.folder()
        let notes = try await Film.screen(in: folder, seconds: 3)
        #expect(notes.finished && notes.problem == nil)
        #expect(abs(notes.duration - 3) < 0.7)
        let asset = AVURLAsset(url: folder.screen)
        // Up to the last change on the screen; the rest is for the composer.
        #expect(try await asset.load(.duration).seconds > 2.8)
        #expect(try await Film.color(folder.screen, x: 0.5, y: 0.5, at: 0.5).r < 90)
        #expect(try await Film.color(folder.screen, x: 0.5, y: 0.5, at: 2.5).r > 160)
    }

    /// ReplayKit's clock is the phone's. If it ever isn't, the film still lands in the right place.
    @Test func bringsAnotherClockOver() async throws {
        let folder = try Film.folder()
        let writer = ScreenWriter(folder: folder)
        for step in 0..<10 { try writer.add(picture: Film.picture(gray: 40, at: 5 + Double(step) / 10)) }
        await writer.finish()
        let notes = try #require(ScreenNotes.read(folder))
        #expect(abs(notes.start - Film.now) < 5)
    }

    /// iOS killed the extension: nobody closed the film.
    @Test func aFilmCutOffIsStillAFilm() async throws {
        let folder = try Film.folder()
        let writer = ScreenWriter(folder: folder)
        let start = Film.now - 6
        for step in 0..<60 {
            try writer.add(picture: Film.picture(gray: step < 20 ? 40 : 200, at: start + Double(step) / 10))
            // The app is silent at first.
            if step > 25 { writer.add(sound: try Film.sound(at: start + Double(step) / 10)) }
            try await Task.sleep(for: .milliseconds(12))
        }
        try await Task.sleep(for: .milliseconds(1200))
        #expect(folder.isFilming())
        #expect(ScreenNotes.read(folder)?.finished == false)
        // A copy is what a killed writer leaves; the writer itself still holds the original.
        let copy = try Film.folder()
        for name in ["screen.mov", "screen.json", "sound.m4a"] {
            try FileManager.default.copyItem(at: folder.url.appending(path: name), to: copy.url.appending(path: name))
        }
        #expect(try await Composer.hasPicture(copy.screen))
        #expect(await BroadcastEngine.rescue(copy))
        #expect((ScreenNotes.read(copy)?.duration ?? 0) > 2)
        #expect(try await Film.color(copy.screen, x: 0.5, y: 0.5, at: 0.5).r < 90)
        #expect(try await AVURLAsset(url: copy.sound).load(.duration).seconds > 1)
        await writer.finish()
        try await Task.sleep(for: .seconds(4.5))
        #expect(!folder.isFilming())
    }

    @Test func emptyFilmSaysSo() async throws {
        let folder = try Film.folder()
        let writer = ScreenWriter(folder: folder)
        await writer.finish()
        await writer.finish()
        #expect(ScreenNotes.read(folder)?.problem != nil)
        #expect(await BroadcastEngine.rescue(folder) == false)
    }

    /// He talks for two seconds before the screen is on.
    @Test func joinsVoiceAndScreen() async throws {
        let folder = try Film.folder()
        let notes = try await Film.screen(in: folder, seconds: 3)
        try Film.voice(in: folder, start: notes.start - 2, seconds: 5)
        let pieces = VoiceRecorder.pieces(in: folder.url)
        #expect(pieces.count == 1 && abs(pieces[0].duration - 5) < 0.01 && abs(pieces[0].start - (notes.start - 2)) < 0.001)
        let line = Timeline(videoStart: notes.start, videoDuration: notes.duration, pieces: pieces, spokeAt: notes.start - 1.65)
        let target = Film.file("join.mov")
        try await Composer.join(folder: folder, notes: notes, line: line, to: target)
        let asset = AVURLAsset(url: target)
        #expect(abs(try await asset.load(.duration).seconds - line.duration) < 0.3)
        #expect(abs(line.held - 2) < 0.01)
        // Held first frame, then the film.
        #expect(try await Film.color(target, x: 0.5, y: 0.5, at: 1).r < 90)
        #expect(try await Film.color(target, x: 0.5, y: 0.5, at: 4.6).r > 160)
        #expect(await SoundTracks.voices(in: try await asset.loadTracks(withMediaType: .audio)).count == 1)
        let bars = await Loudness.bars(in: target, count: 10)
        #expect(bars[2] > 0.5)

        let sent = Film.file("sent.mp4")
        try await Exporter.export(target, edit: Edit(), to: sent)
        #expect(abs(try await AVURLAsset(url: sent).load(.duration).seconds - line.duration) < 0.3)
        #expect(try await Film.color(sent, x: 0.5, y: 0.5, at: 1).r < 90)
        #expect(try await Film.color(sent, x: 0.5, y: 0.5, at: 4.6).r > 160)
    }

    /// A phone call cut his voice in two while the app was playing something.
    @Test func piecesMakeOneVoice() async throws {
        let folder = try Film.folder()
        let notes = try await Film.screen(in: folder, seconds: 4, sound: true)
        try Film.voice(in: folder, start: notes.start, seconds: 1)
        try Film.voice(in: folder, start: notes.start + 2, seconds: 1)
        let line = Timeline(videoStart: notes.start, videoDuration: notes.duration, pieces: VoiceRecorder.pieces(in: folder.url), spokeAt: nil)
        let target = Film.file("pieces.mov")
        try await Composer.join(folder: folder, notes: notes, line: line, to: target)
        let asset = AVURLAsset(url: target), sounds = try await asset.loadTracks(withMediaType: .audio)
        #expect(sounds.count == 2)
        #expect(await SoundTracks.voices(in: sounds).count == 1)
        // A player has to play both at once, not offer a choice of language.
        for sound in sounds { #expect(try await sound.load(.isEnabled)) }
        #expect(try await asset.loadMediaSelectionGroup(for: .audible) == nil)
        let bars = await Loudness.bars(in: target, count: 40)
        let loud = [0.5, 1.5, 2.5, 3.5].map { bars[Int($0 / line.duration * 40)] > 0.4 }
        #expect(loud == [true, false, true, false], "\(bars)")
        let sent = Film.file("pieces.mp4")
        try await Exporter.export(target, edit: Edit(), to: sent)
        #expect(try await AVURLAsset(url: sent).loadTracks(withMediaType: .audio).count == 1)
    }

    /// Half a second of sound got lost: the words after it must not slide forward.
    @Test func lostSoundStartsANewPiece() throws {
        let folder = try Film.folder()
        let writer = PieceWriter(folder: folder.url) { _ in }
        let buffer = Film.tone(seconds: 0.1)
        for start in [100, 100.1, 100.2, 100.8, 100.9] {
            writer.write(buffer, AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: start)))
        }
        writer.close()
        writer.write(buffer, AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: 101)))
        let pieces = VoiceRecorder.pieces(in: folder.url)
        #expect(pieces.map { ($0.start * 10).rounded() } == [1000, 1008])
        #expect(pieces.map { ($0.duration * 10).rounded() } == [3, 2])
    }

    @Test func burnsTheEditIn() async throws {
        let folder = try Film.folder()
        let notes = try await Film.screen(in: folder, seconds: 4, split: true)
        let line = Timeline(videoStart: notes.start, videoDuration: notes.duration, pieces: [], spokeAt: nil)
        let source = Film.file("source.mov"), target = Film.file("out.mp4")
        try await Composer.join(folder: folder, notes: notes, line: line, to: source)
        let edit = Edit(
            trim: 1...3.5, strokes: [Stroke(points: [Point(x: 0.7, y: 0.8), Point(x: 0.9, y: 0.8)], from: 2.2)],
            // Over the edge between white and dark: once hidden, neither may be readable.
            hides: [Hide(x: 0.4, y: 0.1, width: 0.2, height: 0.1)]
        )
        let recording = Recording(bug: Bug(app: "x", quote: "x", duration: line.duration, recordedAt: .now), edit: edit)
        try await Exporter.export(source, edit: edit, to: target)
        let asset = AVURLAsset(url: target)
        #expect(abs(try await asset.load(.duration).seconds - 2.5) < 0.1)
        #expect(abs(recording.burned().bug.duration - 2.5) < 0.001)

        // The line shows from 2.2 in the source, 1.2 here, and is red.
        let before = try await Film.color(target, x: 0.8, y: 0.8, at: 1.05), after = try await Film.color(target, x: 0.8, y: 0.8, at: 1.4)
        #expect(before.r - before.b < 40)
        #expect(after.r > 180 && after.g < 130 && after.b < 130)
        // Early, the picture is white left of the middle and dark right of it. Inside the hidden part that edge is gone.
        let left = try await Film.color(target, x: 0.49, y: 0.15, at: 0.3), right = try await Film.color(target, x: 0.51, y: 0.15, at: 0.3)
        #expect(abs(left.r - right.r) < 60, "\(left) \(right)")
        let above = try await Film.color(target, x: 0.45, y: 0.3, at: 0.3), beside = try await Film.color(target, x: 0.55, y: 0.3, at: 0.3)
        #expect(above.r > 220 && beside.r < 90, "Only the hidden part changes: \(above) \(beside)")
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        #expect(try await track.load(.naturalSize) == CGSize(width: 360, height: 780))
    }

    /// A line has to show up on time even when the screen stands still.
    @Test func linesAppearOnAStillScreen() async throws {
        var schedule = FrameSchedule(kept: 1...6, marks: [0.5, 2.25, 9])
        let first = schedule.next(frameAt: 0.8)
        #expect(first.repeats.isEmpty && first.own == 1)
        let second = schedule.next(frameAt: 4)
        #expect(second.repeats == [2, 2.25, 3.25] && second.own == 4)
        #expect(schedule.next(frameAt: 4.001).own == nil)
        let late = schedule.next(frameAt: 7)
        #expect(late.repeats == [5] && late.own == nil)
        #expect(schedule.rest() == [6 - 1 / 60])
        #expect(schedule.rest().isEmpty)
        var still = FrameSchedule(kept: 0...3.5, marks: [])
        _ = still.next(frameAt: 0)
        #expect(still.rest() == [1, 2, 3, 3.5 - 1 / 60])
    }

    @Test func turnsASidewaysPhone() {
        let corner = CGPoint(x: 0, y: 0)
        #expect(corner.applying(ScreenWriter.transform(.right, width: 10, height: 20)) == CGPoint(x: 20, y: 0))
        #expect(corner.applying(ScreenWriter.transform(.left, width: 10, height: 20)) == CGPoint(x: 0, y: 10))
        #expect(corner.applying(ScreenWriter.transform(.down, width: 10, height: 20)) == CGPoint(x: 10, y: 20))
    }

    @Test func staysSmall() async throws {
        let folder = try Film.folder()
        let writer = ScreenWriter(folder: folder)
        let start = Film.now - 2
        for step in 0..<20 { try writer.add(picture: Film.picture(width: 1206, height: 2622, gray: UInt8(step * 12), at: start + Double(step) / 10)); try await Task.sleep(for: .milliseconds(30)) }
        await writer.finish()
        let target = Film.file("big.mp4")
        try await Exporter.export(folder.screen, edit: Edit(), to: target)
        let size = try await AVURLAsset(url: target).loadTracks(withMediaType: .video)[0].load(.naturalSize)
        #expect(size.height == 1920)
        let bytes = try target.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? .max
        #expect(bytes < 2_000_000)
    }

    @Test func hearsHisEnglish() {
        #expect(Transcriber.order(for: Locale(identifier: "en_ZA")).first?.identifier == "en_GB")
        #expect(Transcriber.order(for: Locale(identifier: "en_US")).first?.identifier == "en_US")
        #expect(Transcriber.order(for: Locale(identifier: "de_DE")).first?.identifier == "de_DE")
    }

    @Test func wordsShareTheirTime() {
        let words = Transcriber.split("I tap it", from: 1, to: 2.5)
        #expect(words.map(\.text) == ["I", "tap", "it"])
        #expect(words[0].start == 1 && words[2].end == 2.5 && words[1].start == words[0].end)
        #expect(Transcriber.split(" ", from: 0, to: 1).isEmpty)
        let joined = Transcriber.joined([Word(text: "blank", start: 0, end: 1), Word(text: ".", start: 1, end: 1.1)])
        #expect(joined == [Word(text: "blank.", start: 0, end: 1.1)])
    }
}
