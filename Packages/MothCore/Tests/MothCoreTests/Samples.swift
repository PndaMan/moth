import Foundation
@testable import MothCore

enum Samples {
    static let words = [
        ("Okay,", 0.4, 0.7), ("I", 0.8, 0.9), ("tap", 0.9, 1.2), ("the", 1.2, 1.3), ("album", 1.3, 1.8),
        ("and", 5.9, 6.1), ("it’s", 6.1, 6.3), ("just", 6.3, 6.6), ("blank.", 6.6, 7.1),
        ("There", 10.2, 10.4), ("should", 10.4, 10.7), ("be", 10.7, 10.8), ("songs", 10.8, 11.2), ("here.", 11.2, 11.5),
    ].map { Word(text: $0.0, start: $0.1, end: $0.2) }

    static func id(_ n: Int) -> UUID { UUID(uuidString: "00000000-0000-4000-8000-00000000000\(n)")! }

    static let recording = Recording(
        bug: Bug(
            id: 7, localID: id(0), app: "delune", title: "Album opens empty", titleBy: .phone, quote: "It’s just blank", duration: 14,
            recordedAt: Date(timeIntervalSince1970: 1_798_311_840), state: .sent, place: "Albums"
        ),
        words: words,
        events: [
            Event(id: id(1), at: 0.2, kind: .screen, title: "Albums"),
            Event(id: id(2), at: 5, kind: .tap, title: "Low Tide"),
            Event(id: id(3), at: 5.1, kind: .network, title: "/albums/{id}", status: 500, ms: 212, detail: "error: track list is empty\ntoken: hidden"),
            Event(id: id(4), at: 5.4, kind: .log, title: "Track list failed to load", level: "error"),
            Event(id: id(5), at: 6, kind: .network, title: "/covers/{id}", status: 200, ms: 80),
        ],
        info: Info(app: "delune", version: "0.1.0", build: "57", phone: "iPhone", os: "iOS 26.2", connection: "Wi-Fi", battery: "64%"),
        edit: Edit(
            trim: 0.5...13, strokes: [Stroke(points: [Point(x: 0.3, y: 0.7), Point(x: 0.8, y: 0.7)], from: 5.9)],
            hides: [Hide(x: 0.1, y: 0.05, width: 0.4, height: 0.05)]
        ),
        drawnAt: [5.4]
    )
}
