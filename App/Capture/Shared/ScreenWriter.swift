import AVFoundation
import ImageIO

/// Writes the frames and sounds of a screen broadcast to disk as they come.
///
/// Built for the broadcast extension, which gets about 50 MB of memory and can be stopped at any moment: it holds on
/// to no frame, and the film is written in fragments so what's on disk is always playable.
final class ScreenWriter: @unchecked Sendable {
    // Buffers come from ReplayKit's queue and a stop can come from any other, so everything below waits for this lock.
    private let lock = NSLock()
    private let folder: SessionFolder
    private var notes = ScreenNotes()
    private var film: AVAssetWriter?
    private var picture: AVAssetWriterInput?
    // Sound goes into files of its own. In the film it would hold back every fragment until some sound arrives, and a
    // film without one finished fragment can't be read at all.
    private var sound, voice: SoundFile?
    /// Added to a buffer's time to land on the host clock. Zero unless ReplayKit counts from somewhere else.
    private var shift = CMTime.zero
    private var firstFrame, lastFrame: CMTime?
    private var closed = false
    private var pulse: DispatchSourceTimer?

    init(folder: SessionFolder) {
        self.folder = folder
    }

    deinit { pulse?.cancel() }

    private static var now: CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }

    /// Returns true for the first frame.
    @discardableResult
    func add(picture buffer: CMSampleBuffer, orientation: CGImagePropertyOrientation = .up) throws -> Bool {
        try lock.withLock {
            guard !closed, CMSampleBufferDataIsReady(buffer), let image = CMSampleBufferGetImageBuffer(buffer) else { return false }
            let isFirst = film == nil
            if isFirst {
                let raw = CMSampleBufferGetPresentationTimeStamp(buffer)
                let now = Self.now
                if abs((now - raw).seconds) > 5 { shift = now - raw }
                try open(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image), orientation: orientation, at: raw + shift)
            }
            let time = CMSampleBufferGetPresentationTimeStamp(buffer) + shift
            guard let film, let picture else { return false }
            if film.status == .failed { throw film.error ?? CocoaError(.fileWriteUnknown) }
            if let lastFrame, time <= lastFrame { return false }
            guard picture.isReadyForMoreMediaData, let moved = moved(buffer), picture.append(moved) else { return false }
            if firstFrame == nil { firstFrame = time }
            lastFrame = time
            return isFirst
        }
    }

    /// What the recorded app plays.
    func add(sound buffer: CMSampleBuffer) {
        lock.withLock {
            guard !closed, let firstFrame, CMSampleBufferDataIsReady(buffer), let moved = moved(buffer),
                  CMSampleBufferGetPresentationTimeStamp(moved) >= firstFrame else { return }
            if sound == nil { sound = SoundFile(folder.sound, channels: 2, bits: 128_000) }
            guard sound?.add(moved) == true else { return }
            let isFirst = notes.sound == nil
            notes.sound = sound?.span
            // On disk at once, for when nobody gets to close this.
            if isFirst { notes.write(folder) }
        }
    }

    /// His voice, if the microphone in Apple's sheet is on. A spare for when Moth's own can't hear him.
    func add(voice buffer: CMSampleBuffer) {
        lock.withLock {
            guard !closed, CMSampleBufferDataIsReady(buffer), let moved = moved(buffer) else { return }
            if voice == nil { voice = SoundFile(folder.broadcastVoice, channels: 1, bits: 96_000) }
            if voice?.add(moved) == true { notes.voice = voice?.span }
        }
    }

    func saw(app: String) {
        lock.withLock {
            guard notes.apps.last?.app != app, notes.apps.count < 200 else { return }
            notes.apps.append(.init(app: app, at: Self.now.seconds))
            notes.write(folder)
        }
    }

    /// Closes the files and leaves the notes that say so. Safe to call twice; the second call waits for nothing.
    func finish(problem: String? = nil) async {
        let writers: [AVAssetWriter]? = lock.withLock {
            guard !closed else { return nil }
            closed = true
            // The screen may not have changed for a while, but he may still have been talking about it.
            let end = max(Self.now, lastFrame ?? .zero)
            if let film, film.status == .writing, firstFrame != nil {
                picture?.markAsFinished()
                film.endSession(atSourceTime: end)
            }
            if let firstFrame { notes.duration = (end - firstFrame).seconds }
            return ([film] + [sound, voice].map { $0?.close() }).compactMap { $0 }.filter { $0.status == .writing }
        }
        guard let writers else { return }
        for writer in writers { await writer.finishWriting() }
        lock.withLock { pulse?.cancel() }
        lock.withLock {
            notes.finished = true
            notes.problem = problem ?? film.flatMap { $0.status == .failed ? "The recording stopped early." : nil }
                ?? (firstFrame == nil ? "iPhone sent no picture of the screen." : nil)
            notes.write(folder)
        }
    }

    // MARK: Opening

    private func open(width: Int, height: Int, orientation: CGImagePropertyOrientation, at time: CMTime) throws {
        try? FileManager.default.removeItem(at: folder.screen)
        let film = try AVAssetWriter(outputURL: folder.screen, fileType: .mov)
        film.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
        let picture = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width / 2 * 2,
            AVVideoHeightKey: height / 2 * 2,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 10_000_000,
                AVVideoExpectedSourceFrameRateKey: 60,
                // One full frame a second, so scrubbing in the editor is quick.
                AVVideoMaxKeyFrameIntervalDurationKey: 1,
                AVVideoAllowFrameReorderingKey: false,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ] as [String: Any],
        ])
        picture.expectsMediaDataInRealTime = true
        picture.transform = Self.transform(orientation, width: CGFloat(width), height: CGFloat(height))
        guard film.canAdd(picture) else { throw CocoaError(.fileWriteUnknown) }
        film.add(picture)
        guard film.startWriting() else { throw film.error ?? CocoaError(.fileWriteUnknown) }
        film.startSession(atSourceTime: time)
        (self.film, self.picture) = (film, picture)
        notes.start = time.seconds
        notes.write(folder)
        let place = folder.pulse
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now(), repeating: 1)
        timer.setEventHandler { try? Data([1]).write(to: place) }
        timer.resume()
        pulse = timer
    }

    /// How to turn a frame so it's upright. ReplayKit sends a phone held sideways as an upright one plus a note.
    static func transform(_ orientation: CGImagePropertyOrientation, width: CGFloat, height: CGFloat) -> CGAffineTransform {
        switch orientation {
        case .down, .downMirrored: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: width, ty: height)
        case .left, .leftMirrored: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: width)
        case .right, .rightMirrored: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: height, ty: 0)
        default: .identity
        }
    }

    private func moved(_ buffer: CMSampleBuffer) -> CMSampleBuffer? {
        guard shift != .zero else { return buffer }
        var count: CMItemCount = 0
        CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        var timing = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
        CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: count, arrayToFill: &timing, entriesNeededOut: nil)
        for index in timing.indices { timing[index].presentationTimeStamp = timing[index].presentationTimeStamp + shift }
        var copy: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(
            allocator: nil, sampleBuffer: buffer, sampleTimingEntryCount: count, sampleTimingArray: &timing, sampleBufferOut: &copy
        )
        return copy
    }
}

