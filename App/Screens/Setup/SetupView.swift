import AVFAudio
import MothCore
import SwiftUI
import WidgetKit

/// Three things, once.
struct SetupView: View {
    @Environment(MothModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var permits: Permits
    @State private var sheet: SetupSheet?
    var done: () -> Void

    init(permits: Permits? = nil, done: @escaping () -> Void) {
        _permits = State(initialValue: permits ?? Permits())
        self.done = done
    }

    private var github: Bool { model.services.github.repo != nil }
    private var complete: Bool { permits.microphone == .granted && github }

    var body: some View {
        ScrollView {
            VStack(spacing: 40) {
                VStack(spacing: 20) {
                    RestingMoth(size: 104)
                    Text("Set up Moth")
                        .font(.largeTitle.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(.top, 44)

                VStack(spacing: 0) {
                    SetupRow(symbol: "mic.fill", title: "Microphone", ready: permits.microphone == .granted) {
                        if permits.microphone == .denied {
                            Button("Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                        } else {
                            Button("Allow") { Task { await permits.askForMicrophone() } }
                        }
                    }
                    Rule()
                    SetupRow(symbol: "switch.2", title: "Control Center", ready: permits.control) {
                        Button("Add") { sheet = .control }
                    }
                    Rule()
                    SetupRow(symbol: "tray.and.arrow.up.fill", title: "GitHub", ready: github) {
                        Button("Connect") { sheet = .github }
                    }
                }
                .padding(.horizontal, 20)
                .glassCard()
            }
            .padding(.horizontal, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            Group {
                if complete {
                    Button("Done", action: done).buttonStyle(.main)
                } else {
                    Button("Later", action: done).buttonStyle(.side)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 10)
        }
        .background { Backdrop() }
        .foregroundStyle(.white)
        .animation(.snappy, value: complete)
        .sheet(item: $sheet) { $0.view }
        .task(id: phase) { if phase == .active { await permits.look() } }
        .sensoryFeedback(.success, trigger: complete) { !$0 && $1 }
        .sensoryFeedback(.success, trigger: permits.control) { !$0 && $1 }
    }
}

/// The two sheets that setup and settings share.
enum SetupSheet: String, Identifiable {
    case control, github
    var id: Self { self }

    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .control: ControlGuide()
        case .github: GitHubSheet()
        }
    }
}

struct Rule: View {
    var body: some View { Rectangle().fill(.white.opacity(0.11)).frame(height: 1) }
}

struct SetupRow<Action: View>: View {
    var symbol: String
    var title: LocalizedStringKey
    var ready: Bool
    @ViewBuilder var action: Action
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
        layout {
            HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 28)
                .foregroundStyle(ready ? Color.lime : .white)
                .accessibilityHidden(true)
            Text(title).font(.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            }
            if ready {
                Image(systemName: "checkmark")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.lime)
                    .frame(minHeight: 44)
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityLabel("Done")
            } else {
                action.buttonStyle(.pill)
            }
        }
        .padding(.vertical, 11)
        .animation(.bouncy, value: ready)
        .accessibilityElement(children: .contain)
    }
}

/// What the phone allows right now. Read again each time Moth comes to the front.
@MainActor @Observable final class Permits {
    enum Microphone { case ask, granted, denied }
    var microphone = Microphone.ask
    var control = false
    /// Pictures and previews set the answers themselves.
    var fixed = false

    init(microphone: Microphone? = nil, control: Bool = false) {
        if let microphone {
            self.microphone = microphone
            self.control = control
            fixed = true
        } else {
            read()
        }
    }

    func look() async {
        guard !fixed else { return }
        read()
        control = ((try? await ControlCenter.shared.currentControls()) ?? []).contains { $0.kind.hasPrefix("com.pndaman.moth") }
    }

    func askForMicrophone() async {
        guard !fixed else { return }
        _ = await AVAudioApplication.requestRecordPermission()
        read()
    }

    private func read() {
        microphone = switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .denied: .denied
        default: .ask
        }
    }
}
