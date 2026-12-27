#if DEBUG
import MothCore
import SwiftUI

/// Opens one screen in one state, for the pictures that CI takes.
struct DemoScreen: View {
    var name: String

    static let all = [
        "setup", "setup-done", "control", "github", "github-wrong", "listening", "recording", "saving", "failed",
        "editor", "editor-trim", "editor-draw", "editor-hide", "before-after", "voice", "network", "logs", "info", "no-logs",
        "video", "scrolled", "loading", "not-loaded", "settings", "bugs", "bugs-fixing", "bugs-trouble", "bugs-empty", "activity",
        "all-bugs", "all-bugs-filtered", "all-bugs-search", "all-bugs-typing", "all-bugs-nothing", "filter", "filter-picked", "filter-screens",
        "rename", "naming", "bugs-long", "all-bugs-long", "bug-long",
    ]

    var body: some View {
        switch name {
        case "setup": SetupView(permits: Permits(microphone: .ask), done: {}).demo(.demo(connected: false))
        case "setup-done": SetupView(permits: Permits(microphone: .granted, control: true), done: {}).demo(.demo())
        case "control": Backdrop().sheet(isPresented: .constant(true)) { ControlGuide() }.demo(.demo())
        case "github": Backdrop().sheet(isPresented: .constant(true)) { GitHubSheet().demo(.demo()) }.demo(.demo())
        case "github-wrong":
            Backdrop().sheet(isPresented: .constant(true)) { GitHubSheet(check: .wrong(DemoError().localizedDescription)).demo(.demo()) }.demo(.demo())
        case "listening": ListeningView().demo(.demo(phase: .listening))
        case "recording": RecordingView(since: .now.addingTimeInterval(-11)).demo(.demo(phase: .recording(since: .now)))
        case "saving": RecordingView(since: nil).demo(.demo(phase: .finishing))
        case "failed": RecordFailedView(reason: "The screen recording stopped before it started.").demo(.demo())
        case "editor": EditorView(recording: Demo.fresh.recording, video: Demo.fresh.url, time: 6.3).demo(.demo())
        case "editor-trim": EditorView(recording: Demo.marked.recording, video: Demo.marked.url, time: 11.2).demo(.demo())
        case "editor-draw": EditorView(recording: Demo.marked.recording, video: Demo.marked.url, time: 6.8, tool: .draw).demo(.demo())
        case "editor-hide": EditorView(recording: Demo.marked.recording, video: Demo.marked.url, time: 6.8, tool: .hide).demo(.demo())
        case "voice": page(Demo.sent)
        case "network": page(Demo.sent, .network)
        case "logs": page(Demo.sent, .logs)
        case "info": page(Demo.sent, .info)
        case "no-logs": page(Demo.vote, .logs)
        case "before-after": page(Demo.checking)
        case "video": page(Demo.sent, full: true)
        case "scrolled": page(Demo.checking, .network, atEnd: true)
        case "loading": page(Demo.vote, mood: .slow)
        case "not-loaded": page(Demo.vote, mood: .broken)
        case "settings":
            NavigationStack(path: .constant([1])) {
                Color.black.navigationDestination(for: Int.self) { _ in SettingsView(permits: Permits(microphone: .granted, control: true)) }
            }
            .demo(.demo())
        case "bugs-fixing": NavigationStack { BugsView() }.demo(.demo(.checked))
        case "bugs-trouble": NavigationStack { BugsView() }.demo(.demo(.broken))
        case "bugs-empty": NavigationStack { BugsView() }.demo(.demo(.empty))
        case "activity": ActivityBoard()
        case "all-bugs": list(AllBugsView())
        case "all-bugs-filtered": list(AllBugsView(filter: Self.picked))
        case "all-bugs-search": list(AllBugsView(text: "lyrics"))
        case "all-bugs-typing": list(AllBugsView(text: "song", finding: true))
        case "all-bugs-nothing": list(AllBugsView(filter: BugFilter(apps: ["Flutio"], show: .open), text: "lyrics"))
        case "filter": list(AllBugsView(choosing: true))
        case "filter-picked": list(AllBugsView(filter: Self.picked, choosing: true))
        case "filter-screens": NavigationStack { SpotList(filter: .constant(Self.picked), bugs: Demo.all.map(\.recording.bug), text: "") }.demo(.demo())
        case "rename": RenameDemo()
        case "naming": page(Demo.checking, naming: true)
        case "bugs-long": NavigationStack { BugsView() }.demo(.demo(.long))
        case "all-bugs-long": list(AllBugsView(), mood: .long)
        case "bug-long": page(Demo.long[0], mood: .long)
        default: NavigationStack { BugsView() }.demo(.demo())
        }
    }

