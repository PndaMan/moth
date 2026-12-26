import AVFoundation
import MothCore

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
        let film = AVURLAsset(url: folder.screen)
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
        if let sound = try await film.loadTracks(withMediaType: .audio).first {
            let whole = try await sound.load(.timeRange)
            let part = whole.intersection(CMTimeRange(start: range.start, duration: length))
            if part.duration.seconds > 0.05,
               let app = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                app.languageCode = SoundTracks.app
                app.extendedLanguageTag = SoundTracks.app
                try? app.insertTimeRange(part, of: sound, at: held + (part.start - range.start))
            }
        }
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw CocoaError(.featureUnsupported)
        }
        try? FileManager.default.removeItem(at: target)
        try await session.export(to: target, as: .mov)
    }

    /// Fine enough for both 44.1 and 48 kHz sound.
    static func time(_ seconds: TimeInterval) -> CMTime { CMTime(seconds: max(seconds, 0), preferredTimescale: 48_000) }
}
