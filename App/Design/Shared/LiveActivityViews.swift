import SwiftUI

// The looks of the Live Activity. The widget supplies the data and the stop button's intent.

enum RecordingMood { case listening, recording, saving, ready }

/// Red while it records, a green tick once it can be opened.
struct RecordingDot: View {
    var mood = RecordingMood.recording
    var size: CGFloat = 12

    var body: some View {
        switch mood {
        case .listening, .recording:
            Circle().fill(Color.record).frame(width: size, height: size).accessibilityLabel("Recording")
        case .saving:
            Circle().fill(.white.opacity(0.4)).frame(width: size, height: size).accessibilityLabel("Saving")
        case .ready:
            Image(systemName: "checkmark").font(.system(size: size, weight: .heavy)).foregroundStyle(Color.lime).accessibilityLabel("Ready")
        }
    }
}

struct RecordingClock: View {
    var mood = RecordingMood.recording
    var since: Date

    var body: some View {
        switch mood {
        case .listening, .saving: EmptyView()
        case .recording:
            // Runs by itself, with no update from the app.
            Text(timerInterval: since...since.addingTimeInterval(8 * 3600), countsDown: false)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .foregroundStyle(.white)
        case .ready:
            Text("Ready").foregroundStyle(Color.lime)
        }
    }
}

/// Left of the island: red dot and your voice.
struct IslandLeading: View {
    var mood = RecordingMood.recording
    var levels: [Float]

    var body: some View {
        HStack(spacing: 7) {
            RecordingDot(mood: mood, size: 10)
            if mood != .ready {
                VoiceWave(levels: Array(levels.suffix(7))).frame(width: 30, height: 18)
            }
        }
        .padding(.leading, 4)
    }
}

/// Right of the island: the time.
struct IslandTrailing: View {
    var mood = RecordingMood.recording
    var since: Date

    var body: some View {
        RecordingClock(mood: mood, since: since)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .frame(maxWidth: 48)
    }
}

/// When another app shares the island there is room for one thing only.
struct IslandMinimal: View {
    var mood = RecordingMood.recording
    var body: some View { RecordingDot(mood: mood, size: 12) }
}

/// Lock Screen.
struct RecordingBanner<Stop: View>: View {
    var mood = RecordingMood.recording
    var since: Date
    var levels: [Float]
    @ViewBuilder var stop: Stop

    var body: some View {
        HStack(spacing: 14) {
            MothTile(size: 44)
            VoiceWave(levels: levels, color: mood == .recording || mood == .listening ? .lime : .white.opacity(0.35))
                .frame(maxWidth: .infinity)
                .frame(height: 34)
            RecordingClock(mood: mood, since: since)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .frame(minWidth: 52, alignment: .trailing)
            if mood == .recording { stop }
        }
        .padding(16)
    }
}

/// The red square button.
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
