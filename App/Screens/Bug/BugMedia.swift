import MothCore
import SwiftUI

/// The top of the bug page: the video, and once it's fixed, a line to drag between the bug and the fix.
/// Everything about "Before, after" is in this file, so another idea can take its place.
struct BugMedia: View {
    var playback: Playback
    var edit: Edit
    /// A real picture of the fixed screen, if Claude took one.
    var after: UIImage?
    /// Where on the picture the bug is.
    var focus: CGFloat
    var events: [Event]
    /// 0 is the page, 1 is the whole screen.
    var wide: CGFloat
    /// 0 is resting, 1 is scrolled away to a small bar.
    var small: CGFloat
    /// Goes up when a line of the page was tapped: show the video, not the fix.
    var look: Int
    var toggleWide: () -> Void

    @State private var line: CGFloat = 0.36
    @State private var held: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var still

    private var comparing: Bool { after != nil && line < 1 }

    var body: some View {
        GeometryReader { space in
            let shape = Crop(video: playback.size, box: space.size, focus: focus, wide: wide)
            ZStack(alignment: .topLeading) {
                MarkedVideo(playback: playback, edit: edit)
                    .frame(width: shape.size.width, height: shape.size.height)
                    .offset(x: shape.origin.x, y: shape.origin.y)
                if let after {
                    fixed(after, shape, space.size)
                    divider(space.size)
                }
            }
            .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
            .background(.black)
            .clipped()
            .contentShape(.rect)
            .onTapGesture { tap() }
            .gesture(SidewaysPan(enabled: comparing && wide < 0.5) { move in slide(move, space.size.width) })
        }
        .overlay(alignment: .top) {
            // Keeps the clock and the back button readable on a white app.
            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 130)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) { controls }
        .onChange(of: look) { move(to: 1) }
        .onChange(of: playback.playing) { _, playing in if playing { move(to: 1) } }
        .sensoryFeedback(.impact(weight: .light), trigger: line == 0 || line == 1) { $1 && !$0 }
        .accessibilityElement(children: .contain)
    }

    // MARK: Parts

    private func fixed(_ picture: UIImage, _ shape: Crop, _ box: CGSize) -> some View {
        Image(uiImage: picture)
            .resizable()
            .scaledToFill()
            .frame(width: shape.size.width, height: shape.size.height)
            .offset(x: shape.origin.x, y: shape.origin.y)
            .frame(width: box.width, height: box.height, alignment: .topLeading)
            .mask(alignment: .trailing) { Rectangle().frame(width: max(0, box.width * (1 - line))) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func divider(_ box: CGSize) -> some View {
        ZStack {
            Rectangle().fill(.white).frame(width: 4)
            Image(systemName: "chevron.left.chevron.right")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 52, height: 52)
                .background(.white, in: .circle)
                .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
                .scaleEffect(held == nil ? 1 : 1.12)
                .opacity(1 - small * 2)
        }
        .frame(width: 60, height: box.height)
        .offset(x: box.width * line - 30)
        // Parked past the edge while the video has the stage.
        .opacity(line >= 1 ? 0 : 1)
        .animation(.snappy(duration: 0.2), value: held == nil)
        .accessibilityElement()
        .accessibilityLabel("Before and after")
        .accessibilityValue(line >= 1 ? "Before" : line <= 0 ? "After" : "Both")
        .accessibilityAdjustableAction { way in move(to: min(1, max(0, line + (way == .increment ? 0.25 : -0.25)))) }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            if comparing {
                chip("Before", symbol: "play.fill") { playback.play() }
                Spacer()
                chip("After", symbol: nil) { move(to: 0) }.opacity(line <= 0 ? 0.55 : 1)
            } else {
                Button { playback.toggle() } label: {
                    Image(systemName: playback.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 18))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .accessibilityLabel(playback.playing ? "Pause" : "Play")
                ScrubBar(playback: playback, events: events)
                if after != nil {
                    chip("After", symbol: nil) {
                        playback.pause()
                        move(to: 0.36)
                    }
                }
                Button(action: toggleWide) {
                    Image(systemName: wide > 0.5 ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .accessibilityLabel(wide > 0.5 ? "Smaller" : "Full screen")
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.bottom, 18 + 24 * wide)
        .padding(.top, 50)
        .background {
            LinearGradient(colors: [.clear, .black.opacity(comparing ? 0.25 : 0.65)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        }
        .opacity(1 - max(0, small * 2 - 0.6))
        .allowsHitTesting(small < 0.6)
    }

    private func chip(_ title: LocalizedStringKey, symbol: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).font(.footnote) }
                Text(title).lineLimit(1).fixedSize()
            }
            .font(.callout.weight(.semibold))
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    // MARK: Moves

    private func tap() { playback.toggle() }

    private func slide(_ pan: SidewaysPan.Move, _ width: CGFloat) {
        switch pan {
        case .moved(let distance):
            if held == nil {
                playback.pause()
                held = min(line, 1)
            }
            line = min(1, max(0, (held ?? line) + distance / max(1, width)))
        case .ended:
            held = nil
            // Near an edge it goes all the way.
            if line < 0.07 { move(to: 0) } else if line > 0.93 { move(to: 1) }
        }
    }

    private func move(to end: CGFloat) {
        guard after != nil else { return }
        withAnimation(still ? .easeOut(duration: 0.12) : .smooth(duration: 0.4)) { line = end }
    }
}

/// Places a video in a box: as wide as the box and around the bug on the page, whole on the full screen.
struct Crop {
    var size: CGSize
    var origin: CGPoint

    init(video: CGSize, box: CGSize, focus: CGFloat, wide: CGFloat) {
        let shape = video.width > 0 && video.height > 0 ? video : CGSize(width: 393, height: 852)
        let filled = CGSize(width: box.width, height: box.width * shape.height / shape.width)
        // A sideways video is lower than the box: then it sits in the middle and nothing is cropped.
        let top = filled.height <= box.height
            ? (box.height - filled.height) / 2
            : min(0, max(box.height * 0.58 - focus * filled.height, box.height - filled.height))
        let fit = VideoFit(video: shape, box: box).rect
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * wide }
        size = CGSize(width: mix(filled.width, fit.width), height: mix(filled.height, fit.height))
        origin = CGPoint(x: mix(0, fit.minX), y: mix(top, fit.minY))
    }
}

/// A drag that only starts sideways, so the page still scrolls up and down from here.
struct SidewaysPan: UIGestureRecognizerRepresentable {
    enum Move { case moved(CGFloat), ended }
    var enabled: Bool
    var act: (Move) -> Void

    final class Judge: NSObject, UIGestureRecognizerDelegate {
        var enabled = true

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard enabled, let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            // The left edge belongs to going back.
            return abs(speed.x) > abs(speed.y) && pan.location(in: pan.view).x > 24
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.enabled = enabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: act(.moved(recognizer.translation(in: recognizer.view).x))
        case .ended, .cancelled, .failed: act(.ended)
        default: break
        }
    }
}
