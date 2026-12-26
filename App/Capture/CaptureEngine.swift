import Foundation

/// Films the whole screen. One per version of iOS; the recorder doesn't know which it has.
///
/// The film and its notes go into the session's folder, with times on the phone's host clock.
@MainActor protocol CaptureEngine: AnyObject {
    var onEvent: (@MainActor (CaptureEvent) -> Void)? { get set }
    /// Brings up Apple's sheet. Nothing is filmed until he taps it. Can be called again if he closed it.
    func present() async
    /// Ends the film. `finished` or `failed` follows.
    func stop() async
}

enum CaptureEvent: Sendable {
    case started(Date)
    case finished
    /// One plain sentence.
    case failed(String)
}

@MainActor enum CaptureEngines {
    typealias Make = @MainActor (SessionFolder) -> any CaptureEngine

    static func make(for folder: SessionFolder) -> any CaptureEngine {
        #if canImport(ScreenCaptureKit) && compiler(>=6.4)
        if #available(iOS 27.0, *), ScreenEngine.isAvailable { return ScreenEngine(folder: folder) }
        #endif
        return BroadcastEngine(folder: folder)
    }

    /// Where to record without an App Group. Only possible when no extension takes part.
    static var ownContainer: URL? {
        #if canImport(ScreenCaptureKit) && compiler(>=6.4)
        if #available(iOS 27.0, *), ScreenEngine.isAvailable { return .applicationSupportDirectory }
        #endif
        return nil
    }
}
