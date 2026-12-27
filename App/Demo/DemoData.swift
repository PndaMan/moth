#if DEBUG
import Foundation
import MothCore

/// Every name, album and place in here is invented.
enum Demo {
    struct Clip {
        var recording: Recording
        var url: URL
        var focus: CGFloat = Still.middle
        /// Shares the picture of this one.
        var like: UUID?
    }

    /// Just recorded, not sent yet. The editor opens with this one.
    static let fresh = clip("album", album(state: .draft, id: 0, key: 1), edit: Edit())
    /// The same bug with a circle and a hidden box on it.
    static let marked = clip("album", album(state: .draft, id: 0, key: 2), edit: Edit(
        trim: 0.3...13.1,
        strokes: [Stroke(line: circle, from: 5.6)],
        hides: [Hide(x: 0.03, y: 0.823, width: 0.94, height: 0.07)]))

    static let sent = clip("album-sent", album(state: .sent, id: 41, key: 3), focus: 0.69)
    static let checking = clip("album-sent", bug("I tap the album and it’s just blank", "delune", 14, .fixed, 38, key: 4, hoursAgo: 11,
                                                  title: "Album opens empty", place: "Album",
                                                  fix: answer("Songs load every time you open an album.", build: "58",
                                                              cause: "Going back and in again emptied the song list.", after: "after-album", before: 24,
                                                              pullRequest: "https://github.com/PndaMan/delune/pull/231")),
                               focus: 0.69)
    static let vote = clip("vote", bug("Voted once, it counted two", "Shutta", 9, .sent, 39, key: 5, hoursAgo: 9, title: "One vote counts twice", place: "Duel"),
                           words: words(("Voted once", 0.6, 1.5), ("it counted two", 4.2, 5.3)), focus: 0.81)

    /// The home screen: three to check, four in work, four done.
    static let all = [
        checking,
        short("duel", "Turn gets skipped", "Duel", "It skipped my turn", "Shutta", .fixed, 36, 0.5, 1.7, after: "after-duel", "You always get your turn."),
        short("map", "Catch pinned off the water", "Map", "My catch is pinned next to the dam, not in it", "Currents", .fixed, 35, 0.25, 3.3, after: "after-map", "The pin uses the spot where you logged the fish.", before: 22),
        clip("play", bug("Play does nothing until I tap it twice", "delune", 11, .fixing, 34, key: 8, hoursAgo: 13, title: "Play needs two taps", place: "Player"),
             words: words(("Play does nothing", 0.4, 1.9), ("until I tap it twice", 4.0, 5.4), ("see", 8.8, 9.5)),
             events: [
                 Event(at: 0.1, kind: .screen, title: "Opened Now Playing"),
                 Event(at: 3.0, kind: .tap, title: "Play"),
                 Event(at: 3.1, kind: .log, title: "Player not ready, tap ignored", level: "warn"),
                 Event(at: 3.4, kind: .network, title: "/tracks/{id}/stream", status: 206, ms: 412),
                 Event(at: 6.2, kind: .tap, title: "Play"),
             ], focus: 0.81),
        short("note", "G is heard as A", "Tuner", "I’m playing G and it says A", "Flutio", .fixing, 33, 0.41, 2.5, cause: "It hears the overtone, not the note."),
        vote,
        short("catch", "Fish weight shows NaN", "Catches", "My tilapia weighs NaN", "Currents", .sent, 32, 0.4, 1.8),
        clip("grid", bug("Same cover on every song", "delune", 8, .done, 31, key: 6, hoursAgo: 52, title: "Every song has one cover", place: "On repeat",
                         fix: Fix(summary: "Each song shows its own cover.", build: "57")),
             words: words(("Same cover on every song", 0.6, 2.5)), focus: 0.35),
        short("feed", "Second photo never loads", "Feed", "The second photo never loads", "Shutta", .done, 30, 0.78, 2.4, "Photos load as you scroll."),
        short("words", "Lyrics run ahead", "Player", "Lyrics run ahead of the song", "delune", .done, 29, 0.41, 2.0, "Lyrics follow the sound."),
        short("list", "Albums are not in order", "Albums", "Albums are out of order", "delune", .done, 28, 0.27, 1.8, "Albums sort by name."),
    ] + old

    /// Fixed weeks ago.
    private static let old = [
        past("album", "Album loses its songs", "Album", "The songs were there and now they’re gone", "delune", 24, 28, "Songs stay when you go back."),
        past("play", "Song restarts on unlock", "Player", "I unlock it and it starts over", "delune", 23, 33, "The song carries on after you unlock."),
        past("map", "Pin drops on the wrong bank", "Map", "That’s the other side of the river", "Currents", 22, 39, "The pin stays where you put it."),
        past("vote", "Vote button stays grey", "Duel", "I can’t vote, it’s just grey", "Shutta", 21, 46, "You can vote as soon as both photos show."),
        past("grid", "Queue shows old covers", "On repeat", "These covers are from the last playlist", "delune", 20, 51, "Covers change with the queue."),
        past("words", "Lyrics stop halfway", "Player", "And then the lyrics just stop", "delune", 19, 58, "Lyrics run to the end."),
        past("note", "Tuner hears the fan", "Tuner", "I’m not even playing", "Flutio", 18, 66, "Quiet room noise is ignored."),
        past("feed", "Photo loads upside down", "Feed", "Why is it upside down", "Shutta", 17, 73, "Photos show the right way up."),
    ]

