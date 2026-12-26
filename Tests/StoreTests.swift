import Foundation
import MothCore
import Testing
@testable import Moth

/// GitHub that says yes to everything, or no to everything.
private actor YesGitHub: Transport {
    var isDown = false
    var uploads: [String] = []
    func set(down: Bool) { isDown = down }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { try answer(request) }
    func upload(_ request: URLRequest, file: URL) async throws -> (Data, HTTPURLResponse) {
        uploads.append(file.lastPathComponent)
        return try answer(request)
    }
    func download(_ request: URLRequest) async throws -> (URL, HTTPURLResponse) { throw URLError(.badURL) }

    private func answer(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        if isDown { throw URLError(.notConnectedToInternet) }
        let path = request.url!.path()
        let body = path.hasSuffix("/issues") && request.httpMethod == "GET" ? "[]"
            : path.contains("/releases") ? #"{"id":5,"html_url":"https://github.com/x","assets":[]}"#
            : #"{"number":9,"title":"x","body":"","state":"open","labels":[],"created_at":"2026-12-26T19:00:00Z"}"#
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

    @Test func needsAToken() async throws {
        let store = GitHubStore(drafts: Drafts(root: Film.file("drafts")), films: Films(root: Film.file("films")), transport: YesGitHub(), token: nil)
        let bug = Bug(app: "x", quote: "x", duration: 1, recordedAt: .now)
        await #expect(throws: GitHubError.signedOut) { try await store.send(Recording(bug: bug), video: Film.file("x")) }
    }
}