/// One sound file, written in fragments as well. It opens with the first sound, so it needs no silence before it.
private final class SoundFile {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    /// Where it lies on the host clock.
    private(set) var span: ScreenNotes.Span?

    init?(_ url: URL, channels: Int, bits: Int) {
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .m4a) else { return nil }
        writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
        input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: channels, AVSampleRateKey: 44_100, AVEncoderBitRateKey: bits,
        ])
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        guard writer.startWriting() else { return nil }
        self.writer = writer
    }

    func add(_ buffer: CMSampleBuffer) -> Bool {
        guard writer.status == .writing else { return false }
        let time = CMSampleBufferGetPresentationTimeStamp(buffer)
        if span == nil {
            writer.startSession(atSourceTime: time)
            span = .init(start: time.seconds, duration: 0)
        }
        guard input.isReadyForMoreMediaData, input.append(buffer) else { return false }
        if let start = span?.start { span?.duration = (time + CMSampleBufferGetDuration(buffer)).seconds - start }
        return true
    }

    func close() -> AVAssetWriter? {
        // AVFoundation raises an exception for anything asked of a writer that has failed.
        guard writer.status == .writing else { return nil }
        guard span != nil else {
            writer.cancelWriting()
            return nil
        }
        input.markAsFinished()
        return writer
    }
}
