import SwiftUI

/// Play, and the whole recording as a strip: its pictures, his voice over them, and the two yellow handles.
struct TimelineBar: View {
    var editor: EditorModel
    @State private var grip: Grip?
    @State private var bumped = 0

    private enum Grip { case start, end, head }
    private static let height: CGFloat = 52
    private static let handle: CGFloat = 14

    private var playback: Playback { editor.playback }
    private var trimming: Bool { editor.tool == .trim }

    var body: some View {
        HStack(spacing: 4) {
            Button { playback.toggle() } label: {
                Image(systemName: playback.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 21))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 48, height: Self.height)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playback.playing ? "Pause" : "Play")

            GeometryReader { space in
                strip(space.size.width)
            }
            .frame(height: Self.height)
            .padding(.horizontal, Self.handle)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .glassEffect(.regular.tint(.black.opacity(0.3)), in: .rect(cornerRadius: 24))
        .sensoryFeedback(.impact(flexibility: .rigid), trigger: bumped)
    }

    private func strip(_ width: CGFloat) -> some View {
        let start = x(playback.range.lowerBound, width), end = x(playback.range.upperBound, width)
        return ZStack(alignment: .topLeading) {
            pictures(width)
            VoiceWave(levels: playback.wave, color: .white)
                .padding(.vertical, 9)
                .frame(width: width, height: Self.height)
            // What will be cut goes dark.
            Rectangle().fill(.black.opacity(0.72)).frame(width: max(0, start), height: Self.height)
            Rectangle().fill(.black.opacity(0.72)).frame(width: max(0, width - end), height: Self.height).offset(x: end)
            marks(width)
        }
        .clipShape(.rect(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .topLeading) {
            if trimming {
                TrimFrame(handle: Self.handle, start: grip == .start, end: grip == .end)
                    .frame(width: max(0, end - start) + Self.handle * 2, height: Self.height + 8)
                    .offset(x: start - Self.handle, y: -4)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .topLeading) { head(width) }
        .overlay(alignment: .topLeading) {
            if let grip { bubble(grip, width) }
        }
        .contentShape(Rectangle().inset(by: -Self.handle))
        .gesture(drag(width))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timeline")
        .accessibilityValue(playback.time.spoken)
        .accessibilityAdjustableAction { way in playback.seek(to: playback.time + (way == .increment ? 1 : -1)) }
        .accessibilityActions {
            Button("Start here") { step { editor.moveStart(to: playback.time) } }
            Button("End here") { step { editor.moveEnd(to: playback.time) } }
        }
    }

    private func pictures(_ width: CGFloat) -> some View {
        HStack(spacing: 0) {
            if playback.frames.isEmpty {
                Color.white.opacity(0.12)
            } else {
                ForEach(Array(playback.frames.enumerated()), id: \.offset) { _, frame in
                    Image(uiImage: frame)
                        .resizable()
                        .scaledToFill()
                        .frame(width: width / CGFloat(playback.frames.count), height: Self.height)
                        .clipped()
                }
            }
        }
        .frame(width: width, height: Self.height)
        .overlay(.black.opacity(0.42))
        .animation(.easeOut, value: playback.frames.count)
    }

    /// A small red mark where each line was drawn, so a drawing can be found again.
    private func marks(_ width: CGFloat) -> some View {
        ForEach(Array(editor.edit.strokes.enumerated()), id: \.offset) { _, stroke in
            Capsule().fill(Color.record)
                .frame(width: 4, height: 8)
                .offset(x: x(stroke.from, width) - 2, y: Self.height - 10)
        }
    }

    private func head(_ width: CGFloat) -> some View {
        Capsule().fill(.white)
            .frame(width: 3, height: Self.height + 8)
            .shadow(color: .black.opacity(0.5), radius: 2)
            .offset(x: x(playback.time, width) - 1.5, y: -4)
            .opacity(grip == .start || grip == .end ? 0 : 1)
    }

    private func bubble(_ grip: Grip, _ width: CGFloat) -> some View {
        let time = switch grip {
        case .start: playback.range.lowerBound
        case .end: playback.range.upperBound
        case .head: playback.time
        }
        return Text(verbatim: time.clock)
            .font(.subheadline.weight(.bold).monospacedDigit())
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(.black.opacity(0.8), in: .capsule)
            .fixedSize()
            .frame(width: 80)
            .offset(x: min(max(x(time, width), 24), width - 24) - 40, y: -50)
            .transition(.opacity)
    }

    private func drag(_ width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { touch in
                if grip == nil { grab(at: touch.startLocation.x, width) }
                let time = playback.duration * Double(min(1, max(0, touch.location.x / max(1, width))))
                let before = playback.range
                switch grip {
                case .start: editor.moveStart(to: time)
                case .end: editor.moveEnd(to: time)
                default: playback.seek(to: time)
                }
                // One bump when a handle can go no further.
                let after = playback.range
                if after != before, after.upperBound - after.lowerBound <= EditorModel.shortest + 0.001 { bumped += 1 }
            }
            .onEnded { _ in
                if grip != .head { editor.endStep() }
                withAnimation(.easeOut(duration: 0.15)) { grip = nil }
            }
    }

    private func grab(at spot: CGFloat, _ width: CGFloat) {
        playback.pause()
        let start = x(playback.range.lowerBound, width) - Self.handle / 2, end = x(playback.range.upperBound, width) + Self.handle / 2
        let toStart = abs(spot - start), toEnd = abs(spot - end)
        if trimming, min(toStart, toEnd) < 26 {
            grip = toStart <= toEnd ? .start : .end
            editor.beginStep()
            bumped += 1
        } else {
            grip = .head
        }
    }

    private func step(_ change: () -> Void) {
        editor.beginStep()
        change()
        editor.endStep()
    }

    private func x(_ time: TimeInterval, _ width: CGFloat) -> CGFloat {
        playback.duration > 0 ? width * CGFloat(time / playback.duration) : 0
    }
}

/// The yellow frame. Its thick sides are the handles.
private struct TrimFrame: View {
    var handle: CGFloat
    var start: Bool
    var end: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color.trimYellow)
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .padding(.horizontal, handle)
                        .padding(.vertical, 4)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
            HStack {
                grab(start)
                Spacer(minLength: 0)
                grab(end)
            }
        }
        .allowsHitTesting(false)
    }

    private func grab(_ held: Bool) -> some View {
        Capsule().fill(.black.opacity(0.7))
            .frame(width: 3, height: held ? 24 : 16)
            .frame(width: handle)
            .animation(.snappy, value: held)
    }
}
