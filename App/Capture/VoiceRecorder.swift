import AVFoundation
import MothCore
import UIKit

/// Records his voice from the first tap, and keeps doing it while he's in the other app.
///
/// Another app or a call can take the microphone away for a while. Then this starts a new file as soon as it's back;
/// every file knows when it started on the host clock, so the pieces can be laid under the video later.
@MainActor final class VoiceRecorder {
    private let folder: URL
    private let onLevel: @MainActor (Float) -> Void
    private var engine: AVAudioEngine?
    private var writer: PieceWriter?
    private var watching: [Task<Void, Never>] = []
    private var isOn = false

    /// False while a call or another app has the microphone.
    var isHearing: Bool { engine?.isRunning == true }

    init(folder: URL, onLevel: @escaping @MainActor (Float) -> Void) {
        self.folder = folder
        self.onLevel = onLevel
    }

    static func allowed() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: true
        case .denied: false
        default: await AVAudioApplication.requestRecordPermission()
        }
    }

    func start() throws {
        guard !isOn else { return }
        isOn = true
        watch()
        do { try begin() } catch {
            stop()
            throw error
        }
    }

    func stop() {
        isOn = false
        for task in watching { task.cancel() }
        watching = []
        end()
        onLevel(0)
        // Tells a music app it may play on.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Every piece in this folder, also after the app was closed in the middle.
    nonisolated static func pieces(in folder: URL) -> [VoicePiece] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url -> VoicePiece? in
            // The name holds the start, so nothing else has to survive a crash.
            guard url.pathExtension == "caf", url.lastPathComponent.hasPrefix("voice-"),
                  let start = TimeInterval(url.deletingPathExtension().lastPathComponent.dropFirst("voice-".count)),
                  let file = try? AVAudioFile(forReading: url), file.length > 0 else { return nil }
            let duration = Double(file.length) / file.processingFormat.sampleRate
            return VoicePiece(file: url.lastPathComponent, start: start, duration: duration, source: .app)
        }
        .sorted { $0.start < $1.start }
    }

    // MARK: One piece

    private func begin(mixing: Bool = true) throws {
        let session = AVAudioSession.sharedInstance()
        // Mixing means Moth never silences the app he's showing, and that app's sound doesn't cut Moth off.
        // Headphones stay in music quality: no hands-free profile, so the phone's own microphone is used.
        try session.setCategory(.playAndRecord, mode: .default, options: mixing ? [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP] : [.defaultToSpeaker, .allowBluetoothA2DP])
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)

        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
        let onLevel = onLevel
        let writer = PieceWriter(folder: folder) { level in Task { @MainActor in onLevel(level) } }
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: format, block: writer.tap())
        engine.prepare()
        try engine.start()
        self.engine = engine
        self.writer = writer
    }

    private func end() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        writer?.close()
        writer = nil
    }

    /// Tries until the microphone is back or he's done.
    private func resume() async {
        end()
        while isOn, engine == nil, !Task.isCancelled {
            do { try begin() } catch {
                end()
                // From behind another app iOS may refuse a microphone that's shared. His voice matters more than the
                // other app's sound, so then Moth asks for it alone.
                if UIApplication.shared.applicationState != .active, (try? begin(mixing: false)) != nil { return }
                end()
                try? await Task.sleep(for: .milliseconds(700))
            }
        }
    }

    private func watch() {
        let center = NotificationCenter.default
        watching = [
            Task { [weak self] in
                for await note in center.notifications(named: AVAudioSession.interruptionNotification).map({ $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt }) {
                    // Closing at the start keeps the piece's length honest; the loop takes the microphone back.
                    if note == AVAudioSession.InterruptionType.began.rawValue { self?.end() }
                    // Often it's back before iOS says so. Then starting again would only cut a hole.
                    if self?.engine?.isRunning != true { await self?.resume() }
                }
            },
            Task { [weak self] in
                for await _ in center.notifications(named: .AVAudioEngineConfigurationChange).map({ _ in () }) {
                    guard let self, let engine = self.engine, !engine.isRunning else { continue }
                    await self.resume()
                }
            },
            Task { [weak self] in
                for await _ in center.notifications(named: AVAudioSession.mediaServicesWereResetNotification).map({ _ in () }) {
                    await self?.resume()
                }
            },
        ]
    }
}

/// Writes one piece from the audio thread.
final class PieceWriter: @unchecked Sendable {
    // Only the audio thread writes; `close` can come from the main thread, hence the lock.
    private let lock = NSLock()
    private let folder: URL
    private let onLevel: @Sendable (Float) -> Void
    private var file: AVAudioFile?
    /// The host time at which the next buffer should begin.
    private var expected: TimeInterval = 0
    private var closed = false

