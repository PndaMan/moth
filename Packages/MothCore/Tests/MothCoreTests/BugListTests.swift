import Foundation
import Testing
@testable import MothCore

@Suite @MainActor struct BugListTests {
    private let fake = FakeGitHub()
    private var github: GitHub { GitHub(transport: fake, token: { "secret-token" }) }

    private func fill(_ count: Int) async {
        for n in 1...count { await fake.old(n, title: "Bug number \(n)", closed: n < count - 4) }
    }

    /// Reads into the list and says how it grew.
    private func read(_ list: inout BugList, now: Date = FakeGitHub.now) async throws -> [Int] {
        let steps = Steps(list)
        try await github.read(after: list, now: now) { steps.list.take($0); steps.sizes.append(steps.list.bugs.count) }
        list = steps.list
        return steps.sizes
    }
    @MainActor private final class Steps {
        var list: BugList, sizes: [Int] = []
        init(_ list: BugList) { self.list = list }
    }

    @Test func hundredsComeInPages() async throws {
        await fill(250)
        await fake.wait(3600)
        await fake.comment(3, "```moth-fix\n{\"summary\": \"It loads again.\", \"cause\": \"No order.\"}\n```")
        var list = BugList()
        #expect(try await read(&list) == [100, 200, 250, 250, 250])
        #expect(list.bugs.map(\.id) == Array((1...250).reversed()))
        #expect(list.bugs[0].state == .sent && list[3]?.state == .done)
        #expect(list[3]?.fix?.summary == "It loads again.", "Searching past bugs goes through fixes too")
        #expect(list[3]?.title == "Bug number 3" && list[3]?.quote == "He said 3")

        // It survives being saved, and the next time only what changed is asked for.
        list = try MothJSON.decode(BugList.self, from: MothJSON.encode(list))
        await fake.wait(3600)
        await fake.set(7, "title", "Another name")
        await fake.comment(3, "```moth-fix\n{\"before\": 2}\n```")
        await fake.old(251, title: "Newest", closed: false)
        let before = await fake.calls.count
        _ = try await read(&list)
        #expect(await fake.calls.count - before == 2)
        #expect(await fake.answered <= 4)
        #expect(list.bugs.count == 251 && list.bugs[0].name == "Newest" && list[7]?.name == "Another name")
        #expect(list[3]?.fix == Fix(summary: "It loads again.", cause: "No order.", before: 2))
        let quiet = await fake.calls.count
        await fake.wait(3600)
        _ = try await read(&list)
        #expect(await fake.calls.count - quiet <= 2)
        #expect(list.bugs.count == 251)
    }

    @Test func whatIsGoneOnGitHubGoesWithinADay() async throws {
        await fill(5)
        var list = BugList()
        _ = try await read(&list)
        await fake.forget(4)
        _ = try await read(&list)
        #expect(list[4] != nil)
        _ = try await read(&list, now: FakeGitHub.now + 90_000)
        #expect(list.bugs.map(\.id) == [5, 3, 2, 1])
        // Closed as not planned is a change, and counts at once.
        try await github.dismiss(2)
        _ = try await read(&list, now: FakeGitHub.now + 90_001)
        #expect(list.bugs.map(\.id) == [5, 3, 1])
    }

    /// GitHub's lists can lag behind what this phone just changed.
    @Test func aLateAnswerUndoesNothing() async throws {
        await fill(3)
        var list = BugList()
        _ = try await read(&list)
        let stale = try github.decode([MothCore.Issue].self, await github.call("GET", "/issues?state=all&per_page=100&page=1"))
        let at = try await github.rename(2, to: "His name", by: .him)
        list.change(2, at: at) { ($0.title, $0.titleBy) = ("His name", .him) }
        list.remove(1, at: try await github.dismiss(1))
        list.take(.init(content: .issues(stale)))
        #expect(list[2]?.name == "His name" && list[1] == nil && list.bugs.count == 2)
        _ = try await read(&list)
        #expect(list[2]?.name == "His name" && list[2]?.titleBy == .him && list[1] == nil)
    }

    @Test func aBreakHalfwayStartsOver() async throws {
        await fill(120)
        await fake.fail("GET /issues/comments", 502)
        var list = BugList()
        let steps = Steps(list)
        await #expect(throws: GitHubError.server(502)) { try await github.read(after: list, now: FakeGitHub.now) { steps.list.take($0) } }
        list = steps.list
        #expect(list.bugs.count == 120, "What came shows")
        await fake.fail("GET /issues/comments", nil)
        await fake.comment(1, "```moth-fix\n{\"summary\": \"Done.\"}\n```")
        #expect(try await read(&list).count == 4)
        #expect(list[1]?.fix?.summary == "Done.")
    }

    /// What he did here holds until GitHub has it, over any number of lists and restarts.
    @Test func owedToGitHub() async throws {
        await fill(3)
        var list = BugList()
        _ = try await read(&list)
        list.rename(2, to: "His name")
        list.drop(list[1]!.localID, number: 0)
        list.drop(UUID(), number: 3)
        list = try MothJSON.decode(BugList.self, from: MothJSON.encode(list))
        _ = try await read(&list, now: FakeGitHub.now + 90_000)
        #expect(list[2]?.name == "His name" && list.renamed == [2: "His name"])
        #expect(list.leaving == [1, 3], "One was found by its ID alone")
        list.remove(1)
        list.settleName(2, back: ("Bug number 2", .phone))
        #expect(list[2]?.name == "Bug number 2" && list[2]?.titleBy == .phone && list.renamed.isEmpty && list.leaving == [3])
    }

    @Test func justSentStaysSent() async throws {
        await fill(1)
        var list = BugList()
        _ = try await read(&list)
        let stale = try github.decode([MothCore.Issue].self, await github.call("GET", "/issues?state=all&per_page=100&page=1"))
        var bug = list.bugs[0]
        bug.title = "Newer"
        list.add(bug, at: stale[0].updated_at + 5)
        list.take(.init(content: .issues(stale)))
        #expect(list.bugs.map(\.name) == ["Newer"])
    }

    @Test func theOldListOpens() throws {
        let list = try MothJSON.decode(BugList.self, from: MothJSON.encode([Samples.recording.bug]))
        #expect(list.bugs == [Samples.recording.bug] && list.isDueWhole(.now))
    }
}
