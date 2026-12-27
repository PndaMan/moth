import CoreGraphics
import Foundation
import MothCore
import Observation
import Testing
@testable import Moth

@MainActor struct ScreensTests {
    private func words(_ parts: (String, Double, Double)...) -> [Word] { parts.map { Word(text: $0.0, start: $0.1, end: $0.2) } }

    @Test func phrasesSplitAtPauses() {
        let phrases = Phrase.split(words(("Okay", 0, 0.3), ("tap", 0.4, 0.6), ("blank", 2.0, 2.4)))
        #expect(phrases.map(\.text) == ["Okay tap", "blank"])
        #expect(phrases.at(0.5)?.text == "Okay tap")
        #expect(phrases.at(1.7) == nil)
        #expect(phrases.at(2.1)?.text == "blank")
    }

    @Test func phoneVideoFillsAndSidewaysVideoFits() {
        let screen = CGSize(width: 402, height: 874)
        #expect(VideoFit(video: CGSize(width: 590, height: 1278), box: screen).fills)
        let wide = VideoFit(video: CGSize(width: 1278, height: 590), box: screen)
        #expect(!wide.fills)
        #expect(abs(wide.rect.width - 402) < 0.5)
    }

    private func editor() -> EditorModel { EditorModel(recording: Demo.fresh.recording, video: Demo.fresh.url) }

    @Test func trimKeepsAtLeastASecondAndUndoes() {
        let editor = editor()
        editor.beginStep()
        editor.moveStart(to: 100)
        editor.endStep()
        let range = editor.playback.range
        #expect(range.upperBound - range.lowerBound >= EditorModel.shortest - 0.001)
        #expect(editor.edit.trim == range)
        editor.undo()
        #expect(editor.edit.trim == nil)
        #expect(!editor.canUndo)
    }

    @Test func aHandleThatDidNotMoveIsNoStep() {
        let editor = editor()
        editor.beginStep()
        editor.endStep()
        #expect(!editor.canUndo)
    }

    @Test func drawingAndHidingStayInsideThePicture() {
        let editor = editor()
        editor.tool = .draw
        editor.drag(from: .zero, to: CGPoint(x: -1, y: 2))
        editor.lift()
        #expect(editor.edit.strokes.first?.line == [CGPoint(x: 0, y: 1)])
        editor.tool = .hide
        editor.drag(from: CGPoint(x: 0.5, y: 0.5), to: CGPoint(x: 1.4, y: 0.2))
        editor.lift()
        let box = editor.edit.hides.first?.box
        #expect(abs((box?.maxX ?? 0) - 1) < 0.001)
        // A tap is not a box.
        editor.drag(from: CGPoint(x: 0.5, y: 0.5), to: CGPoint(x: 0.5, y: 0.5))
        editor.lift()
        #expect(editor.edit.hides.count == 1)
        editor.undo()
        editor.undo()
        #expect(editor.edit == Edit())
    }

    @Test func onlyTheNewestOfABugShows() {
        let store = OldAndNew()
        var services = Services.demo()
        services.store = store
        #expect(MothModel(services: services).bugs.map(\.id) == [12])
    }

    /// Before anything else, or what he is about to hide could still go out.
    @Test func openingAWaitingBugHoldsItBack() async throws {
        final class Held { var ids: [UUID] = [] }
        let held = Held()
        var services = Services.demo()
        services.hold = { held.ids.append($0.localID) }
        let model = MothModel(services: services)
        let bug = Demo.checking.recording.bug
        model.edit(bug)
        #expect(held.ids == [bug.localID] && model.draft == nil)
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.draft?.recording.bug.localID == bug.localID)
    }

    @Test func aSentBugLeavesTheEditorAndLands() async throws {
        let model = MothModel(services: .demo(phase: .ready(Demo.fresh.recording, Demo.fresh.url)))
        model.send(Demo.fresh.recording, video: Demo.fresh.url)
        try await Task.sleep(for: .seconds(3))
        #expect(model.recorder.phase == .idle)
        #expect(model.toast?.kind == .sent)
        #expect(model.store.bugs.contains { $0.localID == Demo.fresh.recording.bug.localID && $0.state == .sent })
    }
}

@MainActor @Observable private final class OldAndNew: BugStore {
    let bugs: [MothCore.Bug] = [
        MothCore.Bug(id: 12, app: "delune", quote: "Again", duration: 3, recordedAt: .now, state: .sent, again: 11),
        MothCore.Bug(id: 11, app: "delune", quote: "First", duration: 3, recordedAt: .distantPast, state: .fixed),
    ]
    func refresh() async {}
    func recording(for bug: MothCore.Bug) async throws -> (Recording, URL) { throw CancellationError() }
    func send(_ recording: Recording, video: URL) async throws {}
    func works(_ bug: MothCore.Bug) async throws {}
    func rename(_ bug: MothCore.Bug, to title: String) async throws {}
    func delete(_ bug: MothCore.Bug) async throws {}
}
