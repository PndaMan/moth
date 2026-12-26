import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import MothCore
import UIKit

/// Makes the video that gets sent: trimmed, with the lines and hidden parts burned in, small enough to upload.
///
/// It keeps every frame at its own time instead of resampling. A screen that doesn't change has no frames, so it adds
/// one wherever a line has to appear, and one a second so any player can jump around.
enum Exporter {
    static func export(_ source: URL, edit: Edit, to target: URL, progress: @Sendable (Double) -> Void = { _ in }) async throws {
        let asset = AVURLAsset(url: source)
        guard let picture = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        let sounds = try await asset.loadTracks(withMediaType: .audio)
        let kept = edit.kept(of: try await asset.load(.duration).seconds)
        let range = CMTimeRange(start: Composer.time(kept.lowerBound), end: Composer.time(kept.upperBound))
        guard range.duration > .zero else { throw CocoaError(.fileReadCorruptFile) }

        let orientation = orientation(of: try await picture.load(.preferredTransform))
        let natural = try await picture.load(.naturalSize)
        let upright = [.left, .right].contains(orientation) ? CGSize(width: natural.height, height: natural.width) : natural
        let plan = ExportPlan(width: Int(upright.width.rounded()), height: Int(upright.height.rounded()))
        let painter = Painter(edit: edit, plan: plan, orientation: orientation)

        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = range
        let frames = AVAssetReaderTrackOutput(track: picture, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        guard reader.canAdd(frames) else { throw CocoaError(.fileReadUnsupportedScheme) }
        reader.add(frames)
        var mix: AVAssetReaderAudioMixOutput?
        if !sounds.isEmpty {
            let output = AVAssetReaderAudioMixOutput(audioTracks: sounds, audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
            ])
            // The app plays softly under his voice. With no voice there, it keeps its own volume.
            var parameters: [AVAudioMixInputParameters] = []
            let hasVoice = await !SoundTracks.voices(in: sounds).isEmpty
            for track in sounds {
                let volume = AVMutableAudioMixInputParameters(track: track)
                volume.setVolume(await SoundTracks.isVoice(track) || !hasVoice ? 1 : 0.4, at: .zero)
                parameters.append(volume)
            }
            let audioMix = AVMutableAudioMix()
            audioMix.inputParameters = parameters
            output.audioMix = audioMix
            if reader.canAdd(output) {
                reader.add(output)
                mix = output
            }
        }

        try? FileManager.default.removeItem(at: target)
        let writer = try AVAssetWriter(outputURL: target, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: plan.width, AVVideoHeightKey: plan.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: plan.videoBitRate, AVVideoMaxKeyFrameIntervalDurationKey: 2,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ] as [String: Any],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: plan.width, kCVPixelBufferHeightKey as String: plan.height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        writer.add(video)
        let audio = mix.map { _ in
            AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 2, AVSampleRateKey: 48_000,
                AVEncoderBitRateKey: ExportPlan.audioBitRate,
            ])
        }
        if let audio { writer.add(audio) }

        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: range.start)

        var schedule = FrameSchedule(kept: kept, marks: edit.strokes.map(\.from))
        var shown: CVPixelBuffer?
        /// Frames that are due, in order. The last one may wait for a newer picture.
        var due: [(CVPixelBuffer, TimeInterval)] = []
        var pictureDone = false, soundDone = audio == nil

        while !pictureDone || !soundDone {
            try Task.checkCancellation()
            var moved = false
            if !pictureDone, video.isReadyForMoreMediaData {
                moved = true
                if due.isEmpty {
                    if let sample = frames.copyNextSampleBuffer() {
                        if let image = CMSampleBufferGetImageBuffer(sample) {
                            let at = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                            let (repeats, own) = schedule.next(frameAt: at)
                            if let shown { due += repeats.map { (shown, $0) } }
                            if let own { due.append((image, own)) }
                            shown = image
                        }
                    } else {
                        if let shown { due += schedule.rest().map { (shown, $0) } }
                        if due.isEmpty {
                            pictureDone = true
                            video.markAsFinished()
                        }
                    }
                }
                if !due.isEmpty {
                    let (image, at) = due.removeFirst()
                    guard let pool = adaptor.pixelBufferPool, let painted = painter.paint(image, at: at, from: pool),
                          adaptor.append(painted, withPresentationTime: max(Composer.time(at), range.start)) else {
                        reader.cancelReading()
                        writer.cancelWriting()
                        throw writer.error ?? CocoaError(.fileWriteUnknown)
                    }
                    progress(min((at - kept.lowerBound) / (kept.upperBound - kept.lowerBound), 1))
                }
            }
            if !soundDone, let audio, let mix, audio.isReadyForMoreMediaData {
                moved = true
                if let sample = mix.copyNextSampleBuffer() {
                    guard audio.append(sample) else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
                } else {
                    soundDone = true
                    audio.markAsFinished()
                }
            }
            if !moved {
                guard writer.status == .writing else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
                try await Task.sleep(for: .milliseconds(3))
            }
        }
        // Half a video that looks whole would be worse than none.
        guard reader.status != .failed else {
            writer.cancelWriting()
            throw reader.error ?? CocoaError(.fileReadCorruptFile)
        }
        writer.endSession(atSourceTime: range.end)
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        progress(1)
    }

    private static func orientation(of transform: CGAffineTransform) -> CGImagePropertyOrientation {
        switch (transform.a.rounded(), transform.b.rounded()) {
        case (0, 1): .right
        case (0, -1): .left
        case (-1, 0): .down
        default: .up
        }
    }
}

