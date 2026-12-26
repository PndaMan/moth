import Foundation

/// One bug, from the moment it's recorded until it's closed.
public struct Bug: Identifiable, Codable, Sendable, Hashable {
    /// The GitHub issue number; 0 until sent.
    public var id: Int
    public var localID: UUID
    /// "delune"
    public var app: String
    /// The sentence that says what broke.
    public var quote: String
    public var duration: TimeInterval
    public var recordedAt: Date
    public var state: BugState
    public var fix: Fix?
    /// The issue this one records again, after Still broken.
    public var again: Int?

    public init(
        id: Int = 0, localID: UUID = UUID(), app: String, quote: String, duration: TimeInterval,
        recordedAt: Date, state: BugState = .draft, fix: Fix? = nil, again: Int? = nil
    ) {
        self.id = id
        self.localID = localID
        self.app = app
        self.quote = quote
        self.duration = duration
        self.recordedAt = recordedAt
        self.state = state
        self.fix = fix
        self.again = again
    }
}

public enum BugState: String, Codable, Sendable, CaseIterable {
    case draft, sending, sent, fixing, fixed, done
}

/// What an agent says about a bug it took on.
public struct Fix: Codable, Sendable, Hashable {
    /// What changed, in one plain sentence. Empty while it isn't fixed.
    public var summary: String
    /// What broke it, in one plain sentence. Can come before the fix does.
    public var cause: String
    /// A picture of the same screen with the fix, as a path in the bugs repository.
    public var after: String?
    public var pullRequest: URL?
    public var build: String?

    public init(summary: String, cause: String = "", after: String? = nil, pullRequest: URL? = nil, build: String? = nil) {
        self.summary = summary
        self.cause = cause
        self.after = after
        self.pullRequest = pullRequest
        self.build = build
    }

    /// Lists saved before `cause` existed still open.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        summary = try values.decodeIfPresent(String.self, forKey: .summary) ?? ""
        cause = try values.decodeIfPresent(String.self, forKey: .cause) ?? ""
        after = try values.decodeIfPresent(String.self, forKey: .after)
        pullRequest = try values.decodeIfPresent(URL.self, forKey: .pullRequest)
        build = try values.decodeIfPresent(String.self, forKey: .build)
    }
}

/// One spoken word, in seconds from the start of the video.
public struct Word: Codable, Sendable, Hashable {
    public var text: String
    public var start, end: TimeInterval

    public init(text: String, start: TimeInterval, end: TimeInterval) {
        self.text = text
        self.start = start
        self.end = end
    }
}

public enum EventKind: String, Codable, Sendable, CaseIterable {
    case tap, screen, log, network
}

/// Something the recorded app did, in seconds from the start of the video.
public struct Event: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var at: TimeInterval
    public var kind: EventKind
    public var title: String
    /// Logs only: debug, info, warn or error.
    public var level: String?
    /// Network only.
    public var status: Int?
    public var ms: Int?
    /// Only when a call failed.
    public var detail: String?

    public init(
        id: UUID = UUID(), at: TimeInterval, kind: EventKind, title: String, level: String? = nil,
        status: Int? = nil, ms: Int? = nil, detail: String? = nil
    ) {
        self.id = id
        self.at = at
        self.kind = kind
        self.title = title
        self.level = level
        self.status = status
        self.ms = ms
        self.detail = detail
    }

    /// An error in the log, or a call that didn't come back with a good status.
    public var isFailure: Bool {
        switch kind {
        case .log: level == "error"
        case .network: status.map { $0 >= 400 || $0 <= 0 } ?? true
        case .tap, .screen: false
        }
    }
}

public struct Info: Codable, Sendable, Hashable {
    public var app, version, build, phone, os, connection, battery: String

    public init(
        app: String = "", version: String = "", build: String = "", phone: String = "", os: String = "",
        connection: String = "", battery: String = ""
    ) {
        self.app = app
        self.version = version
        self.build = build
        self.phone = phone
        self.os = os
        self.connection = connection
        self.battery = battery
    }
}

public struct Recording: Codable, Sendable, Hashable {
    public var bug: Bug
    public var words: [Word]
    public var events: [Event]
    public var info: Info
    public var edit: Edit
    /// When he drew, in a video that has the lines in it already. Only says where to look; nothing is drawn from it.
    public var drawnAt: [TimeInterval]?

    public init(bug: Bug, words: [Word] = [], events: [Event] = [], info: Info = Info(), edit: Edit = Edit(), drawnAt: [TimeInterval]? = nil) {
        self.bug = bug
        self.words = words
        self.events = events
        self.info = info
        self.edit = edit
        self.drawnAt = drawnAt
    }
}

/// A place on the video: 0...1 in both axes, from the top left.
public struct Point: Codable, Sendable, Hashable {
    public var x, y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// A line drawn on the video. It shows from `from` until the end.
public struct Stroke: Codable, Sendable, Hashable {
    public var points: [Point]
    public var from: TimeInterval

    public init(points: [Point], from: TimeInterval) {
        self.points = points
        self.from = from
    }
}

/// A rectangle, 0...1 in both axes from the top left, that's unreadable for the whole video.
public struct Hide: Codable, Sendable, Hashable {
    public var x, y, width, height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct Edit: Codable, Sendable, Hashable {
    public var trim: ClosedRange<TimeInterval>?
    public var strokes: [Stroke]
    public var hides: [Hide]

    public init(trim: ClosedRange<TimeInterval>? = nil, strokes: [Stroke] = [], hides: [Hide] = []) {
        self.trim = trim
        self.strokes = strokes
        self.hides = hides
    }

    public var isEmpty: Bool { trim == nil && strokes.isEmpty && hides.isEmpty }
}
