import Foundation
import MothCore

/// What the list of all bugs leaves out, and in which order the rest comes.
struct BugFilter: Equatable {
    enum Show: CaseIterable { case all, open, done }
    enum When: CaseIterable {
        case any, week, month, quarter
        var days: Int? {
            switch self {
            case .any: nil
            case .week: 7
            case .month: 30
            case .quarter: 90
            }
        }
    }
    /// A screen belongs to its app: two apps can both have a Player.
    struct Spot: Hashable, Comparable {
        var app: String, place: String
        static func < (a: Spot, b: Spot) -> Bool { (a.app, a.place) < (b.app, b.place) }
    }

    /// None picked means all of them.
    var apps: Set<String> = [] {
        didSet { if !apps.isEmpty { spots = spots.filter { apps.contains($0.app) } } }
    }
    var spots: Set<Spot> = []
    var show = Show.all
    var when = When.any
    var oldestFirst = false

    init(apps: Set<String> = [], spots: Set<Spot> = [], show: Show = .all, when: When = .any, oldestFirst: Bool = false) {
        self.apps = apps
        self.spots = spots
        self.show = show
        self.when = when
        self.oldestFirst = oldestFirst
    }

    /// How many things are being left out by. The order leaves nothing out.
    var count: Int { apps.count + spots.count + (show == .all ? 0 : 1) + (when == .any ? 0 : 1) }

    func keeps(_ bug: Bug, now: Date = .now) -> Bool {
        if !apps.isEmpty, !apps.contains(bug.app) { return false }
        if !spots.isEmpty, !spots.contains(where: { $0.app == bug.app && $0.place == bug.place }) { return false }
        if show != .all, (bug.state == .done) != (show == .done) { return false }
        if let days = when.days, bug.recordedAt < now.addingTimeInterval(-Double(days) * 86400) { return false }
        return true
    }

    /// Every word typed has to be somewhere in the bug, in any order.
    func apply(to bugs: [Bug], finding text: String = "", now: Date = .now) -> [Bug] {
        let words = text.split(whereSeparator: \.isWhitespace)
        return bugs
            .filter { bug in
                guard keeps(bug, now: now) else { return false }
                guard !words.isEmpty else { return true }
                let all = [bug.name, bug.quote, bug.fix?.summary, bug.fix?.cause, bug.app, bug.place, bug.id > 0 ? "#\(bug.id)" : nil]
                    .compactMap(\.self).joined(separator: "\n")
                return words.allSatisfy { all.localizedStandardContains($0) }
            }
            .sorted { oldestFirst ? $0.recordedAt < $1.recordedAt : $0.recordedAt > $1.recordedAt }
    }

    /// Every screen a bug is known to have been on, in the picked apps.
    func spots(in bugs: [Bug]) -> [Spot] {
        Set(bugs.compactMap { bug in
            bug.place.flatMap { apps.isEmpty || apps.contains(bug.app) ? Spot(app: bug.app, place: $0) : nil }
        }).sorted()
    }
}

/// Open bugs on top, then the done ones month by month.
struct BugSection: Identifiable, Equatable {
    /// nil holds what is still open.
    var month: Date?
    var bugs: [Bug]
    var id: TimeInterval { month?.timeIntervalSinceReferenceDate ?? .infinity }

    /// Keeps the order the bugs come in.
    static func split(_ bugs: [Bug], calendar: Calendar = .current) -> [BugSection] {
        var sections: [BugSection] = []
        let open = bugs.filter { $0.state != .done }
        if !open.isEmpty { sections.append(BugSection(bugs: open)) }
        for bug in bugs where bug.state == .done {
            let month = calendar.dateInterval(of: .month, for: bug.recordedAt)?.start ?? bug.recordedAt
            if sections.last?.month == month {
                sections[sections.count - 1].bugs.append(bug)
            } else {
                sections.append(BugSection(month: month, bugs: [bug]))
            }
        }
        return sections
    }
}
