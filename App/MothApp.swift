import SwiftUI

@main
struct MothApp: App {
    @State private var model = MothModel(services: Self.services)

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let screen = UserDefaults.standard.string(forKey: "screen") {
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
