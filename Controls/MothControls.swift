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
                Label("Record a bug", systemImage: "record.circle")
                    .controlWidgetActionHint("Record a bug")
            }
            .tint(.moth)
        }
        .displayName("Record a bug")
        .description("Films the screen and records your voice.")
    }
}

/// His voice and the time, at the top of the screen. Tapping it stops the recording and opens Moth.
struct RecordingActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MothActivity.self) { context in
            HStack(spacing: 16) {
                StageDot(stage: context.state.stage)
                Wave(levels: context.state.wave).frame(height: 34)
                Clock(state: context.state).font(.title3.weight(.semibold))
                if context.state.stage == .recording { StopButton() }
            }
            .padding(18)
            .activityBackgroundTint(.black)
            .activitySystemActionForegroundColor(.white)
            .widgetURL(link(context.state))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { StageDot(stage: context.state.stage).padding(.leading, 6) }
                DynamicIslandExpandedRegion(.trailing) { Clock(state: context.state) }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 16) {
                        Wave(levels: context.state.wave).frame(height: 40)
                        if context.state.stage == .recording { StopButton() }
                    }
                }
            } compactLeading: {
                HStack(spacing: 6) {
                    StageDot(stage: context.state.stage, size: 9)
                    Wave(levels: Array(context.state.wave.suffix(5))).frame(width: 26, height: 16)
                }
            } compactTrailing: {
                Clock(state: context.state).frame(maxWidth: 44)
            } minimal: {
                StageDot(stage: context.state.stage, size: 11)
            }
            .widgetURL(link(context.state))
            .keylineTint(.moth)
        }
    }

    private func link(_ state: MothActivity.ContentState) -> URL {
        state.stage == .recording ? MothLink.stop : MothLink.open
    }
}

private struct StageDot: View {
    var stage: MothActivity.ContentState.Stage
    var size: CGFloat = 14

    var body: some View {
        switch stage {
        case .listening, .recording: Circle().fill(.red).frame(width: size, height: size).accessibilityLabel("Recording")
        case .finishing: Circle().fill(.gray).frame(width: size, height: size).accessibilityLabel("Finishing")
        case .ready:
            Image(systemName: "checkmark.circle.fill").font(.system(size: size + 2)).foregroundStyle(.moth).accessibilityLabel("Ready")
        }
    }
}

private struct Clock: View {
    var state: MothActivity.ContentState

    var body: some View {
        Group {
            if state.stage == .recording {
                Text(timerInterval: state.since...state.since.addingTimeInterval(8 * 3600), countsDown: false)
            } else if state.stage == .ready {
                Text("Ready")
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .foregroundStyle(.white)
    }
}

private struct Wave: View {
    var levels: [Float]

    var body: some View {
        GeometryReader { space in
            HStack(spacing: 2.5) {
                ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                    Capsule().fill(.moth).frame(height: max(3, space.size.height * CGFloat(min(max(level, 0), 1))))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

private struct StopButton: View {
    var body: some View {
        Button(intent: StopRecordingIntent()) {
            Image(systemName: "stop.fill").font(.title3).padding(4)
        }
        .buttonBorderShape(.circle)
        .tint(.red)
        .accessibilityLabel("Stop")
    }
}

extension ShapeStyle where Self == Color {
    /// The green of the moth's light.
    static var moth: Color { Color(red: 0.608, green: 0.882, blue: 0.365) }
}
