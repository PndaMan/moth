#if DEBUG
import Foundation
import MothCore

/// Every name, album and place in here is invented.
enum Demo {
    struct Clip { var recording: Recording; var url: URL }

    /// Just recorded, not sent yet. The editor opens with this one.
    static let fresh = clip("album", album(state: .draft, id: 0, key: 1), edit: Edit())
    /// The same bug with a circle and a hidden box on it.
    static let marked = clip("album", album(state: .draft, id: 0, key: 2), edit: Edit(
        trim: 0.3...13.1,
        strokes: [Stroke(line: circle, from: 5.6)],
        hides: [Hide(x: 0.03, y: 0.823, width: 0.94, height: 0.07)]))

    static let sent = clip("album-sent", album(state: .sent, id: 41, key: 3), edit: Edit())
    static let fixed = clip("play", bug("Play does nothing until I tap it twice", "delune", 11, .fixed, 38, key: 4, hoursAgo: 12,
                                        fix: Fix(summary: "The first tap now starts the song straight away.",
                                                 pullRequest: URL(string: "https://github.com/PndaMan/delune/pull/231"), build: "58")),
                            words: words(("Play does nothing", 0.4, 1.9), ("until I tap it twice", 4.0, 5.4), ("see", 8.8, 9.5)),
                            events: [
                                Event(at: 0.1, kind: .screen, title: "Opened Now Playing"),
                                Event(at: 3.0, kind: .tap, title: "Play"),
                                Event(at: 3.1, kind: .log, title: "Player not ready, tap ignored", level: "warn"),
                                Event(at: 3.4, kind: .network, title: "/tracks/{id}/stream", status: 206, ms: 412),
                                Event(at: 6.2, kind: .tap, title: "Play"),
                                Event(at: 6.3, kind: .log, title: "Playing Paper Boats", level: "info"),
                                Event(at: 8.4, kind: .tap, title: "Play"),
                            ])
    static let fixing = clip("vote", bug("Voted once, it counted two", "Shutta", 9, .fixing, 39, key: 5, hoursAgo: 9),
                             words: words(("Voted once", 0.6, 1.5), ("it counted two", 4.2, 5.3)))
    static let doneGrid = clip("grid", bug("Same cover on every song", "delune", 8, .done, 31, key: 6, hoursAgo: 52,
                                           fix: Fix(summary: "Each song shows its own cover.", build: "57")),
                               words: words(("Same cover on every song", 0.6, 2.5)))
    static let doneList = clip("album", bug("Albums out of order", "delune", 14, .done, 28, key: 7, hoursAgo: 80,
                                            fix: Fix(summary: "Albums sort by name again.", build: "56")),
                               words: words(("Albums out of order", 0.6, 2.2)))

    static let all = [sent, fixing, fixed, doneGrid, doneList]

    private static func album(state: BugState, id: Int, key: Int) -> Bug {
        bug("I tap the album and it’s just blank", "delune", 14, state, id, key: key, hoursAgo: 0.1)
    }

    private static func bug(_ quote: String, _ app: String, _ length: Double, _ state: BugState, _ id: Int, key: Int,
                            hoursAgo: Double, fix: Fix? = nil) -> Bug {
        Bug(id: id, localID: UUID(uuidString: "00000000-0000-4000-8000-00000000000\(key)")!, app: app, quote: quote,
            duration: length, recordedAt: .now.addingTimeInterval(-hoursAgo * 3600), state: state, fix: fix)
    }

    private static func clip(_ file: String, _ bug: Bug, edit: Edit = Edit(), words: [Word]? = nil, events: [Event]? = nil) -> Clip {
        let info = bug.app == "delune"
            ? Info(app: "delune", version: "0.1.0", build: "57", phone: "iPhone 16 Pro", os: "iOS 26.2", connection: "Wi-Fi", battery: "64%")
            : Info(app: bug.app, version: "1.4", build: "212", phone: "iPhone 16 Pro", os: "iOS 26.2", connection: "5G", battery: "71%")
        return Clip(recording: Recording(bug: bug, words: words ?? albumWords, events: events ?? (bug.app == "delune" ? albumEvents : []),
                                         info: info, edit: edit),
                    url: Bundle.main.url(forResource: file, withExtension: "mp4")!)
    }

    private static let albumWords = words(("Okay, I tap the album", 0.5, 1.95), ("and it’s just blank", 5.7, 7.1),
                                          ("there should be songs here", 10.2, 11.6))

    private static let albumEvents = [
        Event(at: 0.1, kind: .screen, title: "Opened Albums"),
        Event(at: 0.6, kind: .network, title: "/me", status: 200, ms: 84),
        Event(at: 1.2, kind: .network, title: "/albums", status: 200, ms: 230),
        Event(at: 4.6, kind: .tap, title: "Low Tide"),
        Event(at: 4.7, kind: .screen, title: "Opened Low Tide"),
        Event(at: 5.1, kind: .network, title: "/albums/{id}", status: 500, ms: 1204,
              detail: "{\n  \"error\": \"track list is empty\",\n  \"token\": \"hidden\"\n}"),
        Event(at: 5.2, kind: .log, title: "Track list failed to load", level: "error", detail: "DecodingError: no value for key tracks"),
        Event(at: 5.4, kind: .network, title: "/covers/{id}", status: 200, ms: 96),
        Event(at: 5.8, kind: .log, title: "Showed an empty page", level: "warn"),
    ]

    private static func words(_ phrases: (String, Double, Double)...) -> [Word] {
        phrases.flatMap { text, start, end in
            let parts = text.split(separator: " ")
            let step = (end - start) / Double(parts.count)
            return parts.enumerated().map { Word(text: String($1), start: start + Double($0) * step, end: start + Double($0 + 1) * step) }
        }
    }

    /// A circle drawn by hand around the empty track list.
    static let circle: [CGPoint] = [(120, 586), (150, 552), (230, 540), (300, 556), (322, 592), (276, 626), (190, 634), (128, 612), (114, 574), (158, 542)]
        .map { CGPoint(x: $0.0 / 393, y: $0.1 / 852) }
}
#endif
