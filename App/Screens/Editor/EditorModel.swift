import MothCore
import Observation
import SwiftUI

enum EditorTool: String, CaseIterable, Identifiable {
    case trim, draw, hide
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .trim: "Trim"
        case .draw: "Draw"
        case .hide: "Hide"
        }
    }

    var symbol: String {
        switch self {
        case .trim: "timeline.selection"
        case .draw: "scribble.variable"
        case .hide: "eye.slash"
        }
    }
}

/// One recording being tidied up. Every change is one step back with Undo, whatever the tool.
@MainActor @Observable final class EditorModel {
    static let shortest: TimeInterval = 1

    let playback: Playback
    private(set) var recording: Recording
    let phrases: [Phrase]
    var tool = EditorTool.trim
    /// The line or box under the finger, not yet kept.
    var line: [CGPoint] = []
    var box: CGRect?
    private var steps: [Edit] = []

    init(recording: Recording, video: URL) {
        self.recording = recording
        phrases = Phrase.split(recording.words)
        playback = Playback(url: video, duration: recording.bug.duration)
        if let trim = recording.edit.trim { playback.range = trim }
    }

    var edit: Edit { recording.edit }
    var canUndo: Bool { !steps.isEmpty }
    /// True while a finger is on the video. The controls get out of the way.
    var marking: Bool { !line.isEmpty || box != nil }

    var app: String {
        get { recording.bug.app }
        set {
            recording.bug.app = newValue
            recording.info.app = newValue
        }
    }

    var title: String {
        get { recording.bug.name }
        set {
            let title = String(newValue.trimmed.prefix(Title.longest)).trimmed
            guard !title.isEmpty, title != recording.bug.name else { return }
            recording.bug.title = title
            recording.bug.titleBy = .him
        }
    }

    // MARK: Trim

    func beginStep() { steps.append(edit) }

    /// Forget the step if nothing came of it.
    func endStep() {
        if steps.last == edit { steps.removeLast() }
    }

    func moveStart(to wish: TimeInterval) {
        let start = min(max(0, snap(wish, to: phrases.map { $0.start - 0.15 })), playback.range.upperBound - Self.shortest)
        setTrim(max(0, start)...playback.range.upperBound)
        playback.seek(to: playback.range.lowerBound)
    }

    func moveEnd(to wish: TimeInterval) {
        let end = max(min(playback.duration, snap(wish, to: phrases.map { $0.end + 0.25 })), playback.range.lowerBound + Self.shortest)
        setTrim(playback.range.lowerBound...min(playback.duration, end))
        playback.seek(to: playback.range.upperBound)
    }

    private func setTrim(_ range: ClosedRange<TimeInterval>) {
        playback.range = range
        let whole = range.lowerBound < 0.05 && range.upperBound > playback.duration - 0.05
        recording.edit.trim = whole ? nil : range
    }

    /// Handles stick lightly to the edges of what he said, so a trim never clips a word by accident.
    private func snap(_ time: TimeInterval, to edges: [TimeInterval]) -> TimeInterval {
        let reach = playback.duration * 0.018
        guard let near = edges.min(by: { abs($0 - time) < abs($1 - time) }), abs(near - time) < reach else { return time }
        return near
    }

    // MARK: Draw and hide

    func drag(from start: CGPoint, to point: CGPoint) {
        switch tool {
        case .trim:
            break
        case .draw:
            if line.isEmpty { playback.pause() }
            if let last = line.last, hypot(last.x - point.x, last.y - point.y) < 0.004 { return }
            line.append(point.held)
        case .hide:
            if box == nil { playback.pause() }
            let a = start.held, b = point.held
            box = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        }
    }

    func lift() {
        if !line.isEmpty {
            beginStep()
            recording.edit.strokes.append(Stroke(line: line, from: playback.time))
        }
        if let box, box.width > 0.03, box.height > 0.012 {
            beginStep()
            recording.edit.hides.append(Hide(box: box))
        }
        cancelMark()
    }

    func cancelMark() {
        line = []
        box = nil
    }

    func undo() {
        guard let last = steps.popLast() else { return }
        recording.edit = last
        playback.range = last.trim ?? 0...playback.duration
        if !playback.range.contains(playback.time) { playback.seek(to: playback.range.lowerBound) }
    }
}

private extension CGPoint {
    /// Kept inside the picture.
    var held: CGPoint { CGPoint(x: min(1, max(0, x)), y: min(1, max(0, y))) }
}
