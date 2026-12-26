import AVFoundation
import MothCore
import SwiftUI

/// The bare video, with no controls of its own.
struct PlayerSurface: UIViewRepresentable {
    var player: AVPlayer
    var fills: Bool

    final class Surface: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var video: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.video.player = player
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {
        view.video.videoGravity = fills ? .resizeAspectFill : .resizeAspect
        if view.video.player !== player { view.video.player = player }
    }
}

/// Where a video of one shape lands inside a box of another.
struct VideoFit {
    var fills: Bool
    var rect: CGRect

    init(video: CGSize, box: CGSize) {
        guard video.width > 0, video.height > 0, box.width > 0, box.height > 0 else {
            fills = true
            rect = CGRect(origin: .zero, size: box)
            return
        }
        let wide = box.width / video.width, tall = box.height / video.height
        // An iPhone's own recording is almost exactly the screen's shape: fill it and lose a pixel or two.
        // A sideways one is not, and there nothing may be cut off.
        fills = max(wide, tall) / min(wide, tall) < 1.08
        let scale = fills ? max(wide, tall) : min(wide, tall)
        let size = CGSize(width: video.width * scale, height: video.height * scale)
        rect = CGRect(x: (box.width - size.width) / 2, y: (box.height - size.height) / 2, width: size.width, height: size.height)
    }
}

/// The video with whatever was drawn or hidden on it.
struct MarkedVideo: View {
    var playback: Playback
    var edit: Edit

    var body: some View {
        let time = playback.time
        GeometryReader { space in
            let fit = VideoFit(video: playback.size, box: space.size)
            ZStack(alignment: .topLeading) {
                PlayerSurface(player: playback.player, fills: fit.fills)
                HideLayer(hides: edit.hides, rect: fit.rect)
                StrokeLayer(strokes: edit.strokes, time: time, rect: fit.rect)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Video")
    }
}

struct StrokeLayer: View {
    var strokes: [Stroke]
    var time: TimeInterval
    var rect: CGRect

    var body: some View {
        Canvas { context, _ in
            for stroke in strokes where stroke.from <= time + 0.05 {
                context.stroke(Path(StrokeShape.path(stroke.line, in: rect)), with: .color(.record),
                               style: StrokeStyle(lineWidth: rect.width * StrokeShape.width, lineCap: .round, lineJoin: .round))
            }
        }
        .allowsHitTesting(false)
    }
}

struct HideLayer: View {
    var hides: [Hide]
    var rect: CGRect

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(hides.enumerated()), id: \.offset) { _, hide in
                HiddenBox()
                    .frame(width: hide.box.width * rect.width, height: hide.box.height * rect.height)
                    .offset(x: rect.minX + hide.box.minX * rect.width, y: rect.minY + hide.box.minY * rect.height)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Covers something private. Coarse squares, because a soft blur can still be read.
struct HiddenBox: View {
    var body: some View {
        Canvas { context, size in
            let cell = 14.0
            for row in 0...Int(size.height / cell) {
                for column in 0...Int(size.width / cell) {
                    // A fixed jumble: the same box always looks the same and shows nothing of what is under it.
                    let mix = (row &* 73 &+ column &* 151 &+ row &* column &* 31) % 7
                    context.fill(Path(CGRect(x: Double(column) * cell, y: Double(row) * cell, width: cell + 0.5, height: cell + 0.5)),
                                 with: .color(Color(white: 0.42 + Double(mix) * 0.045)))
                }
            }
        }
        .clipShape(.rect(cornerRadius: 8, style: .continuous))
    }
}
