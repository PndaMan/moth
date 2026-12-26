import AVFoundation
import MothCore
import SwiftUI

/// A bug's picture, as wide as its frame and moved up or down so the bug itself is in view.
struct BugPicture: View {
    @Environment(MothModel.self) private var model
    var bug: Bug
    /// Where in the frame the bug should sit, 0 at the top.
    var place: CGFloat = 0.36
    /// Plays the video in a silent loop while it is on screen.
    var moves = false
    @State private var loop: ClipLoop?
    @State private var visible = false
    @Environment(\.accessibilityReduceMotion) private var still

    private var picture: Still? { Stills.shared[bug] }

    var body: some View {
        GeometryReader { space in
            if let picture {
                let shape = picture.image.size
                let height = space.size.width * shape.height / max(1, shape.width)
                let top = min(0, max(space.size.height * place - picture.focus * height, space.size.height - height))
                ZStack {
                    Image(uiImage: picture.image).resizable()
                    if let loop, loop.ready { PlayerSurface(player: loop.player, fills: true).transition(.opacity) }
                }
                .frame(width: space.size.width, height: height)
                .offset(y: top)
                .transition(.opacity)
            } else {
                Color.white.opacity(0.07)
            }
        }
        .clipped()
        .animation(.easeOut(duration: 0.3), value: picture == nil)
        .animation(.easeOut(duration: 0.3), value: loop?.ready)
        .task(id: bug.localID) { await Stills.shared.find(bug, in: model.store) }
        .onScrollVisibilityChange(threshold: 0.7) { visible = $0 }
        .task(id: visible) {
            guard moves, visible, !still, !ProcessInfo.processInfo.isLowPowerModeEnabled else {
                loop = nil
                return
            }
            guard let (_, video) = try? await model.store.recording(for: bug), !Task.isCancelled else { return }
            let fresh = ClipLoop(video)
            loop = fresh
            await fresh.start()
        }
        .onDisappear { loop = nil }
        .accessibilityHidden(true)
    }
}

/// A silent video that repeats. It never stops the music he is listening to.
@MainActor @Observable final class ClipLoop {
    let player = AVQueuePlayer()
    private(set) var ready = false
    @ObservationIgnored private var looper: AVPlayerLooper?
    @ObservationIgnored private let url: URL

    init(_ url: URL) { self.url = url }

    func start() async {
        Sound.quiet()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        player.play()
        // The picture stays until the video really moves, so nothing flashes.
        while !Task.isCancelled, !ready {
            if player.timeControlStatus == .playing, player.currentTime().seconds > 0.05 { ready = true }
            try? await Task.sleep(for: .milliseconds(60))
        }
    }
}

/// Who owns the speaker.
@MainActor enum Sound {
    static func quiet() { try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers) }
    static func loud() { try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback) }
}
