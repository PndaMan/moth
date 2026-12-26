import AppIntents
import SwiftUI
import WidgetKit

/// Placeholder until the recorder lands.
@main struct MothControls: WidgetBundle {
    var body: some Widget { RecordControl() }
}

struct RecordControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.pndaman.moth.record") {
            ControlWidgetButton(action: PlaceholderIntent()) { Label("Record a bug", systemImage: "record.circle") }
        }
    }
}

struct PlaceholderIntent: AppIntent {
    static let title: LocalizedStringResource = "Record a bug"
    func perform() async throws -> some IntentResult { .result() }
}