    /// A year of bugs, to see that a long list stays quick and easy to find your way in.
    static let year: [Clip] = (0..<230).map { index in
        let like = old[index * 5 % old.count], bug = like.recording.bug
        var copy = like
        copy.recording.bug = Bug(id: 0, app: bug.app, title: bug.title, quote: bug.quote, duration: bug.duration,
                                 recordedAt: bug.recordedAt.addingTimeInterval(-Double(index + 9) * 31 * 3600), state: .done, fix: bug.fix, place: bug.place)
        copy.recording.bug.localID = UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012d", 1000 + index))!
        copy.like = bug.localID
        return copy
    }

    /// The longest titles there can be, with long words in them.
    static let long: [Clip] = {
        let titles = ["Notification permissions disappear again", "Synchronisation overwrites all playlists", "Accessibility descriptions never showing",
                      "Uncharacteristically slow recommendation"]
        return all.enumerated().map { index, clip in
            var copy = clip
            copy.recording.bug.title = String(titles[index % titles.count].prefix(Title.longest))
            return copy
        }
    }()

    private static func past(_ file: String, _ title: String, _ place: String, _ quote: String, _ app: String, _ id: Int, _ days: Double,
                             _ summary: String) -> Clip {
        let focus: CGFloat = switch file {
        case "album": 0.62
        case "play", "vote": 0.81
        case "map": 0.25
        case "grid": 0.35
        case "feed": 0.78
        default: 0.41
        }
        return clip(file, bug(quote, app, 5, .done, id, key: id, hoursAgo: days * 24, title: title, place: place, fix: answer(summary, build: "49")),
                    words: words((quote, 0.4, 2.4)), focus: focus)
    }

    private static func answer(_ summary: String, build: String?, cause: String = "", after: String? = nil, pullRequest: String? = nil,
                               before: Int? = nil) -> Fix {
        var fix = Fix(summary: summary, pullRequest: pullRequest.flatMap(URL.init), build: build)
        fix.cause = cause
        fix.after = after
        fix.before = before
        return fix
    }

    private static func short(_ file: String, _ title: String, _ place: String, _ quote: String, _ app: String, _ state: BugState, _ id: Int, _ focus: CGFloat,
                              _ said: Double, after: String? = nil, cause: String? = nil,
                              _ summary: String? = nil, before: Int? = nil) -> Clip {
        let fix = summary == nil && cause == nil ? nil : answer(summary ?? "", build: summary == nil ? nil : "58", cause: cause ?? "", after: after, before: before)
        return clip(file, bug(quote, app, 5, state, id, key: id, hoursAgo: Double(48 - id) * (state == .done ? 6 : 1), title: title, place: place, fix: fix),
             words: words((quote, 0.4, 0.4 + said)), focus: focus)
    }

    private static func album(state: BugState, id: Int, key: Int) -> Bug {
        bug("I tap the album and it’s just blank", "delune", 14, state, id, key: key, hoursAgo: 0.1, title: "Album opens empty", place: "Album")
    }

    private static func bug(_ quote: String, _ app: String, _ length: Double, _ state: BugState, _ id: Int, key: Int,
                            hoursAgo: Double, title: String, place: String, fix: Fix? = nil) -> Bug {
        Bug(id: id, localID: UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012d", key))!, app: app, title: title, quote: quote,
            duration: length, recordedAt: .now.addingTimeInterval(-hoursAgo * 3600), state: state, fix: fix, place: place)
    }

    private static func clip(_ file: String, _ bug: Bug, edit: Edit = Edit(), words: [Word]? = nil, events: [Event]? = nil,
                             focus: CGFloat = Still.middle) -> Clip {
        let info = bug.app == "delune"
            ? Info(app: "delune", version: "0.1.0", build: "57", phone: "iPhone 16 Pro", os: "iOS 26.2", connection: "Wi-Fi", battery: "64%")
            : Info(app: bug.app, version: "1.4", build: "212", phone: "iPhone 16 Pro", os: "iOS 26.2", connection: "5G", battery: "71%")
        return Clip(recording: Recording(bug: bug, words: words ?? albumWords, events: events ?? (bug.app == "delune" ? albumEvents : []),
                                         info: info, edit: edit),
                    url: Bundle.main.url(forResource: file, withExtension: "mp4")!, focus: focus)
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
    static let circle: [CGPoint] = [(120.0, 586.0), (150, 552), (230, 540), (300, 556), (322, 592), (276, 626), (190, 634), (128, 612), (114, 574), (158, 542)]
        .map { CGPoint(x: $0.0 / 393, y: $0.1 / 852) }
}
#endif
