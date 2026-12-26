import AVFoundation
import CoreImage
import MothCore
import UIKit

/// Which sound track is his voice and which is the recorded app. The language tag is the one mark that stays on a
/// track through every file: `zxx` means "no language".
enum SoundTracks {
    static let app = "zxx"
    static let voice = "en"

    static func voices(in tracks: [AVAssetTrack]) async -> [AVAssetTrack] {
        var found: [AVAssetTrack] = []
        for track in tracks where await isVoice(track) { found.append(track) }
        return found
    }

    static func voice(in tracks: [AVAssetTrack]) async -> AVAssetTrack? { await voices(in: tracks).first }

    static func isVoice(_ track: AVAssetTrack) async -> Bool {
        let tag = (try? await track.load(.extendedLanguageTag)) ?? nil
        let code = (try? await track.load(.languageCode)) ?? nil
        return tag != app && code != app
    }
}

/// Joins the film and the voice into one local video, without encoding anything again.
enum Composer {
    static func join(folder: SessionFolder, notes: ScreenNotes, line: Timeline, to target: URL) async throws {
        let film = AVURLAsset(url: try await hasPicture(folder.screen) ? folder.screen : folder.still)
        guard let picture = try await film.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        let composition = AVMutableComposition()
        guard let out = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw CocoaError(.featureUnsupported)
        }
        out.preferredTransform = try await picture.load(.preferredTransform)
        let range = try await picture.load(.timeRange)
        let wanted = time(line.duration - line.held)
        let length = min(range.duration, wanted)
        let held = time(line.held)
        let frame = CMTime(value: 1, timescale: 60)
        try out.insertTimeRange(CMTimeRange(start: range.start, duration: length), of: picture, at: .zero)
        // The film ends with the last change on the screen. If he went on talking over it, it stays up until he stopped.
        let missing = wanted - length
        if missing > frame, length > frame {
            try out.insertTimeRange(CMTimeRange(start: range.start + length - frame, duration: frame), of: picture, at: length)
            out.scaleTimeRange(CMTimeRange(start: length, duration: frame), toDuration: missing)
        }
        if held > .zero {
            // The first frame, for as long as he talked before the screen was on.
            try out.insertTimeRange(CMTimeRange(start: range.start, duration: frame), of: picture, at: .zero)
            out.scaleTimeRange(CMTimeRange(start: .zero, duration: frame), toDuration: held)
        }

        // After a phone call his voice goes on in another piece. Pieces of one format share a track, so a player and
        // the waveform see one voice.
        var tracks: [String: AVMutableCompositionTrack] = [:]
        var assets: [String: AVURLAsset] = [:]
        for insert in line.voice {
            let asset = assets[insert.file] ?? AVURLAsset(url: folder.url.appending(path: insert.file))
            assets[insert.file] = asset
            // A piece that can't be read costs its own seconds, not the recording.
            guard let track = try? await asset.loadTracks(withMediaType: .audio).first, let whole = try? await track.load(.timeRange),
                  let format = try? await track.load(.formatDescriptions).first?.audioStreamBasicDescription else { continue }
            let kind = "\(format.mFormatID) \(format.mSampleRate) \(format.mChannelsPerFrame)"
            guard let voice = tracks[kind] ?? composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            tracks[kind] = voice
            voice.languageCode = "eng"
            voice.extendedLanguageTag = SoundTracks.voice
            let wanted = CMTimeRange(start: whole.start + time(insert.from), duration: time(insert.duration)).intersection(whole)
            // Inserting pushes what's behind it further back; the pieces come in order, so there's nothing behind.
            try? voice.insertTimeRange(wanted, of: track, at: time(insert.at))
        }
        let inside = try await film.loadTracks(withMediaType: .audio).first, own = AVURLAsset(url: folder.sound)
        let beside = notes.sound == nil ? nil : try? await own.loadTracks(withMediaType: .audio).first
        if let sound = inside ?? beside {
            let whole = try await sound.load(.timeRange)
            // Where the film's first picture lies in this sound.
            let zero = inside == nil ? CMTime(seconds: notes.start - (notes.sound?.start ?? notes.start), preferredTimescale: 48_000) : range.start
            let part = whole.intersection(CMTimeRange(start: zero, duration: wanted))
            if part.duration.seconds > 0.05,
               let app = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                app.languageCode = SoundTracks.app
                app.extendedLanguageTag = SoundTracks.app
                try? app.insertTimeRange(part, of: sound, at: held + (part.start - zero))
            }
        }
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw CocoaError(.featureUnsupported)
        }
        try? FileManager.default.removeItem(at: target)
        try await session.export(to: target, as: .mov)
    }

    /// Whether there's a picture in the film at all. Throws if that can't be told right now, for instance because Moth
    /// just left the front: then it's worth another try later.
    static func hasPicture(_ film: URL) async throws -> Bool {
        guard FileManager.default.fileExists(atPath: film.path()) else { return false }
        do {
            guard let track = try await AVURLAsset(url: film).loadTracks(withMediaType: .video).first else { return false }
            return try await track.load(.timeRange).duration.seconds > 0
        } catch let error as AVError where [.fileFormatNotRecognized, .fileFailedToParse, .failedToParse].contains(error.code) { return false }
    }

    /// Stands in for a film that got lost, so his voice still becomes a bug.
    static func still(in folder: SessionFolder) async throws {
        let size = CGSize(width: 590, height: 1278)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.07, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let text = NSAttributedString(string: "No picture", attributes: [
                .font: UIFont.systemFont(ofSize: 40, weight: .semibold), .foregroundColor: UIColor(white: 0.6, alpha: 1),
            ])
            text.draw(at: CGPoint(x: (size.width - text.size().width) / 2, y: size.height * 0.45))
        }
        try? FileManager.default.removeItem(at: folder.still)
        let writer = try AVAssetWriter(outputURL: folder.still, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        var buffer: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
              let buffer, let picture = image.cgImage else { throw CocoaError(.fileWriteUnknown) }
        CIContext().render(CIImage(cgImage: picture), to: buffer)
        // Two frames, because the second gives the first its length.
        for frame in 0..<2 {
            while !input.isReadyForMoreMediaData, writer.status == .writing { try await Task.sleep(for: .milliseconds(5)) }
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10)) else {
                throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    /// Fine enough for both 44.1 and 48 kHz sound.
    static func time(_ seconds: TimeInterval) -> CMTime { CMTime(seconds: max(seconds, 0), preferredTimescale: 48_000) }
}
