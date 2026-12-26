import MothCore
import SwiftUI

/// Placeholder so the engine builds and tests. The screens replace this file.
@main struct MothApp: App {
    @State private var recorder = MothRecorder.shared

    var body: some Scene {
        WindowGroup {
            EngineCheck(recorder: recorder)
                .onOpenURL { recorder.open($0) }
        }
    }
}

private struct EngineCheck: View {
    var recorder: MothRecorder

    var body: some View {
        VStack(spacing: 24) {
            Text(String(describing: recorder.phase).prefix(80))
            ProgressView(value: Double(recorder.level))
            Button("Record") { Task { await recorder.listen(again: nil) } }
            Button("Stop") { Task { await recorder.stop() } }
        }
        .padding()
    }
}
