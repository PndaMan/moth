import Foundation

/// Every bug that's on GitHub, kept on the phone so the list opens at once and searching needs no network.
///
/// GitHub fills it page by page, newest first. After that only what changed is read, and once a day everything, because
/// an issue that was deleted there never shows up as a change.
public struct BugList: Codable, Sendable {
    /// Newest first.
    public private(set) var bugs: [Bug]
    /// When GitHub last changed each issue. Its lists run seconds behind, so an older answer mustn't undo a newer one.
    private var changed: [Int: Date] = [:]
    /// Changes up to here are in.
    private(set) var readTo: Date?
    private(set) var wholeAt: Date?
    /// Names he gave that GitHub doesn't have yet. They show here all the same.
    public private(set) var renamed: [Int: String] = [:]
    /// Bugs he deleted while they were on their way. If GitHub turns out to have one, it goes there too.
    private var deleted: Set<UUID> = []
    /// Issues still to be closed for him.
    public private(set) var leaving: Set<Int> = []

    public init(_ bugs: [Bug] = []) { self.bugs = bugs }

    /// The file used to hold only the bugs. That still opens, and gets read whole again.
    public init(from decoder: any Decoder) throws {
        if let old = try? decoder.singleValueContainer().decode([Bug].self) { bugs = old; return }
        let values = try decoder.container(keyedBy: CodingKeys.self)
        bugs = try values.decode([Bug].self, forKey: .bugs)
        changed = try values.decodeIfPresent([Int: Date].self, forKey: .changed) ?? [:]
        readTo = try values.decodeIfPresent(Date.self, forKey: .readTo)
        wholeAt = try values.decodeIfPresent(Date.self, forKey: .wholeAt)
        renamed = try values.decodeIfPresent([Int: String].self, forKey: .renamed) ?? [:]
        deleted = try values.decodeIfPresent(Set<UUID>.self, forKey: .deleted) ?? []
        leaving = try values.decodeIfPresent(Set<Int>.self, forKey: .leaving) ?? []
    }

    func isDueWhole(_ now: Date) -> Bool {
        guard readTo != nil, let wholeAt else { return true }
        return !(0..<86_400).contains(now.timeIntervalSince(wholeAt))
    }

    public subscript(number: Int) -> Bug? { bugs.first { $0.id == number } }

    /// A change made on this phone. `at` is when GitHub took it, if it did already.
    public mutating func change(_ number: Int, at: Date? = nil, _ edit: (inout Bug) -> Void) {
        guard let index = bugs.firstIndex(where: { $0.id == number }) else { return }
        edit(&bugs[index])
        if let at { changed[number] = max(at, changed[number] ?? at) }
    }

    /// He gave it another name. It counts from now on, whatever GitHub's list says until it has it.
    public mutating func rename(_ number: Int, to title: String) {
        renamed[number] = title
        change(number) { ($0.title, $0.titleBy) = (title, .him) }
    }

    /// GitHub took the name, or refused it and the old one is back.
    public mutating func settleName(_ number: Int, at: Date? = nil, back old: (title: String?, by: TitleSource?)? = nil) {
        renamed[number] = nil
        change(number, at: at) { if let old { ($0.title, $0.titleBy) = old } }
    }

    /// He deleted a recording that may be on GitHub in part, maybe without this phone knowing its number.
    public mutating func drop(_ id: UUID, number: Int) {
        deleted.insert(id)
        guard number > 0 else { return }
        bugs.removeAll { $0.id == number }
        leaving.insert(number)
    }

    /// A bug this phone just sent.
    public mutating func add(_ bug: Bug, at: Date) {
        changed[bug.id] = at
        add(bug)
    }

    private mutating func add(_ bug: Bug) {
        bugs.removeAll { $0.id == bug.id }
        bugs.insert(bug, at: bugs.firstIndex { $0.id < bug.id } ?? bugs.endIndex)
    }

