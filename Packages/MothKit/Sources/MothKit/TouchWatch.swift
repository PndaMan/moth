#if canImport(UIKit)
import MothCore
import MothWire
import ObjectiveC
import UIKit

/// Notices when a recording of the screen starts and ends.
@MainActor final class RecordingWatch {
    static let shared = RecordingWatch()
    private var timer: Timer?

    /// Asked twice a second. There's a notification for this, but it belongs to one window and misses recordings that
    /// began before the app opened.
    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { RecordingWatch.shared.look() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        look()
    }

    private func look() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        // In the background there's nothing to see, but the recording goes on, so it stays as it was.
        guard scenes.contains(where: { $0.activationState == .foregroundActive }) else { return }
        Hub.shared.turn(on: scenes.contains { $0.traitCollection.sceneCaptureState == .active })
    }
}

/// Names what he taps. Never what he types.
@MainActor enum TapWatch {
    private static var installed = false
    private static var began: (point: CGPoint, time: TimeInterval)?

    static func install() {
        guard !installed else { return }
        installed = true
        let selector = #selector(UIWindow.sendEvent(_:))
        guard let method = class_getInstanceMethod(UIWindow.self, selector) else { return }
        typealias Send = @convention(c) (UIWindow, Selector, UIEvent) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: Send.self)
        let block: @convention(block) @MainActor (UIWindow, UIEvent) -> Void = { window, event in
            if Hub.shared.isOn, event.type == .touches { look(event, in: window) }
            original(window, selector, event)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func look(_ event: UIEvent, in window: UIWindow) {
        guard let touches = event.touches(for: window), touches.count == 1, let touch = touches.first else { return began = nil }
        let point = touch.location(in: window)
        switch touch.phase {
        case .began: began = (point, touch.timestamp)
        case .ended:
            guard let start = began else { return }
            began = nil
            // Anything longer or further is a scroll or a press.
            guard hypot(point.x - start.point.x, point.y - start.point.y) < 12, touch.timestamp - start.time < 0.6 else { return }
            // The keyboard is a window of its own; a password must not come back letter by letter.
            guard !isKeyboard(window) else { return }
            Hub.shared.add(Event(at: touch.timestamp, kind: .tap, title: name(at: point, in: window)))
        case .cancelled: began = nil
        default: break
        }
    }

    private static func isKeyboard(_ window: UIWindow) -> Bool {
        let name = NSStringFromClass(type(of: window))
        return name.contains("Keyboard") || name.contains("TextEffects") || name.contains("InputWindow")
    }

    static func name(at point: CGPoint, in window: UIWindow) -> String {
        var view = window.hitTest(point, with: nil)
        while let current = view {
            // A field's label can be what's in it.
            if current is any UITextInput { return "Text field" }
            if let label = current.accessibilityLabel, !label.isEmpty { return String(label.prefix(80)) }
            if let button = current as? UIButton, let title = button.currentTitle ?? button.configuration?.title, !title.isEmpty { return String(title.prefix(80)) }
            view = current.superview
        }
        // SwiftUI draws its own buttons and only names them for VoiceOver.
        let size = window.bounds.size
        guard size.width > 0, size.height > 0 else { return "Tap" }
        return "Tap at \(Int((point.x / size.width * 100).rounded()))% across, \(Int((point.y / size.height * 100).rounded()))% down"
    }
}

/// Names the screens he opens, by their navigation title.
@MainActor enum ScreenWatch {
    private static var installed = false
    private static var last: String?

    static func install() {
        guard !installed else { return }
        installed = true
        let selector = #selector(UIViewController.viewDidAppear(_:))
        guard let method = class_getInstanceMethod(UIViewController.self, selector) else { return }
        typealias Appear = @convention(c) (UIViewController, Selector, Bool) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: Appear.self)
        let block: @convention(block) @MainActor (UIViewController, Bool) -> Void = { controller, animated in
            original(controller, selector, animated)
            guard Hub.shared.isOn else { return }
            let title = controller.navigationItem.title ?? controller.title ?? ""
            guard !title.isEmpty, title != last else { return }
            last = title
            MothKit.screen(title)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }
}
#endif