/// When to show which frame. Times are in the source video.
struct FrameSchedule {
    private let end: TimeInterval
    private let start: TimeInterval
    private var marks: [TimeInterval]
    private var last: TimeInterval?
    /// The longest a video goes without a frame.
    static let longest: TimeInterval = 1
    private static let tick: TimeInterval = 1 / 120

    init(kept: ClosedRange<TimeInterval>, marks: [TimeInterval]) {
        start = kept.lowerBound
        end = kept.upperBound
        self.marks = marks.filter { $0 > kept.lowerBound && $0 < kept.upperBound }.sorted()
    }

    /// A new frame arrives. Returns the times at which the one before it has to be repeated first, and the new one's
    /// own time, or nil if it comes too close to the last one or lies past the end.
    mutating func next(frameAt time: TimeInterval) -> (repeats: [TimeInterval], own: TimeInterval?) {
        // The first picture opens the video, even if the screen only sent it a moment later.
        let at = last == nil ? start : max(time, start)
        let repeats = fill(until: min(at, end))
        guard at < end, last.map({ at - $0 >= Self.tick / 2 }) ?? true else { return (repeats, nil) }
        last = at
        marks.removeAll { $0 <= at }
        return (repeats, at)
    }

    /// No more frames: what's left to repeat until the end, with one right at it. A video ends where its last frame
    /// starts, whatever the file is told.
    mutating func rest() -> [TimeInterval] {
        var times = fill(until: end)
        let final = end - 1 / 60
        if let last, final - last > Self.tick {
            times.append(final)
            self.last = final
        }
        return times
    }

    private mutating func fill(until limit: TimeInterval) -> [TimeInterval] {
        guard var at = last else { return [] }
        var times: [TimeInterval] = []
        while true {
            let next = min(marks.first ?? .infinity, at + Self.longest)
            guard next < limit - Self.tick else { break }
            marks.removeAll { $0 <= next }
            if next - at >= Self.tick / 2 { times.append(next) }
            at = next
        }
        last = times.last ?? last
        return times
    }
}

/// Draws one frame: upright, at the right size, with the hidden parts unreadable and the lines on top.
final class Painter {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let plan: ExportPlan
    private let orientation: CGImagePropertyOrientation
    private let hides: [CGRect]
    /// The lines that show from each moment on.
    private let layers: [(from: TimeInterval, image: CIImage)]

