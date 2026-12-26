import AVFoundation
import MothCore
import UIKit
@testable import Moth

/// Makes small films and sounds to test with.
enum Film {
    static func folder() throws -> SessionFolder { try SessionFolder.create(in: .temporaryDirectory.appending(path: "moth-tests")) }

    static func file(_ name: String) -> URL { .temporaryDirectory.appending(path: UUID().uuidString + "-" + name) }

    /// A screen buffer of one color, with a white left half if `split`.
    static func picture(width: Int = 360, height: Int = 780, gray: UInt8, at time: TimeInterval, split: Bool = false) throws -> CMSampleBuffer {
        var pixels: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pixels)
        guard let pixels else { throw CocoaError(.coderInvalidValue) }
        CVPixelBufferLockBaseAddress(pixels, [])
        let base = CVPixelBufferGetBaseAddress(pixels)!, row = CVPixelBufferGetBytesPerRow(pixels)
        for y in 0..<height {
            memset(base + y * row, Int32(gray), width * 4)
            if split { memset(base + y * row, 255, width * 2) }
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixels, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: time, preferredTimescale: 600_000), decodeTimeStamp: .invalid)
        var buffer: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixels, formatDescription: format!, sampleTiming: &timing, sampleBufferOut: &buffer)
        guard let buffer else { throw CocoaError(.coderInvalidValue) }
        return buffer
    }

    static func tone(seconds: TimeInterval, pitch: Double = 440, rate: Double = 48_000, volume: Float = 0.5) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(seconds * rate))!
        buffer.frameLength = buffer.frameCapacity
        for index in 0..<Int(buffer.frameLength) { buffer.floatChannelData![0][index] = volume * Float(sin(2 * .pi * pitch * Double(index) / rate)) }
        return buffer
    }

    /// A tenth of a second of what an app plays, as ReplayKit hands it over.
    static func sound(at time: TimeInterval) throws -> CMSampleBuffer {
        let pcm = tone(seconds: 0.1, pitch: 220, volume: 0.2)
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 48_000), presentationTimeStamp: CMTime(seconds: time, preferredTimescale: 48_000), decodeTimeStamp: .invalid
        )
        var buffer: CMSampleBuffer?
        CMSampleBufferCreate(
            allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: pcm.format.formatDescription,
            sampleCount: CMItemCount(pcm.frameLength), sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0,
            sampleSizeArray: nil, sampleBufferOut: &buffer
        )
        guard let buffer else { throw CocoaError(.coderInvalidValue) }
        CMSampleBufferSetDataBufferFromAudioBufferList(buffer, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: pcm.audioBufferList)
        CMSampleBufferSetDataReady(buffer)
        return buffer
    }

    /// A voice file as the recorder names it.
    static func voice(in folder: SessionFolder, start: TimeInterval, seconds: TimeInterval) throws {
        let buffer = tone(seconds: seconds)
        let url = folder.url.appending(path: "voice-\(String(format: "%.4f", start)).caf")
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }

    static var now: TimeInterval { CMClockGetTime(CMClockGetHostTimeClock()).seconds }

    /// Films `seconds` of screen that ends now: dark, and light from the middle on.
    static func screen(in folder: SessionFolder, seconds: TimeInterval, split: Bool = false, sound: Bool = false) async throws -> ScreenNotes {
        let writer = ScreenWriter(folder: folder)
        let start = now - seconds
        for step in 0..<Int(seconds * 10) {
            let at = Double(step) / 10
            try writer.add(picture: picture(gray: at < seconds / 2 ? 40 : 200, at: start + at, split: split))
            if sound { writer.add(sound: try self.sound(at: start + at)) }
            // The encoder needs a breath; ReplayKit gives it a sixtieth of a second.
            try await Task.sleep(for: .milliseconds(8))
        }
        await writer.finish()
        return ScreenNotes.read(folder)!
    }

    /// The color at a place (0...1 from the top left) and time.
    static func color(_ url: URL, x: Double, y: Double, at time: TimeInterval) async throws -> (r: Int, g: Int, b: Int) {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.appliesPreferredTrackTransform = true
        let image = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let w = Double(image.width), h = Double(image.height)
        context.draw(image, in: CGRect(x: -(x * w).rounded(.down), y: -((1 - y) * h).rounded(.down), width: w, height: h))
        return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
    }
}
