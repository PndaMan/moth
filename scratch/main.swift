import AVFoundation
func say(_ s: String) { print(s); fflush(stdout) }
func picture(_ gray: UInt8, _ time: Double) -> CMSampleBuffer {
    var p: CVPixelBuffer?
    CVPixelBufferCreate(nil, 360, 780, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &p)
    CVPixelBufferLockBaseAddress(p!, []); memset(CVPixelBufferGetBaseAddress(p!)!, Int32(gray), CVPixelBufferGetBytesPerRow(p!) * 780); CVPixelBufferUnlockBaseAddress(p!, [])
    var f: CMVideoFormatDescription?; CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: p!, formatDescriptionOut: &f)
    var t = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: time, preferredTimescale: 600_000), decodeTimeStamp: .invalid)
    var b: CMSampleBuffer?; CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: p!, formatDescription: f!, sampleTiming: &t, sampleBufferOut: &b); return b!
}
func sound(_ time: Double) -> CMSampleBuffer {
    let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!; pcm.frameLength = 4800
    for i in 0..<4800 { pcm.floatChannelData![0][i] = 0.3 * Float(sin(Double(i) * 0.03)) }
    var t = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000), presentationTimeStamp: CMTime(seconds: time, preferredTimescale: 48_000), decodeTimeStamp: .invalid)
    var b: CMSampleBuffer?
    CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: format.formatDescription, sampleCount: 4800, sampleTimingEntryCount: 1, sampleTimingArray: &t, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &b)
    CMSampleBufferSetDataBufferFromAudioBufferList(b!, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: pcm.audioBufferList); CMSampleBufferSetDataReady(b!); return b!
}
func check(_ url: URL, _ name: String) async {
    let size = (try? FileManager.default.attributesOfItem(atPath: url.path())[.size]) ?? -1
    let copy = url.deletingPathExtension().appendingPathExtension("copy." + url.pathExtension)
    try? FileManager.default.copyItem(at: url, to: copy)
    do { let d = try await AVURLAsset(url: copy).load(.duration).seconds; say("  \(name) size \(size) duration \(d)") } catch { say("  \(name) size \(size) \((error as NSError).code)") }
    try? FileManager.default.removeItem(at: copy)
}
for (type, ext) in [(AVFileType.mov, "mov"), (.mp4, "mp4")] {
    for mode in ["video only", "silent sound", "with sound"] {
        for clock in [0.0, 200_000.0] {
            let url = URL.temporaryDirectory.appending(path: UUID().uuidString + "." + ext)
            let w = try AVAssetWriter(outputURL: url, fileType: type)
            w.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
            let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 360, AVVideoHeightKey: 780, AVVideoCompressionPropertiesKey: [AVVideoMaxKeyFrameIntervalDurationKey: 1, AVVideoAllowFrameReorderingKey: false] as [String: Any]])
            v.expectsMediaDataInRealTime = true; w.add(v)
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 2, AVSampleRateKey: 44_100, AVEncoderBitRateKey: 128_000])
            a.expectsMediaDataInRealTime = true
            if mode != "video only" { w.add(a) }
            w.startWriting(); w.startSession(atSourceTime: CMTime(seconds: clock, preferredTimescale: 600_000))
            say("\(ext) \(mode) \(clock)")
            var lost = 0
            for i in 0..<100 {
                if !v.isReadyForMoreMediaData || !v.append(picture(UInt8(i * 2), clock + Double(i) / 10)) { lost += 1 }
                if mode == "with sound", a.isReadyForMoreMediaData { a.append(sound(clock + Double(i) / 10)) }
                try await Task.sleep(for: .milliseconds(12))
                if i == 59 { try await Task.sleep(for: .milliseconds(500)); await check(url, "after 6 s") }
            }
            try await Task.sleep(for: .milliseconds(500))
            await check(url, "after 10 s, \(lost) lost")
            w.cancelWriting()
        }
    }
}
exit(0)
