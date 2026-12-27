import Foundation
import MothCore
import Testing
@testable import Moth

/// GitHub that says yes to everything, or no to everything.
private actor YesGitHub: Transport {
    var isDown = false
    var uploads: [String] = []
    var isSlow = false
    func set(slow: Bool) { isSlow = slow }
    var issues = "[]"
    /// The titles it was told, in order, and whether it was told to close one.
    var titles: [String] = []
    var closed = false
    func set(list: [String]) { issues = "[" + list.joined(separator: ",") + "]" }
    func set(down: Bool) { isDown = down }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { try answer(request) }
    func upload(_ request: URLRequest, file: URL) async throws -> (Data, HTTPURLResponse) {
        if isSlow { try await Task.sleep(for: .seconds(20)) }
        uploads.append(file.lastPathComponent)
        return try answer(request)
    }
    func download(_ request: URLRequest) async throws -> (URL, HTTPURLResponse) { throw URLError(.badURL) }

    private func answer(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        if isDown { throw URLError(.notConnectedToInternet) }
        let path = request.url!.path()
        if request.httpMethod == "PATCH", let change = try? JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any] {
            if let title = change["title"] as? String { titles.append(title) }
            if change["state"] as? String == "closed" { closed = true }
        }
        let body = path.hasSuffix("/moth-bugs") ? #"{"private":true}"# : path.hasSuffix("/issues/comments") ? "[]" : path.hasSuffix("/issues") && request.httpMethod == "GET" ? issues
            : path.contains("/releases") ? #"{"id":5,"html_url":"https://github.com/x","assets":[]}"#
            : #"{"number":9,"title":"x","body":"","state":"open","labels":[],"created_at":"2026-12-26T19:00:00Z","updated_at":"2026-12-26T19:00:00Z"}"#
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

@Suite(.serialized) @MainActor struct StoreTests {
    @Test func sendsADraftAndKeepsItWhenThatFails() async throws {
        let folder = try Film.folder(), drafts = Drafts(root: Film.file("drafts")), github = YesGitHub()
        _ = try await Film.screen(in: folder, seconds: 2)
        var (recording, video) = try await MothRecorder.make(folder: folder, told: [], again: nil, at: .now, info: Info(), drafts: drafts)
        recording.bug.quote = "It’s blank"
        recording.edit.trim = 0.5...1.5
        let store = GitHubStore(drafts: drafts, films: Films(root: Film.file("films")), transport: github, token: "t")

        await github.set(down: true)
        await #expect(throws: URLError.self) { try await store.send(recording, video: video) }
        #expect(store.bugs.map(\.state) == [.draft])
        #expect(store.failed[recording.bug.localID] == "No connection.")
        #expect(try await store.recording(for: store.bugs[0]).0.edit.trim == 0.5...1.5)

        #expect(drafts.wantsSending(recording.bug.localID))

        // Moth comes back later and goes on by itself.
        await github.set(down: false)
        store.retry()
        for _ in 0..<200 where store.bugs.map(\.state) != [.sent] { try await Task.sleep(for: .milliseconds(50)) }
        #expect(store.bugs.map(\.state) == [.sent])
        #expect(store.failed.isEmpty)
        #expect(store.bugs[0].id == 9)
        #expect(await github.uploads.count == 1)
        #expect(drafts.all().isEmpty)
        let (sent, film) = try await store.recording(for: store.bugs[0])
        #expect(abs(sent.bug.duration - 1) < 0.01 && sent.edit.isEmpty)
        #expect(FileManager.default.fileExists(atPath: film.path()))

        try await store.works(store.bugs[0])
        #expect(store.bugs.map(\.state) == [.done])
    }

    /// It's on its way when he notices a password and covers it. Only the covered one may arrive.
    @Test func theLastEditWins() async throws {
        let folder = try Film.folder(), drafts = Drafts(root: Film.file("drafts")), github = YesGitHub()
        _ = try await Film.screen(in: folder, seconds: 1)
        var (recording, video) = try await MothRecorder.make(folder: folder, told: [], again: nil, at: .now, info: Info(), drafts: drafts)
        let store = GitHubStore(drafts: drafts, films: Films(root: Film.file("films")), transport: github, token: "t"), id = recording.bug.localID
        await github.set(slow: true)
        let open = recording
        let first = Task { try await store.send(open, video: video) }
        for _ in 0..<200 where !drafts.isExported(id, as: open.edit) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(drafts.isExported(id, as: open.edit))
        recording.edit.hides = [Hide(x: 0, y: 0, width: 1, height: 1)]
        await github.set(slow: false)
        try await store.send(recording, video: video)
        await #expect(throws: (any Error).self) { try await first.value }
        #expect(await github.uploads.count == 1)
        #expect(store.failed.isEmpty && store.bugs.map(\.state) == [.sent])
    }

    @Test func holdsWhatHeOpens() async throws {
        let folder = try Film.folder(), drafts = Drafts(root: Film.file("drafts")), github = YesGitHub()
        _ = try await Film.screen(in: folder, seconds: 1)
        let (recording, video) = try await MothRecorder.make(folder: folder, told: [], again: nil, at: .now, info: Info(), drafts: drafts)
        let store = GitHubStore(drafts: drafts, films: Films(root: Film.file("films")), transport: github, token: "t")
        await github.set(down: true)
        await #expect(throws: URLError.self) { try await store.send(recording, video: video) }
        store.hold(store.bugs[0])
        await github.set(down: false)
        store.retry()
        try await Task.sleep(for: .milliseconds(500))
        #expect(store.bugs.map(\.state) == [.draft])
        #expect(await github.uploads.isEmpty)
    }

    /// His name for it holds while it waits, against an editor that still has the old one, and on GitHub.
    @Test func hisTitleStays() async throws {
        let folder = try Film.folder(), drafts = Drafts(root: Film.file("drafts")), github = YesGitHub()
        _ = try await Film.screen(in: folder, seconds: 1)
        let (recording, video) = try await MothRecorder.make(folder: folder, told: [], again: nil, at: .now, info: Info(), drafts: drafts)
        #expect(recording.bug.title == nil && recording.bug.name == Title.none)
        let store = GitHubStore(drafts: drafts, films: Films(root: Film.file("films")), transport: github, token: "t")
        try await store.rename(recording.bug, to: "  Album opens empty ")
        #expect(store.bugs[0].name == "Album opens empty" && store.bugs[0].titleBy == .him)
        try await store.send(recording, video: video)
        #expect(store.bugs[0].state == .sent && store.bugs[0].name == "Album opens empty" && store.bugs[0].titleBy == .him)

        try await store.rename(recording.bug, to: "Cover is gone")
        #expect(store.bugs[0].name == "Cover is gone")
        try await store.rename(store.bugs[0], to: "  ")
        #expect(store.bugs[0].name == "Cover is gone")
        await github.set(down: true)
        await #expect(throws: URLError.self) { try await store.rename(store.bugs[0], to: "Something else") }
        #expect(store.bugs[0].name == "Cover is gone")
        await #expect(throws: URLError.self) { try await store.delete(store.bugs[0]) }
        #expect(store.bugs.count == 1)
        await github.set(down: false)
        try await store.delete(store.bugs[0])
        #expect(store.bugs.isEmpty)
    }

    /// GitHub took all of it but the name. The bug is sent, and the name follows.
    @Test func aNameGivenOnTheWayArrives() async throws {
        let folder = try Film.folder(), drafts = Drafts(root: Film.file("drafts")), github = YesGitHub()
        _ = try await Film.screen(in: folder, seconds: 1)
        let (recording, video) = try await MothRecorder.make(folder: folder, told: [], again: nil, at: .now, info: Info(), drafts: drafts)
        let store = GitHubStore(drafts: drafts, films: Films(root: Film.file("films")), transport: github, token: "t"), id = recording.bug.localID
        await github.set(slow: true)
        let first = Task { try await store.send(recording, video: video) }
        for _ in 0..<200 where !drafts.isExported(id, as: recording.edit) { try await Task.sleep(for: .milliseconds(50)) }
        try await store.rename(recording.bug, to: "First")
        await github.set(slow: false)
        try await first.value
        #expect(store.bugs.map(\.name) == ["First"] && store.bugs[0].state == .sent && store.bugs[0].titleBy == .him)
        for _ in 0..<100 { if await github.titles.last == "First" { break }; try await Task.sleep(for: .milliseconds(20)) }
        #expect(await github.titles.last == "First")

        // Two at once: the last one is the last to arrive.
        let bug = store.bugs[0]
        async let second: Void = store.rename(bug, to: "Second")
        async let third: Void = store.rename(bug, to: "Third")
        _ = try await (second, third)
        #expect(await github.titles.last == store.bugs[0].name)
    }

    /// Deleted while GitHub was making the issue: its answer never came, but the bug mustn't come back.
    @Test func deletedOnTheWayStaysAway() async throws {
        let folder = try Film.folder(), drafts = Drafts(root: Film.file("drafts")), github = YesGitHub()
        _ = try await Film.screen(in: folder, seconds: 1)
        let (recording, video) = try await MothRecorder.make(folder: folder, told: [], again: nil, at: .now, info: Info(), drafts: drafts)
        let store = GitHubStore(drafts: drafts, films: Films(root: Film.file("films")), transport: github, token: "t"), id = recording.bug.localID
        await github.set(down: true)
        await #expect(throws: URLError.self) { try await store.send(recording, video: video) }
        await github.set(down: false)
        let body = #"<!-- moth {\"duration\":1,\"localID\":\"\#(id)\",\"recordedAt\":\"2026-12-26T19:00:00Z\"} -->"#
        await github.set(list: [#"{"number":9,"title":"x","body":"\#(body)","state":"open","labels":[{"name":"app:delune"}],"created_at":"2026-12-26T19:00:00Z","updated_at":"2026-12-26T19:00:00Z"}"#])
        try await store.delete(store.bugs[0])
        for _ in 0..<100 { if await github.closed { break }; try await Task.sleep(for: .milliseconds(20)) }
        #expect(await github.closed)
        #expect(store.bugs.isEmpty && drafts.all().isEmpty)
    }

    /// The first time the phone knows no bug at all, and next time it needs no network for them.
    @Test func theListStaysOnThePhone() async throws {
        let root = Film.file("drafts"), films = Films(root: Film.file("films")), github = YesGitHub()
        await github.set(list: [#"{"number":4,"title":"Album opens empty","body":"","state":"closed","labels":[{"name":"app:delune"}],"created_at":"2026-12-26T19:00:00Z","updated_at":"2026-12-26T19:00:00Z"}"#])
        let store = GitHubStore(drafts: Drafts(root: root), films: films, transport: github, token: "t")
        async let twice: Void = store.refresh()
        await store.refresh()
        await twice
        #expect(store.problem == nil && store.bugs.map(\.name) == ["Album opens empty"])
        await github.set(down: true)
        let next = GitHubStore(drafts: Drafts(root: root), films: films, transport: github, token: "t")
        #expect(next.bugs.map(\.id) == [4] && next.bugs[0].state == .done)
        await next.refresh()
        #expect(next.problem == "No connection." && next.bugs.count == 1)
    }

    /// Recorded again after Still broken, it's the same bug.
    @Test func recordedAgainKeepsItsName() async throws {
        let folder = try Film.folder()
        _ = try await Film.screen(in: folder, seconds: 1)
        let old = MothCore.Bug(id: 12, app: "delune", title: "Album opens empty", titleBy: .him, quote: "x", duration: 1, recordedAt: .now, state: .fixed)
        let bug = try await MothRecorder.make(folder: folder, told: [], again: old, at: .now, info: Info(), drafts: Drafts(root: Film.file("drafts"))).0.bug
        #expect(bug.title == "Album opens empty" && bug.titleBy == .him && bug.again == 12)
    }

    @Test func needsAToken() async throws {
        let folder = try Film.folder(), drafts = Drafts(root: Film.file("drafts"))
        _ = try await Film.screen(in: folder, seconds: 1)
        var (recording, video) = try await MothRecorder.make(folder: folder, told: [], again: nil, at: .now, info: Info(), drafts: drafts)
        let store = GitHubStore(drafts: drafts, films: Films(root: Film.file("films")), transport: YesGitHub(), token: nil)
        recording.edit.trim = 0...0.7
        let edited = recording
        await #expect(throws: GitHubError.signedOut) { try await store.send(edited, video: video) }
        // What he changed isn't lost with it.
        #expect(drafts.load(recording.bug.localID)?.edit == recording.edit)
        #expect(store.bugs.map(\.state) == [.draft])
    }
}
