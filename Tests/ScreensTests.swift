import CoreGraphics
import Foundation
import MothCore
import Observation
import SwiftUI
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

    // MARK: Past bugs

    private func past(_ id: Int, _ app: String, _ title: String, days: Double, _ state: BugState = .done, place: String? = nil, fix: String = "") -> MothCore.Bug {
        MothCore.Bug(id: id, app: app, title: title, quote: "He said \(id)", duration: 3, recordedAt: now.addingTimeInterval(-days * 86400), state: state,
                     fix: fix.isEmpty ? nil : Fix(summary: fix), place: place)
    }
    /// 15 December 2026, noon in London.
    private let now = Date(timeIntervalSince1970: 1_797_336_000)
    private var some: [MothCore.Bug] {
        [past(1, "delune", "Lyrics run ahead", days: 200, place: "Player", fix: "Lyrics follow the sound."),
         past(2, "delune", "Album opens empty", days: 1, .fixing, place: "Album"),
         past(3, "Shutta", "Vote counts twice", days: 20, place: "Player"),
         past(4, "Currents", "Pin on the wrong bank", days: 5)]
    }

    @Test func filterLeavesOutAndSorts() {
        #expect(BugFilter().apply(to: some, now: now).map(\.id) == [2, 4, 3, 1])
        #expect(BugFilter(oldestFirst: true).apply(to: some, now: now).map(\.id) == [1, 3, 4, 2])
        #expect(BugFilter(apps: ["delune", "Shutta"]).apply(to: some, now: now).map(\.id) == [2, 3, 1])
        #expect(BugFilter(show: .open).apply(to: some, now: now).map(\.id) == [2])
        #expect(BugFilter(show: .done, when: .month).apply(to: some, now: now).map(\.id) == [4, 3])
        // Two apps can both have a Player.
        #expect(BugFilter(spots: [.init(app: "Shutta", place: "Player")]).apply(to: some, now: now).map(\.id) == [3])
    }

    @Test func searchFindsEveryWordAnywhere() {
        func find(_ text: String) -> [Int] { BugFilter().apply(to: some, finding: text, now: now).map(\.id) }
        #expect(find("delune lyrics") == [1])
        #expect(find("SOUND") == [1])
        #expect(find("player") == [3, 1])
        #expect(find("said 4") == [4])
        #expect(find("#2") == [2])
        #expect(find("lyrics vote") == [])
        #expect(find("  ") == [2, 4, 3, 1])
    }

    @Test func aPickedAppDropsScreensOfOthers() {
        var filter = BugFilter(spots: [.init(app: "Shutta", place: "Player"), .init(app: "delune", place: "Album")])
        #expect(filter.count == 2)
        filter.apps = ["delune"]
        #expect(filter.spots == [.init(app: "delune", place: "Album")])
        #expect(filter.spots(in: some).map(\.place) == ["Album", "Player"])
    }

    @Test func openComesFirstThenMonths() {
        let sections = BugSection.split(BugFilter().apply(to: some, now: now))
        #expect(sections.map { $0.bugs.map(\.id) } == [[2], [4], [3], [1]])
        #expect(sections.first?.month == nil)
        #expect(Set(sections.map(\.id)).count == 4)
    }

    /// The title has to be whole on the narrowest card there is, at every text size.
    @Test(arguments: [DynamicTypeSize.large, .xxxLarge, .accessibility5]) func theLongestTitleIsWhole(size: DynamicTypeSize) throws {
        for clip in Demo.long.prefix(4) {
            let bug = clip.recording.bug
            #expect(bug.name.count == Title.longest)
            let width: CGFloat = size.isAccessibilitySize ? 285 : size.isRoomy ? 188 : 118
            let shown = UIHostingController(rootView: BugTitle(bug).font(.callout.weight(.bold)).dynamicTypeSize(size))
            let free = UIHostingController(rootView: Text(verbatim: size.isRoomy ? bug.name.hyphenated : bug.name).font(.callout.weight(.bold)).dynamicTypeSize(size))
            // Given hardly any height, it still takes all it needs.
            let height = shown.sizeThatFits(in: CGSize(width: width, height: 10)).height
            #expect(abs(height - free.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height) < 1)
        }
    }

    @Test func longWordsMayBreakWithAHyphen() {
        #expect("Album opens".hyphenated == "Album opens")
        #expect("Notifications".hyphenated.contains("\u{AD}"))
        #expect("Notifications again".hyphenated.replacingOccurrences(of: "\u{AD}", with: "") == "Notifications again")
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