    init(folder: URL, onLevel: @escaping @Sendable (Float) -> Void) {
        self.folder = folder
        self.onLevel = onLevel
    }

    /// Made here and not where the recorder lives: a closure made on the main actor would trap on the audio thread.
    func tap() -> AVAudioNodeTapBlock {
        { [self] buffer, time in write(buffer, time) }
    }

    func close() {
        lock.withLock {
            closed = true
            file = nil
        }
    }

    func write(_ buffer: AVAudioPCMBuffer, _ time: AVAudioTime) {
        lock.withLock {
            guard !closed, buffer.frameLength > 0 else { return }
            let start = time.isHostTimeValid ? AVAudioTime.seconds(forHostTime: time.hostTime) : CMClockGetTime(CMClockGetHostTimeClock()).seconds
            // iOS can swallow sound without a word. A new piece puts what follows back in its place.
            if file != nil, abs(start - expected) > 0.12 { file = nil }
            expected = start + Double(buffer.frameLength) / buffer.format.sampleRate
            if file == nil {
                let url = folder.appending(path: "voice-\(String(format: "%.4f", start)).caf")
                // Uncompressed: what's on disk can be read even if the app dies in the middle.
                file = try? AVAudioFile(forWriting: url, settings: [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: buffer.format.sampleRate,
                    AVNumberOfChannelsKey: buffer.format.channelCount, AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
                ], commonFormat: buffer.format.commonFormat, interleaved: buffer.format.isInterleaved)
            }
            try? file?.write(from: buffer)
        }
        onLevel(Loudness.level(of: buffer))
    }
}

/// How loud a stretch of sound is to a listener, 0...1.
enum Loudness {
    static func level(of buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) { sum += samples[index] * samples[index] }
        return level(power: sum / Float(buffer.frameLength))
    }

    /// A quiet room is 0, a voice close to the phone about 0.8.
    static func level(power: Float) -> Float {
        let decibels = 10 * log10(max(power, 1e-9))
        return min(max((decibels + 52) / 42, 0), 1)
    }

    /// When someone starts to speak in a file, or nil if nobody does. Three loud moments in a row, so a tap on the phone
    /// doesn't count.
    static func firstSound(in url: URL) async -> TimeInterval? {
        guard let length = try? await AVURLAsset(url: url).load(.duration).seconds, length > 0.2, length.isFinite else { return nil }
        let step = 0.05, levels = await bars(in: url, count: Int(length / step))
        return levels.indices.dropLast(2).first { levels[$0] > 0.35 && levels[$0 + 1] > 0.35 && levels[$0 + 2] > 0.35 }.map { Double($0) * step }
    }

    /// Bars for a waveform: the loudest moment in each of `count` equal parts of an audio or video file.
    static func bars(in url: URL, count: Int) async -> [Float] {
        let asset = AVURLAsset(url: url)
        guard count > 0, let tracks = try? await asset.loadTracks(withMediaType: .audio),
              case let voices = await SoundTracks.voices(in: tracks), !voices.isEmpty,
              let duration = try? await asset.load(.duration).seconds, duration > 0,
              let reader = try? AVAssetReader(asset: asset) else { return [Float](repeating: 0, count: max(count, 0)) }
        let output = AVAssetReaderAudioMixOutput(audioTracks: voices, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVNumberOfChannelsKey: 1, AVSampleRateKey: 8000,
        ])
        reader.add(output)
        guard reader.startReading() else { return [Float](repeating: 0, count: count) }
        var bars = [Float](repeating: 0, count: count)
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            var data = Data(count: CMBlockBufferGetDataLength(block))
            data.withUnsafeMutableBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count, destination: base)
            }
            let from = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
            data.withUnsafeBytes { bytes in
                let samples = bytes.bindMemory(to: Int16.self)
                // 25 ms at a time, about one syllable's edge.
                for start in stride(from: 0, to: samples.count, by: 200) {
                    let part = samples[start..<min(start + 200, samples.count)]
                    let power = part.reduce(Float(0)) { $0 + (Float($1) / 32768) * (Float($1) / 32768) } / Float(part.count)
                    let index = Int((from + Double(start) / 8000) / duration * Double(count))
                    if bars.indices.contains(index) { bars[index] = max(bars[index], level(power: power)) }
                }
            }
        }
        return bars
    }
}
