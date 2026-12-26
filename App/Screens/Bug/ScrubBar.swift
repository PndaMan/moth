import MothCore
import SwiftUI

/// The video's clock as a thin line. Red marks show where something failed.
struct ScrubBar: View {
    var playback: Playback
    var events: [Event]
    @State private var held = false

    var body: some View {
        GeometryReader { space in
            let width = space.size.width, middle = space.size.height / 2
            ZStack(alignment: .topLeading) {
                Capsule().fill(.white.opacity(0.22)).frame(height: line).offset(y: middle - line / 2)
                Capsule().fill(.white).frame(width: max(line, x(playback.time, width)), height: line).offset(y: middle - line / 2)
                ForEach(events.filter(\.isFailure)) { event in
                    Capsule().fill(Color.trouble).frame(width: 4, height: 14).offset(x: x(event.at, width) - 2, y: middle - 7)
                }
                Circle().fill(.white)
                    .frame(width: held ? 20 : 12, height: held ? 20 : 12)
                    .frame(width: 24, height: 24)
                    .offset(x: x(playback.time, width) - 12, y: middle - 12)
            }
            .contentShape(.rect)
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { touch in
                        if !held { playback.pause() }
                        held = true
                        playback.seek(to: playback.duration * Double(min(1, max(0, touch.location.x / max(1, width)))))
                    }
                    .onEnded { _ in held = false }
            )
        }
        .frame(height: 32)
        .animation(.snappy(duration: 0.2), value: held)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue(playback.time.spoken)
        .accessibilityAdjustableAction { way in playback.seek(to: playback.time + (way == .increment ? 1 : -1)) }
    }

    private var line: CGFloat { held ? 6 : 4 }
    private func x(_ time: TimeInterval, _ width: CGFloat) -> CGFloat {
        playback.duration > 0 ? width * CGFloat(min(1, time / playback.duration)) : 0
    }
}
