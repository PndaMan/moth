import SwiftUI

// The looks of the Live Activity. The widget target supplies the data and the stop button's intent.

struct RecordingDot: View {
    var size: CGFloat = 12
    var body: some View {
        Circle().fill(Color.record).frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct RecordingClock: View {
    var since: Date
    var body: some View {
        Text(timerInterval: since...since.addingTimeInterval(3600), countsDown: false)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .contentTransition(.identity)
    }
}

/// Left of the island: red dot and your voice.
struct IslandLeading: View {
    var levels: [Float]
    var body: some View {
        HStack(spacing: 7) {
            RecordingDot(size: 10)
            VoiceWave(levels: Array(levels.suffix(12))).frame(width: 34, height: 18)
        }
        .padding(.leading, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Recording")
    }
}

/// Right of the island: the time.
struct IslandTrailing: View {
    var since: Date
    var body: some View {
        RecordingClock(since: since)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(maxWidth: 46)
    }
}

/// When another app shares the island there is room for one thing only.
struct IslandMinimal: View {
    var body: some View { RecordingDot(size: 12).accessibilityLabel("Recording") }
}

/// Lock Screen, and the island when it is held open.
struct RecordingBanner<Stop: View>: View {
    var since: Date
    var levels: [Float]
    @ViewBuilder var stop: Stop

    var body: some View {
        HStack(spacing: 14) {
            MothTile(size: 44)
            VoiceWave(levels: Array(levels.suffix(28)))
                .frame(maxWidth: .infinity)
                .frame(height: 34)
            RecordingClock(since: since)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 60)
            stop
        }
        .padding(16)
    }
}

/// The red square button. Wrap it in the widget's `Button(intent:)`.
struct StopMark: View {
    var size: CGFloat = 44
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.12, style: .continuous)
            .fill(.white)
            .frame(width: size * 0.36, height: size * 0.36)
            .frame(width: size, height: size)
            .background(Color.record, in: .circle)
            .accessibilityLabel("Stop")
    }
}