    /// `at` keeps a list that GitHub answers a moment too late from bringing it back.
    public mutating func remove(_ number: Int, at: Date? = nil) {
        bugs.removeAll { $0.id == number }
        leaving.remove(number)
        renamed[number] = nil
        if let at { changed[number] = at }
    }

    /// A piece of what GitHub answered.
    public struct Page: Sendable {
        enum Content: Sendable {
            case issues([Issue])
            /// What agents wrote. Everything they ever wrote if `all`, else what's new.
            case notes([Int: Fix], all: Bool)
            case end(readTo: Date?, gone: Set<Int>, wholeAt: Date?)
        }
        let content: Content
    }

    public mutating func take(_ page: Page) {
        switch page.content {
        case .issues(let issues):
            for issue in issues where issue.updated_at >= changed[issue.number] ?? .distantPast {
                changed[issue.number] = issue.updated_at
                let old = self[issue.number]
                guard var bug = issue.bug else { bugs.removeAll { $0.id == issue.number }; continue }
                if deleted.contains(bug.localID) { leaving.insert(bug.id); continue }
                bug.fix = old?.fix
                if let title = renamed[bug.id] { (bug.title, bug.titleBy) = (title, .him) }
                // An issue without Moth's line gets an ID here, and has to keep it.
                if let old, IssueText.facts(in: issue.body ?? "") == nil { bug.localID = old.localID }
                add(bug)
            }
        case .notes(let notes, let all):
            for index in bugs.indices {
                let note = notes[bugs[index].id]
                bugs[index].fix = all ? note : note.map { bugs[index].fix?.adding($0) ?? $0 } ?? bugs[index].fix
            }
        case .end(let date, let gone, let whole):
            bugs.removeAll { gone.contains($0.id) }
            for number in gone { changed[number] = nil }
            readTo = date ?? readTo
            wholeAt = whole ?? wholeAt
        }
    }
}

extension GitHub {
    /// Brings a list up to date. Every page is handed over as it comes, so the newest bugs show while older ones load.
    public func read(after list: BugList, now: Date = .now, take: @MainActor @Sendable (BugList.Page) -> Void) async throws {
        let whole = list.isDueWhole(now)
        // A little further back than needed: a change can reach GitHub's lists after a later one.
        let since = whole ? "" : list.readTo.map { "&since=" + $0.addingTimeInterval(-600).ISO8601Format() } ?? ""
        let order = whole ? "sort=created&direction=desc" : "sort=updated&direction=asc"
        var seen: Set<Int> = [], newest = list.readTo
        try await pages("/issues?state=all&\(order)\(since)") { (issues: [Issue]) in
            seen.formUnion(issues.map(\.number))
            newest = ([newest].compactMap(\.self) + issues.map(\.updated_at)).max()
            await take(.init(content: .issues(issues)))
        }
        // A comment counts as a change of its issue, so with none of those there is nothing new to read.
        if !seen.isEmpty {
            var notes: [Int: Fix] = [:]
            try await pages("/issues/comments?sort=created&direction=asc\(since)") { (comments: [Comment]) in
                for comment in comments {
                    guard let number = comment.issue, let fix = IssueText.fix(in: comment.body ?? "") else { continue }
                    notes[number] = notes[number]?.adding(fix) ?? fix
                }
            }
            await take(.init(content: .notes(notes, all: whole)))
        }
        // Only what was on the phone before can be gone. One sent meanwhile is just new.
        let gone = whole ? Set(list.bugs.map(\.id)).subtracting(seen) : []
        await take(.init(content: .end(readTo: newest, gone: gone, wholeAt: whole ? now : nil)))
    }

    private func pages<T: Decodable>(_ path: String, _ take: ([T]) async -> Void) async throws {
        for page in 1...1000 {
            let items = try decode([T].self, await call("GET", "\(path)&per_page=100&page=\(page)"))
            await take(items)
            if items.count < 100 { return }
        }
    }
}
