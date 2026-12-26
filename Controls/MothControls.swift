import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main struct MothControls: WidgetBundle {
    var body: some Widget {
        RecordControl()
        RecordingActivity()
    }
}

/// In Control Center, on the Lock Screen and on the Action button.
struct RecordControl: ControlWidget {
    static let kind = "com.pndaman.moth.record"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: RecordBugIntent()) {
                Label("Record a bug", image: "moth.symbol")
                    .controlWidgetActionHint("Record a bug")
            }
            .tint(.lime)
        }
        .displayName("Record a bug")
        .description("Films the screen and records your voice.")
    }
}

/// His voice and the time, at the top of the screen. Tapping it stops the recording and opens Moth.
struct RecordingActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MothActivity.self) { context in
            let state = context.state
            RecordingBanner(mood: state.mood, since: state.since, levels: state.wave, deaf: state.isDeaf) {
                Button(intent: StopRecordingIntent()) { StopMark() }.buttonStyle(.plain)
            }
            .activityBackgroundTint(.black.opacity(0.75))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(link(state))
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { MothTile(size: 44).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.trailing) {
                    RecordingClock(mood: state.mood, since: state.since)
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .frame(minHeight: 44)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 16) {
                        Group {
                            if state.isDeaf { NoVoice(size: 26) } else { VoiceWave(levels: state.wave) }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        if state.mood == .recording {
                            Button(intent: StopRecordingIntent()) { StopMark() }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                IslandLeading(mood: state.mood, levels: state.wave, deaf: state.isDeaf)
            } compactTrailing: {
                IslandTrailing(mood: state.mood, since: state.since)
            } minimal: {
                IslandMinimal(mood: state.mood, deaf: state.isDeaf)
            }
            .widgetURL(link(state))
            .keylineTint(.lime)
        }
    }

    private func link(_ state: MothActivity.ContentState) -> URL {
        // Opening Moth gets the microphone back, so then a tap mustn't end the recording.
        state.stage == .recording && !state.isDeaf ? MothLink.stop : MothLink.open
    }
}

private extension MothActivity.ContentState {
    /// Only matters while there's something to hear.
    var isDeaf: Bool { deaf && (stage == .listening || stage == .recording) }

    var mood: RecordingMood {
        switch stage {
        case .listening: .listening
        case .recording: .recording
        case .finishing: .saving
        case .ready: .ready
        }
    }
}
