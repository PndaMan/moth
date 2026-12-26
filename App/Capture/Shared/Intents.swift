import AppIntents

/// The Control Center button, also for the Action button, Shortcuts and Siri. It opens Moth, which starts the
/// microphone at once and brings up Apple's sheet.
///
/// The type exists in the app and in the control's extension; the system runs `perform` in the app because it asks for
/// the foreground.
struct RecordBugIntent: AudioRecordingIntent {
    static let title: LocalizedStringResource = "Record a bug"
    static let supportedModes: IntentModes = .foreground(.immediate)
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor func perform() async throws -> some IntentResult {
        #if MOTH_APP
        await MothRecorder.shared.listen(again: nil)
        #endif
        return .result()
    }
}

/// Stop, on the Lock Screen and in the opened Dynamic Island. Runs in the app without opening it.
struct StopRecordingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop recording"
    static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        #if MOTH_APP
        await MothRecorder.shared.stop()
        #endif
        return .result()
    }
}

#if MOTH_APP
struct MothShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RecordBugIntent(), phrases: ["Record a bug with \(.applicationName)", "\(.applicationName) this"],
            shortTitle: "Record a bug", systemImageName: "record.circle"
        )
    }
}
#endif
