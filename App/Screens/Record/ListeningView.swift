import MothCore
import SwiftUI

/// The microphone is already on. Apple's own sheet covers the lower half, so everything here stays above it.
struct ListeningView: View {
    @Environment(MothModel.self) private var model
    @State private var began = false

    var body: some View {
        GeometryReader { space in
            VStack(spacing: 24) {
                RestingMoth(size: 84)
                VoiceMeter(recorder: model.recorder).frame(width: min(280, space.size.width - 80), height: 68)
                Text("Listening").font(.title2.weight(.bold))
            }
            .frame(maxWidth: .infinity)
            .padding(.top, space.size.height * 0.1)

            // Under Apple's sheet. It only shows if that sheet was closed without starting, and brings it back.
            Button("Start") { model.record() }
                .buttonStyle(.main)
                .frame(maxWidth: .infinity)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
        }
        .overlay(alignment: .topLeading) {
            RoundButton(symbol: "xmark", label: "Cancel") { model.recorder.discard() }
                .padding(.leading, 20)
        }
        .background { Backdrop() }
        .foregroundStyle(.white)
        .sensoryFeedback(.start, trigger: began)
        .onAppear {
            began = true
            AccessibilityNotification.Announcement("Listening").post()
        }
    }
}

/// Moth opened while the screen is being recorded, or the file being written after the stop.
struct RecordingView: View {
    /// nil once it has stopped.
    var since: Date?
    @Environment(MothModel.self) private var model
    @State private var stopping = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            MothTile(size: 84)
            Group {
                if since != nil {
                    VoiceMeter(recorder: model.recorder)
                } else {
                    SettlingWave()
                }
            }
            .frame(width: 280, height: 68)
            if let since {
                RecordingClock(since: since)
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
            } else {
                Text("Saving").font(.title2.weight(.bold))
            }
            Spacer()
            Button {
                stopping = true
                Task { await model.recorder.stop() }
            } label: {
                StopMark(size: 84)
            }
            .buttonStyle(.plain)
            .disabled(stopping)
            .opacity(since == nil ? 0 : 1)
            .accessibilityHidden(since == nil)
            .padding(.bottom, 28)
        }
        .frame(maxWidth: .infinity)
        .background { Backdrop() }
        .foregroundStyle(.white)
        .sensoryFeedback(.stop, trigger: stopping)
    }
}

/// Your voice, a moment ago on the left and now on the right.
struct VoiceMeter: View {
    var recorder: any Recorder
    var bars = 40
    @State private var levels: [Float] = []
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VoiceWave(levels: Array(repeating: 0, count: max(0, bars - levels.count)) + levels)
            .task {
                while !Task.isCancelled {
                    levels.append(recorder.level)
                    if levels.count > bars { levels.removeFirst(levels.count - bars) }
                    try? await Task.sleep(for: .milliseconds(still ? 400 : 55))
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Your voice")
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// The wave breathing out while the file is written.
private struct SettlingWave: View {
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { frame in
            let now = frame.date.timeIntervalSinceReferenceDate
            VoiceWave(levels: (0..<40).map { bar in
                let swell = sin(now * 3.2 - Double(bar) * 0.32)
                return Float(max(0, swell) * 0.35)
            })
        }
    }
}

/// It didn't record. Says why in the recorder's own words and offers the one thing to do.
struct RecordFailedView: View {
    var reason: String
    @Environment(MothModel.self) private var model
    @State private var shown = false

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            MothTile(size: 84, open: 0.15).saturation(0.2)
            Text("Not recorded").font(.title2.weight(.bold))
            Text(reason)
                .font(.body)
                .foregroundStyle(Color.quiet)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Spacer()
            GlassEffectContainer {
                HStack(spacing: 12) {
                    Button("Close") { model.recorder.discard() }.buttonStyle(.side)
                    Button("Try again") {
                        model.recorder.discard()
                        model.record()
                    }
                    .buttonStyle(.main)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
        .background { Backdrop() }
        .foregroundStyle(.white)
        .sensoryFeedback(.error, trigger: shown)
        .onAppear { shown = true }
    }
}
