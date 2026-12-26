import AVFoundation
import Observation
import UIKit

/// One video, its clock, and what is worth drawing from it. The editor and the bug page share it.
@MainActor @Observable final class Playback {
    let url: URL
    let player: AVPlayer
    private(set) var time: TimeInterval = 0
    private(set) var duration: TimeInterval
    private(set) var playing = false
    private(set) var size = CGSize(width: 393, height: 852)
    private(set) var frames: [UIImage] = []
    private(set) var wave: [Float] = []
    /// Play stays inside this. Trimming moves it.
    var range: ClosedRange<TimeInterval>

    @ObservationIgnored private var observer: Any?
    @ObservationIgnored private var target: TimeInterval?
    @ObservationIgnored private var seeking = false

    init(url: URL, duration: TimeInterval) {
        self.url = url
        self.duration = duration
        range = 0...max(duration, 0.1)
        player = AVPlayer(url: url)
        player.actionAtItemEnd = .pause
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] now in
            MainActor.assumeIsolated { self?.tick(now.seconds) }
        }
    }

    /// Reads the real length and shape, then the pictures and the voice for the timeline.
    func load(timeline: Bool = true) async {
        let asset = AVURLAsset(url: url)
        if let seconds = try? await asset.load(.duration).seconds, seconds.isFinite, seconds > 0 {
            if range.upperBound >= duration - 0.05 { range = min(range.lowerBound, seconds)...seconds }
            duration = seconds
        }
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let (natural, turn) = try? await track.load(.naturalSize, .preferredTransform) {
            let box = CGRect(origin: .zero, size: natural).applying(turn)
            if box.width > 0, box.height > 0 { size = box.size }
        }
        guard timeline else { return }
        async let levels = VoiceReader.levels(of: url, bars: 56)
        async let pictures = Self.pictures(of: url, duration: duration, count: 9)
        wave = await levels
        frames = await pictures
    }

    func toggle() {
        if playing { pause() } else { play() }
    }

    func play() {
        Sound.loud()
        if time >= range.upperBound - 0.08 || time < range.lowerBound - 0.05 { seek(to: range.lowerBound) }
        playing = true
        player.play()
    }

    func pause() {
        playing = false
        player.pause()
    }

    /// Follows a finger: while one seek runs, only the newest wish is kept.
    func seek(to wish: TimeInterval) {
        let spot = min(max(0, wish), duration)
        time = spot
        target = spot
        if !seeking { chase() }
    }

    func close() {
        pause()
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
        player.replaceCurrentItem(with: nil)
    }

    private func chase() {
        guard let spot = target else { return }
        target = nil
        seeking = true
        // The very last instant has no picture to show.
        let safe = CMTime(seconds: min(spot, max(0, duration - 0.04)), preferredTimescale: 600)
        let slack = CMTime(value: 1, timescale: 60)
        player.seek(to: safe, toleranceBefore: slack, toleranceAfter: slack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.seeking = false
                if self.target != nil { self.chase() }
            }
        }
    }

    private func tick(_ now: TimeInterval) {
        guard playing, !seeking, now.isFinite else { return }
        time = now
        if now >= range.upperBound - 0.02 {
            pause()
            time = range.upperBound
        }
    }

    private nonisolated static func pictures(of url: URL, duration: TimeInterval, count: Int) async -> [UIImage] {
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 160, height: 360)
        maker.requestedTimeToleranceBefore = .positiveInfinity
        maker.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 2)
        var made: [UIImage] = []
        for index in 0..<count {
            let at = CMTime(seconds: duration * (Double(index) + 0.5) / Double(count), preferredTimescale: 600)
            if let shot = try? await maker.image(at: at).image { made.append(UIImage(cgImage: shot)) }
        }
        return made
    }
}

/// Turns the sound of a video into bar heights.
enum VoiceReader {
    nonisolated static func levels(of url: URL, bars: Int) async -> [Float] {
        let quiet = [Float](repeating: 0, count: bars)
        let asset = AVURLAsset(url: url)
        // A video can also carry the recorded app's own sound. The bars are his voice alone.
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio),
              case let voices = await SoundTracks.voices(in: tracks), !voices.isEmpty,
              let length = try? await asset.load(.duration).seconds, length > 0,
              let reader = try? AVAssetReader(asset: asset) else { return quiet }
        let rate = 8000.0
        let output = AVAssetReaderAudioMixOutput(audioTracks: voices, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return quiet }
        reader.add(output)
        guard reader.startReading() else { return quiet }
        var sums = [Float](repeating: 0, count: bars), counts = [Float](repeating: 0, count: bars)
        let perBar = max(1, Int(length * rate) / bars)
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let bytes = CMBlockBufferGetDataLength(block)
            var samples = [Int16](repeating: 0, count: bytes / 2)
            guard CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: samples.count * 2, destination: &samples) == noErr else { continue }
            // Placed by its own time, because a phone call leaves a gap in his voice.
            let at = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
            guard at.isFinite else { continue }
            var seen = max(0, Int(at * rate))
            for sample in samples {
                let bar = min(bars - 1, seen / perBar)
                let value = Float(sample) / 32768
                sums[bar] += value * value
                counts[bar] += 1
                seen += 1
            }
        }
        let loud = zip(sums, counts).map { $1 > 0 ? ($0 / $1).squareRoot() : 0 }
        let top = max(loud.max() ?? 0, 0.02)
        // The root lifts quiet speech, so the shape of a sentence shows and not only its loudest word.
        return loud.map { ($0 / top).squareRoot() < 0.12 ? 0 : ($0 / top).squareRoot() }
    }
}
