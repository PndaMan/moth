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
    private var picture, sound: AVAssetWriterInput?
    private var voiceWriter: AVAssetWriter?
    private var voice: AVAssetWriterInput?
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
            guard !closed, let sound, let firstFrame, CMSampleBufferDataIsReady(buffer),
                  CMSampleBufferGetPresentationTimeStamp(buffer) + shift >= firstFrame,
                  sound.isReadyForMoreMediaData, let moved = moved(buffer) else { return }
            sound.append(moved)
        }
    }

    /// His voice, if the microphone in Apple's sheet is on. A spare for when Moth's own can't hear him.
    func add(voice buffer: CMSampleBuffer) {
        lock.withLock {
            guard !closed, CMSampleBufferDataIsReady(buffer) else { return }
            let time = CMSampleBufferGetPresentationTimeStamp(buffer) + shift
            if voiceWriter == nil {
                try? FileManager.default.removeItem(at: folder.broadcastVoice)
                guard let writer = try? AVAssetWriter(outputURL: folder.broadcastVoice, fileType: .m4a) else { return }
                let input = AVAssetWriterInput(mediaType: .audio, outputSettings: Self.audio(channels: 1, rate: 44_100, bits: 96_000))
                input.expectsMediaDataInRealTime = true
                guard writer.canAdd(input) else { return }
                writer.add(input)
                guard writer.startWriting() else { return }
                writer.startSession(atSourceTime: time)
                notes.voice = .init(start: time.seconds, duration: 0)
                (voiceWriter, voice) = (writer, input)
            }
            guard let voice, voice.isReadyForMoreMediaData, let moved = moved(buffer), voice.append(moved) else { return }
            let end = time + CMSampleBufferGetDuration(buffer)
            if let start = notes.voice?.start { notes.voice?.duration = end.seconds - start }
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
                sound?.markAsFinished()
                film.endSession(atSourceTime: end)
            }
            if let firstFrame { notes.duration = (end - firstFrame).seconds }
            voice?.markAsFinished()
            return [film, voiceWriter].compactMap { $0 }.filter { $0.status == .writing }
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
        let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: Self.audio(channels: 2, rate: 44_100, bits: 128_000))
        sound.expectsMediaDataInRealTime = true
        guard film.canAdd(picture) else { throw CocoaError(.fileWriteUnknown) }
        film.add(picture)
        if film.canAdd(sound) { film.add(sound) }
        guard film.startWriting() else { throw film.error ?? CocoaError(.fileWriteUnknown) }
        film.startSession(atSourceTime: time)
        (self.film, self.picture, self.sound) = (film, picture, sound)
        notes.start = time.seconds
        notes.write(folder)
        let place = folder.pulse
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now(), repeating: 1)
        timer.setEventHandler { try? Data([1]).write(to: place) }
        timer.resume()
        pulse = timer
    }

    private static func audio(channels: Int, rate: Double, bits: Int) -> [String: Any] {
        [AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: channels, AVSampleRateKey: rate, AVEncoderBitRateKey: bits]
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
