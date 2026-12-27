import AVFoundation
import ImageIO
import MothCore
import Observation
import UIKit

/// One picture per bug and where on it the bug is.
struct Still {
    var image: UIImage
    /// How far down the picture to look, 0...1. A tile is cropped around this.
    var focus: CGFloat
    static let middle: CGFloat = 0.42
}

/// The pictures live on the phone, so lists never wait for a video.
@MainActor @Observable final class Stills {
    static let shared = Stills()

    private var held: [UUID: Still] = [:]
    @ObservationIgnored private var busy: Set<UUID> = []
    /// Small ones for long lists. iOS throws them out when it needs the room.
    @ObservationIgnored private let small = NSCache<NSUUID, Thumb>()
    private final class Thumb { let still: Still; init(_ still: Still) { self.still = still } }
#if DEBUG
    /// Made-up bugs that share a picture.
    @ObservationIgnored var same: [UUID: UUID] = [:]
#endif
    @ObservationIgnored private let folder = URL.applicationSupportDirectory.appending(path: "stills")

    init() { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    subscript(bug: Bug) -> Still? { held[key(bug)] }

    private func key(_ bug: Bug) -> UUID {
#if DEBUG
        same[bug.localID] ?? bug.localID
#else
        bug.localID
#endif
    }

    /// A small one from memory or disk. A bug whose picture isn't on the phone has none: a list of hundreds must not
    /// start fetching videos.
    func thumb(_ bug: Bug) async -> Still? {
        let id = key(bug)
        if let ready = small.object(forKey: id as NSUUID) { return ready.still }
        var still: Still?
        if let full = held[id] {
            let size = CGSize(width: 184, height: 184 * full.image.size.height / max(1, full.image.size.width))
            still = await full.image.byPreparingThumbnail(ofSize: size).map { Still(image: $0, focus: full.focus) }
        } else {
            still = await Self.readSmall(file(id))
        }
        if let still { small.setObject(Thumb(still), forKey: id as NSUUID) }
        return still
    }

    /// From memory, else from disk, else from the bug's video.
    func find(_ bug: Bug, in store: any BugStore) async {
        let id = key(bug)
        guard held[id] == nil, busy.insert(id).inserted else { return }
        defer { busy.remove(id) }
        if let still = await Self.read(file(id)) {
            held[id] = still
        } else if let (recording, video) = try? await store.recording(for: bug) {
            await make(recording, video: video)
        }
    }

    /// Takes the picture at the moment the bug shows, with everything drawn and hidden on it.
    func make(_ recording: Recording, video: URL, focus: CGFloat? = nil) async {
        let id = recording.bug.localID
        guard let shot = await Self.frame(of: video, at: recording.moment) else { return }
        let image = Self.burn(recording.edit, into: UIImage(cgImage: shot))
        let still = Still(image: image, focus: focus ?? recording.edit.middle ?? Still.middle)
        held[id] = still
        small.removeObject(forKey: id as NSUUID)
        let file = file(id)
        Task.detached(priority: .utility) {
            try? image.jpegData(compressionQuality: 0.8)?.write(to: file)
            try? Data("\(still.focus)".utf8).write(to: file.appendingPathExtension("focus"))
        }
    }

    private func file(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).jpg") }

    private nonisolated static func read(_ file: URL) async -> Still? {
        guard let image = UIImage(contentsOfFile: file.path)?.preparingForDisplay() else { return nil }
        return Still(image: image, focus: focus(file))
    }

    /// Never holds the whole picture in memory.
    private nonisolated static func readSmall(_ file: URL) async -> Still? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
                  kCGImageSourceThumbnailMaxPixelSize: 400,
              ] as CFDictionary) else { return nil }
        return Still(image: UIImage(cgImage: image), focus: focus(file))
    }

    private nonisolated static func focus(_ file: URL) -> CGFloat {
        let text = try? String(contentsOf: file.appendingPathExtension("focus"), encoding: .utf8)
        return text.flatMap(Double.init).map { CGFloat($0) } ?? Still.middle
    }

    private nonisolated static func frame(of video: URL, at time: TimeInterval) async -> CGImage? {
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 900, height: 1960)
        return try? await maker.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
    }

    /// The picture never shows what he covered.
    private static func burn(_ edit: Edit, into image: UIImage) -> UIImage {
        guard !edit.strokes.isEmpty || !edit.hides.isEmpty else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: image.size, format: format).image { context in
            let whole = CGRect(origin: .zero, size: image.size)
            image.draw(in: whole)
            UIColor(white: 0.5, alpha: 1).setFill()
            for hide in edit.hides {
                context.fill(CGRect(x: hide.x * whole.width, y: hide.y * whole.height,
                                    width: hide.width * whole.width, height: hide.height * whole.height))
            }
            let canvas = context.cgContext
            canvas.setStrokeColor(UIColor(red: 1, green: 0x45 / 255, blue: 0x3A / 255, alpha: 1).cgColor)
            canvas.setLineWidth(whole.width * StrokeShape.width)
            canvas.setLineCap(.round)
            canvas.setLineJoin(.round)
            for stroke in edit.strokes {
                canvas.addPath(StrokeShape.path(stroke.line, in: whole))
                canvas.strokePath()
            }
        }
    }
}

extension Recording {
    /// The best single moment: the first thing circled, else the sentence that says what broke, else the middle.
    var moment: TimeInterval {
        if let stroke = edit.strokes.map(\.from).min() { return min(stroke + 0.1, bug.duration) }
        let phrases = Phrase.split(words)
        if let said = phrases.last(where: { bug.quote.localizedCaseInsensitiveContains($0.text) }) {
            return min(said.end + 0.6, bug.duration * 0.96)
        }
        return bug.duration / 2
    }
}

private extension Edit {
    /// The height of the first thing he circled.
    var middle: CGFloat? {
        guard let heights = strokes.first?.points.map(\.y), let top = heights.min(), let bottom = heights.max() else { return nil }
        return CGFloat(top + bottom) / 2
    }
}