    init(edit: Edit, plan: ExportPlan, orientation: CGImagePropertyOrientation = .up) {
        self.plan = plan
        self.orientation = orientation
        // Core Image counts from the bottom.
        hides = edit.hides.compactMap { $0.pixels(width: plan.width, height: plan.height) }
            .map { CGRect(x: $0.x, y: plan.height - $0.y - $0.height, width: $0.width, height: $0.height) }
        let strokes = edit.strokes.filter { !$0.points.isEmpty }.sorted { $0.from < $1.from }
        layers = strokes.indices.compactMap { index in
            Self.draw(strokes[...index], plan: plan).map { (strokes[index].from, $0) }
        }
    }

    func paint(_ buffer: CVPixelBuffer, at time: TimeInterval, from pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var target: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &target) == kCVReturnSuccess, let target else { return nil }
        let frame = CGRect(x: 0, y: 0, width: plan.width, height: plan.height)
        var image = CIImage(cvPixelBuffer: buffer).oriented(orientation)
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        image = image.transformed(by: CGAffineTransform(
            scaleX: frame.width / image.extent.width, y: frame.height / image.extent.height
        ), highQualityDownsample: true)
        for hide in hides { image = Self.hide(hide, in: image) }
        // A frame placed exactly on a line's moment has to show it.
        if let layer = layers.last(where: { $0.from <= time + 0.001 }) { image = layer.image.composited(over: image) }
        let destination = CIRenderDestination(pixelBuffer: target)
        destination.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        // Waits and says whether it worked. In the background iOS takes the graphics chip away, and a blank frame in a
        // sent video would be worse than trying again later.
        do {
            _ = try context.startTask(toRender: image.cropped(to: frame), from: frame, to: destination, at: .zero).waitUntilCompleted()
        } catch { return nil }
        return target
    }

    /// Averages big blocks, then smooths them. A plain blur of text can be undone; a handful of averages can't.
    private static func hide(_ rect: CGRect, in image: CIImage) -> CIImage {
        let block = max(min(rect.width, rect.height) / 2, 48)
        let columns = max(1, (rect.width / block).rounded(.up)), rows = max(1, (rect.height / block).rounded(.up))
        var patch = CIImage.empty()
        for column in 0..<Int(columns) {
            for row in 0..<Int(rows) {
                let cell = CGRect(
                    x: rect.minX + rect.width * CGFloat(column) / columns, y: rect.minY + rect.height * CGFloat(row) / rows,
                    width: rect.width / columns, height: rect.height / rows
                )
                let average = CIFilter.areaAverage()
                average.inputImage = image
                average.extent = cell
                guard let color = average.outputImage else { continue }
                // Overlaps its neighbours a little so no seam shows what's underneath.
                patch = color.clampedToExtent().cropped(to: cell.insetBy(dx: -1, dy: -1)).composited(over: patch)
            }
        }
        // Whatever fails above, the place is covered.
        let base = CIImage(color: .gray).cropped(to: rect)
        let smooth = patch.clampedToExtent().applyingGaussianBlur(sigma: block / 4).cropped(to: rect)
        return smooth.composited(over: base).composited(over: image)
    }

    /// The same red line as in the editor: 8 points on a phone 393 points wide.
    private static func draw(_ strokes: ArraySlice<Stroke>, plan: ExportPlan) -> CIImage? {
        let size = CGSize(width: plan.width, height: plan.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.setStrokeColor(CGColor(srgbRed: 1, green: 0.27, blue: 0.227, alpha: 1))
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(min(size.width, size.height) * 8 / 393)
            for stroke in strokes {
                let points = stroke.points.filter { $0.x.isFinite && $0.y.isFinite }.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
                guard let first = points.first else { continue }
                context.move(to: first)
                // A single tap still leaves a dot.
                if points.count == 1 { context.addLine(to: first) }
                for point in points.dropFirst() { context.addLine(to: point) }
                context.strokePath()
            }
        }
        return picture.cgImage.map { CIImage(cgImage: $0) }
    }
}
