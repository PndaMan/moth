import MothCore
import SwiftUI

enum BugTab: String, CaseIterable, Identifiable {
    case voice, network, logs, info
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .voice: "Voice"
        case .network: "Network"
        case .logs: "Logs"
        case .info: "Info"
        }
    }
}

/// The lines of one tab. Tap a line and the video goes there. While it plays, the line of the moment is green.
struct BugTabContent: View {
    var tab: BugTab
    var recording: Recording
    var playback: Playback
    /// Kept free at the bottom for the buttons.
    var room: CGFloat

    var body: some View {
        switch tab {
        case .voice:
            let phrases = Phrase.split(recording.words)
            TimedList(rows: phrases.map { .init(id: "\($0.start)", at: $0.start, title: $0.text) },
                      playback: playback, room: room, empty: "Nothing said", symbol: "waveform")
        case .network:
            TimedList(rows: recording.events.filter { $0.kind == .network }.map {
                .init(id: $0.id.uuidString, at: $0.at, title: $0.title, side: $0.result, failed: $0.isFailure, detail: $0.isFailure ? $0.detail : nil)
            }, playback: playback, room: room, empty: "No calls", symbol: "network")
        case .logs:
            TimedList(rows: recording.events.filter { $0.kind != .network }.map {
                .init(id: $0.id.uuidString, at: $0.at, title: $0.title, side: $0.word, failed: $0.isFailure,
                      detail: $0.isFailure ? $0.detail : nil, tap: $0.kind == .tap)
            }, playback: playback, room: room, empty: "No logs", symbol: "text.alignleft")
        case .info:
            InfoList(bug: recording.bug, info: recording.info, room: room)
        }
    }
}

private extension Event {
    var result: String {
        guard let status, status > 0 else { return String(localized: "Failed") }
        if !isFailure, let ms { return "\(ms) ms" }
        return "\(status)"
    }

    var word: String? {
        switch level {
        case "error": String(localized: "Error")
        case "warn": String(localized: "Warning")
        default: nil
        }
    }
}

struct TimedRow: Identifiable {
    var id: String
    var at: TimeInterval
    var title: String
    var side: String?
    var failed = false
    var detail: String?
    var tap = false
}

struct TimedList: View {
    var rows: [TimedRow]
    var playback: Playback
    var room: CGFloat
    var empty: LocalizedStringKey
    var symbol: String

    /// The last thing that happened up to now.
    private var current: String? { rows.last { $0.at <= playback.time + 0.05 }?.id }

    var body: some View {
        if rows.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 30, weight: .medium))
                Text(empty).font(.headline)
            }
            .foregroundStyle(Color.quiet)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, room)
            .accessibilityElement(children: .combine)
        } else {
            ScrollViewReader { list in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { row in
                            TimedLine(row: row, on: row.id == current) { playback.seek(to: row.at + 0.02) }
                                .id(row.id)
                        }
                    }
                    .padding(.horizontal, 24)
                }
                .contentMargins(.bottom, room, for: .scrollContent)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .onChange(of: current) {
                    guard playback.playing, let current else { return }
                    withAnimation(.smooth) { list.scrollTo(current, anchor: .center) }
                }
            }
        }
    }
}

private struct TimedLine: View {
    var row: TimedRow
    var on: Bool
    var action: () -> Void
    @State private var taps = 0
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: row.at.clock)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(on ? Color.lime : Color.quiet)
                        .frame(minWidth: 40, alignment: .leading)
                        .fixedSize()
                    if row.tap {
                        Image(systemName: "hand.tap.fill").font(.footnote).foregroundStyle(on ? Color.lime : Color.quiet)
                            .accessibilityLabel("Tap")
                    }
                    Text(verbatim: row.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(on ? Color.lime : .white)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let side = row.side {
                        Text(verbatim: side)
                            .font(.subheadline.weight(row.failed ? .bold : .regular).monospacedDigit())
                            .foregroundStyle(row.failed ? Color.trouble : Color.quiet)
                    }
                }
                if let detail = row.detail {
                    Text(verbatim: detail)
                        .font(.footnote.monospaced())
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.leading)
                        .lineLimit(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color.trouble.opacity(0.13), in: .rect(cornerRadius: 12, style: .continuous))
                        .padding(.leading, type.isAccessibilitySize ? 0 : 50)
                }
            }
            .padding(.vertical, 13)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.1)).frame(height: 1) }
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = [row.title, row.detail].compactMap(\.self).joined(separator: "\n")
            }
        }
        .sensoryFeedback(.selection, trigger: taps)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct InfoList: View {
    var bug: Bug
    var info: Info
    var room: CGFloat

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                row("App", "\(info.app) \(info.version) (\(info.build))")
                row("Phone", "\(info.phone), \(info.os)")
                row("Connection", info.connection)
                row("Battery", info.battery)
                row("Recorded", bug.recordedAt.friendly)
                if bug.id > 0 { row("Number", "#\(bug.id)") }
            }
            .padding(.horizontal, 24)
        }
        .contentMargins(.bottom, room, for: .scrollContent)
    }

    private func row(_ name: LocalizedStringKey, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                Text(name).foregroundStyle(Color.quiet)
                Spacer(minLength: 0)
                Text(verbatim: value).lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.footnote).foregroundStyle(Color.quiet)
                Text(verbatim: value)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.body)
        .padding(.vertical, 13)
        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.1)).frame(height: 1) }
        .textSelection(.enabled)
        .accessibilityElement(children: .combine)
    }
}

/// Grey lines where the words will be.
private struct LoadingLines: View {
    @State private var dim = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            ForEach([0.62, 0.48, 0.7], id: \.self) { width in
                HStack(spacing: 14) {
                    Capsule().frame(width: 36, height: 12)
                    GeometryReader { space in Capsule().frame(width: space.size.width * width, height: 12) }
                }
                .frame(height: 12)
            }
            Spacer()
        }
        .foregroundStyle(.white.opacity(dim ? 0.08 : 0.18))
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .onAppear { if !still { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { dim = true } } }
        .accessibilityHidden(true)
    }
}