    private func page(_ clip: Demo.Clip, _ tab: BugTab = .voice, full: Bool = false, atEnd: Bool = false, naming: Bool = false,
                      mood: DemoStore.Mood = .normal) -> some View {
        NavigationStack(path: .constant([1])) {
            Color.black.navigationDestination(for: Int.self) { _ in BugPage(bug: clip.recording.bug, tab: tab, full: full, atEnd: atEnd, naming: naming) }
                .navigationDestination(for: Place.self) { $0.view }
        }
        .demo(.demo(mood))
    }
}

private extension DemoScreen {
    static let picked = BugFilter(apps: ["delune"], spots: [.init(app: "delune", place: "Player")], show: .done)

    /// All bugs with a year of them, opened the way it opens from home.
    func list(_ view: AllBugsView, mood: DemoStore.Mood = .year) -> some View {
        NavigationStack(path: .constant([1])) {
            Color.black.navigationDestination(for: Int.self) { _ in view }.navigationDestination(for: Place.self) { $0.view }
        }
        .demo(.demo(mood))
    }
}

/// The question that comes from holding a bug.
private struct RenameDemo: View {
    @State private var model = MothModel(services: .demo())

    var body: some View {
        NavigationStack { BugsView() }
            .modifier(BugActions(model: model))
            .environment(model)
            .preferredColorScheme(.dark)
            .tint(.lime)
            .task {
                try? await Task.sleep(for: .seconds(1))
                model.renaming = Demo.checking.recording.bug
            }
    }
}

private extension View {
    func demo(_ services: Services) -> some View {
        environment(MothModel(services: services)).preferredColorScheme(.dark).tint(.lime)
    }
}

/// The Live Activity's parts on one board, since a picture of the real Dynamic Island needs a real recording.
private struct ActivityBoard: View {
    private let levels: [Float] = (0..<28).map { bar in
        let beat = abs(sin(Double(bar) * 0.9)), swell = 0.4 + 0.6 * abs(cos(Double(bar) * 0.31))
        return Float(max(0.05, beat * swell))
    }
    private let since = Date.now.addingTimeInterval(-11)

    var body: some View {
        VStack(spacing: 32) {
            HStack {
                IslandLeading(levels: levels)
                Spacer()
                IslandTrailing(since: since)
            }
            .padding(.horizontal, 12)
            .frame(width: 250, height: 37)
            .background(.black, in: .capsule)
            RecordingBanner(since: since, levels: levels) { StopMark() }
                .background(.black.opacity(0.55), in: .rect(cornerRadius: 28))
                .padding(.horizontal, 12)
            RecordingBanner(since: since, levels: levels, deaf: true) { StopMark() }
                .background(.black.opacity(0.55), in: .rect(cornerRadius: 28))
                .padding(.horizontal, 12)
            HStack(spacing: 24) {
                IslandMinimal().frame(width: 37, height: 37).background(.black, in: .circle)
                IslandMinimal(deaf: true).frame(width: 37, height: 37).background(.black, in: .circle)
                IslandLeading(levels: levels, deaf: true).padding(.horizontal, 12).frame(height: 37).background(.black, in: .capsule)
            }
            HStack(spacing: 24) {
                Image("moth.symbol").font(.system(size: 30)).frame(width: 72, height: 72).background(.white.opacity(0.2), in: .circle)
                Image("moth.symbol").font(.system(size: 64))
                MothTile(size: 96)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Color(hex: 0xA9CFE0), Color(hex: 0x6F8FA3), Color(hex: 0x8A5A2B)], startPoint: .top, endPoint: .bottom))
    }
}
#endif
