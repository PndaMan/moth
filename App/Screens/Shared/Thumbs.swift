import AVFoundation
import MothCore
import UIKit

/// One still per bug, kept on the phone, so lists never wait for a video.
actor Thumbs {
    static let shared = Thumbs()

    private let folder: URL
    private var held: [UUID: UIImage] = [:]

    init(folder: URL = .applicationSupportDirectory.appending(path: "stills")) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func still(for id: UUID) -> UIImage? {
        if let image = held[id] { return image }
        guard let image = UIImage(contentsOfFile: folder.appending(path: "\(id).jpg").path) else { return nil }
        held[id] = image
        return image
    }

    /// Takes the picture at the moment the bug shows.
    @discardableResult
    func make(for id: UUID, video: URL, at time: TimeInterval) async -> UIImage? {
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 786, height: 1704)
        guard let shot = try? await maker.image(at: CMTime(seconds: time, preferredTimescale: 600)).image else { return nil }
        let image = UIImage(cgImage: shot)
        held[id] = image
        try? image.jpegData(compressionQuality: 0.8)?.write(to: folder.appending(path: "\(id).jpg"))
        return image
    }
}

extension Recording {
    /// The best single moment: the first thing circled, else the sentence that says what broke, else the middle.
    var moment: TimeInterval {
        if let stroke = edit.strokes.map(\.from).min() { return stroke + 0.1 }
        let phrases = Phrase.split(words)
        if let said = phrases.last(where: { bug.quote.localizedCaseInsensitiveContains($0.text) }) { return said.end }
        return bug.duration / 2
    }
}
