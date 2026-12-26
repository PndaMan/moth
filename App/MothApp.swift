import SwiftUI

@main
struct MothApp: App {
    @State private var model = MothModel(services: Self.services)

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let screen = Self.screen {
                DemoScreen(name: screen)
            } else {
                root
            }
            #else
            root
            #endif
        }
    }

    private var root: some View {
        RootView(model: model).onOpenURL { model.services.open($0) }
    }

    #if DEBUG
    /// -screen <name>
    private static var screen: String? {
        let words = ProcessInfo.processInfo.arguments
        guard let flag = words.firstIndex(of: "-screen"), flag + 1 < words.count else { return nil }
        return words[flag + 1]
    }
    #endif

    private static var services: Services {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            Keep.defaults.set(!ProcessInfo.processInfo.arguments.contains("-new"), forKey: Keep.ready)
            return .demo()
        }
        #endif
        return .live()
    }
}
