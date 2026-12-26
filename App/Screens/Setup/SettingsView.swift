import Speech
import SwiftUI

struct SettingsView: View {
    @Environment(MothModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @AppStorage(Keep.days, store: Keep.defaults) private var days = 30
    @AppStorage(Keep.language, store: Keep.defaults) private var language = Keep.language0
    @State private var languages = ["en-ZA", "en-GB", "en-US"]
    @State private var permits: Permits
    @State private var sheet: SetupSheet?

    init(permits: Permits? = nil) { _permits = State(initialValue: permits ?? Permits()) }

    private var repo: String? { model.services.github.repo }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if permits.microphone != .granted || !permits.control {
                    VStack(spacing: 0) {
                        if permits.microphone != .granted {
                            SetupRow(symbol: "mic.slash.fill", title: "Microphone", ready: false) {
                                Button("Allow") {
                                    if permits.microphone == .denied {
                                        openURL(URL(string: UIApplication.openSettingsURLString)!)
                                    } else {
                                        Task { await permits.askForMicrophone() }
                                    }
                                }
                            }
                        }
                        if permits.microphone != .granted, !permits.control { Rule() }
                        if !permits.control {
                            SetupRow(symbol: "switch.2", title: "Control Center", ready: false) {
                                Button("Add") { sheet = .control }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .glassCard()
                }

                VStack(spacing: 0) {
                    SettingRow(title: "Apps with logs") { Text(verbatim: apps) }
                    Rule()
                    Button { sheet = .github } label: {
                        SettingRow(title: "Bugs go to") {
                            if let repo {
                                Text(verbatim: repo).truncationMode(.head)
                            } else {
                                Text("Connect").foregroundStyle(Color.lime)
                            }
                            Image(systemName: "chevron.right").font(.footnote.weight(.bold))
                        }
                    }
                    .buttonStyle(.plain)
                    Rule()
                    SettingRow(title: "Hide tokens and passwords") { Text("Always") }
                    Rule()
                    SettingRow(title: "Keep videos") {
                        Picker("Keep videos", selection: $days) {
                            Text("7 days").tag(7)
                            Text("30 days").tag(30)
                            Text("90 days").tag(90)
                            Text("Forever").tag(0)
                        }
                    }
                    Rule()
                    SettingRow(title: "Spoken language") {
                        Picker("Spoken language", selection: $language) {
                            ForEach(languages, id: \.self) { Text(verbatim: name($0)).tag($0) }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .glassCard()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .background { Backdrop() }
        .foregroundStyle(.white)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .sheet(item: $sheet) { $0.view }
        .task(id: phase) { if phase == .active { await permits.look() } }
        .task { await findLanguages() }
        .sensoryFeedback(.selection, trigger: days)
        .sensoryFeedback(.selection, trigger: language)
    }

    private var apps: String {
        let apps = model.services.appsWithLogs()
        return apps.isEmpty ? String(localized: "None") : apps.formatted(.list(type: .and, width: .narrow))
    }

    private func name(_ id: String) -> String {
        Locale.current.localizedString(forIdentifier: id) ?? id
    }

    private func findLanguages() async {
        let found = await SpeechTranscriber.supportedLocales.map { $0.identifier(.bcp47) }
        guard !found.isEmpty else { return }
        languages = Array(Set(found + [language])).sorted { name($0) < name($1) }
    }
}

private struct SettingRow<Value: View>: View {
    var title: LocalizedStringKey
    @ViewBuilder var value: Value
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) { value }
                .foregroundStyle(Color.quiet)
                .lineLimit(1)
                .tint(Color.quiet)
                .labelsHidden()
                .layoutPriority(1)
        }
        .font(.body)
        .frame(minHeight: 58)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
