import MothCore
import SwiftUI

/// One bug, up close: the video on top, and under it everything that happened, tied to the video's clock.
/// Pull the sheet down and the video takes the whole screen.
struct BugPage: View {
    @Environment(MothModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    let bug: Bug

    private enum Load { case waiting, ready(Recording, Playback), failed }

    @State private var load = Load.waiting
    @State private var image: UIImage?
    @State private var tab: BugTab
    /// 0 is the split page, 1 is the full-screen video.
    @State private var wide: CGFloat
    @State private var pull: CGFloat = 0
    @State private var working = false

    init(bug: Bug, tab: BugTab = .voice, wide: CGFloat = 0) {
        self.bug = bug
        _tab = State(initialValue: tab)
        _wide = State(initialValue: wide)
    }

    /// The live version: a fix can land while the page is open.
    private var now: Bug { model.store.bugs.first { $0.localID == bug.localID } ?? bug }

    var body: some View {
        GeometryReader { space in
            let full = CGSize(width: space.size.width + space.safeAreaInsets.leading + space.safeAreaInsets.trailing,
                              height: space.size.height + space.safeAreaInsets.top + space.safeAreaInsets.bottom)
            let page = Page(full: full, safe: space.safeAreaInsets, open: min(1, max(0, wide + pull)))
            ZStack(alignment: .topLeading) {
                video(page)
                sheet(page)
            }
            .frame(width: full.width, height: full.height, alignment: .topLeading)
            .ignoresSafeArea()
        }
        .foregroundStyle(.white)
        .background { Backdrop(image: image) }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { await open() }
        .onDisappear { if case .ready(_, let playback) = load { playback.close() } }
        .sensoryFeedback(.selection, trigger: wide)
    }

    // MARK: Layout

    private struct Page {
        var full: CGSize
        var safe: EdgeInsets
        var open: CGFloat

        /// The sheet's top edge.
        var sheetTop: CGFloat { mix(full.height * 0.47, full.height - safe.bottom - 176) }

        func video(shape: CGSize) -> CGRect {
            let height = full.height * 0.47 - safe.top - 14
            let width = min(height * shape.width / max(1, shape.height), full.width - 130)
            let small = CGRect(x: (full.width - width) / 2, y: safe.top + 2, width: width,
                               height: width * shape.height / max(1, shape.width))
            return CGRect(x: mix(small.minX, 0), y: mix(small.minY + (height - small.height) / 2, 0),
                          width: mix(small.width, full.width), height: mix(small.height, full.height))
        }

        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * open }
    }

    // MARK: Video

    @ViewBuilder private func video(_ page: Page) -> some View {
        switch load {
        case .waiting:
            let rect = page.video(shape: CGSize(width: 393, height: 852))
            ZStack {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
                ProgressView().controlSize(.large).tint(.white)
            }
            .frame(width: rect.width, height: rect.height)
            .background(.white.opacity(0.08))
            .clipShape(.rect(cornerRadius: 28, style: .continuous))
            .offset(x: rect.minX, y: rect.minY)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Loading")
        case .failed:
            let rect = page.video(shape: CGSize(width: 393, height: 852))
            Button {
                Task { await open() }
            } label: {
                VStack(spacing: 14) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 30, weight: .semibold))
                    Text("Try again").font(.headline)
                }
                .frame(width: rect.width, height: rect.height)
                .background(.white.opacity(0.1), in: .rect(cornerRadius: 28, style: .continuous))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .offset(x: rect.minX, y: rect.minY)
        case .ready(let recording, let playback):
            let rect = page.video(shape: playback.size)
            MarkedVideo(playback: playback, edit: recording.edit)
                .frame(width: rect.width, height: rect.height)
                .clipShape(.rect(cornerRadius: page.mix(28, 0), style: .continuous))
                .shadow(color: .black.opacity(0.45), radius: 18, y: 10)
                .overlay { playButton(playback) }
                .contentShape(.rect)
                .onTapGesture { playback.toggle() }
                .offset(x: rect.minX, y: rect.minY)
                .simultaneousGesture(pulling(page))
                .accessibilityAction(named: wide == 0 ? "Full screen" : "Show details") { settle(wide == 0 ? 1 : 0) }
                .transition(.opacity)
        }
    }

    private func playButton(_ playback: Playback) -> some View {
        Image(systemName: playback.playing ? "pause.fill" : "play.fill")
            .font(.system(size: 24))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 60, height: 60)
            .glassEffect(.regular, in: .circle)
            .opacity(playback.playing ? 0 : 1)
            .animation(.easeOut(duration: 0.25), value: playback.playing)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: Sheet

    private func sheet(_ page: Page) -> some View {
        let tall = page.full.height - page.sheetTop
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Capsule().fill(.white.opacity(0.35)).frame(width: 40, height: 5)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 9)
                    .padding(.bottom, 13)
                    .accessibilityHidden(true)
                Text(verbatim: "“\(now.quote)”")
                    .font(.title2.weight(.bold))
                    .lineLimit(page.open > 0.6 ? 1 : 3)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                StateLine(bug: now).padding(.top, 8)
                if case .ready(let recording, let playback) = load {
                    ScrubBar(playback: playback, events: recording.events).padding(.top, 6)
                }
            }
            .padding(.horizontal, 24)
            .contentShape(.rect)
            .gesture(pulling(page))

            VStack(spacing: 0) {
                TabStrip(tabs: BugTab.allCases, selection: $tab, title: { $0.title }, trouble: { trouble($0) })
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                content.frame(maxHeight: .infinity)
            }
            .opacity(1 - page.open * 1.6)
            .accessibilityHidden(page.open > 0.5)
        }
        .frame(width: page.full.width, height: max(0, tall), alignment: .top)
        .overlay(alignment: .bottom) {
            actions
                .padding(.bottom, page.safe.bottom)
                .opacity(1 - page.open * 1.6)
        }
        .background {
            Color.clear.glassEffect(.regular.tint(.black.opacity(0.5)), in: .rect(topLeadingRadius: 36, topTrailingRadius: 36, style: .continuous))
        }
        .clipShape(.rect(topLeadingRadius: 36, topTrailingRadius: 36, style: .continuous))
        .offset(y: page.sheetTop)
    }

    @ViewBuilder private var content: some View {
        switch load {
        case .waiting: LoadingLines()
        case .failed: Color.clear
        case .ready(let recording, let playback):
            BugTabContent(tab: tab, recording: recording, playback: playback, room: hasActions ? 104 : 30)
        }
    }

    private func trouble(_ tab: BugTab) -> Bool {
        guard case .ready(let recording, _) = load else { return false }
        switch tab {
        case .network: return recording.events.contains { $0.kind == .network && $0.isFailure }
        case .logs: return recording.events.contains { $0.kind != .network && $0.isFailure }
        default: return false
        }
    }

    private func pulling(_ page: Page) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { touch in pull = touch.translation.height / (page.full.height * 0.36) }
            .onEnded { touch in
                let going = wide + touch.predictedEndTranslation.height / (page.full.height * 0.36)
                settle(going > 0.5 ? 1 : 0)
            }
    }

    private func settle(_ end: CGFloat) {
        withAnimation(still ? .easeOut(duration: 0.15) : .snappy(duration: 0.38, extraBounce: 0.05)) {
            wide = end
            pull = 0
        }
    }

    // MARK: What to do with it

    private var hasActions: Bool { now.state == .fixed || now.state == .draft }

    @ViewBuilder private var actions: some View {
        if hasActions {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 12) {
                    if now.state == .fixed {
                        Button("Still broken") { model.record(again: now) }.buttonStyle(.side)
                        Button("Works") { act { if await model.works(now) { model.path = NavigationPath() } } }.buttonStyle(.main)
                    } else {
                        Button("Send") { act { await model.resend(now) } }.buttonStyle(.main)
                    }
                }
            }
            .disabled(working)
            .padding(.horizontal, 20)
            .padding(.top, 34)
            .padding(.bottom, 6)
            .background {
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                    .padding(.bottom, -60)
                    .allowsHitTesting(false)
            }
            .sensoryFeedback(.success, trigger: now.state) { $0 == .fixed && $1 == .done }
        }
    }

    private func act(_ work: @escaping () async -> Void) {
        working = true
        Task {
            await work()
            working = false
        }
    }

    private func open() async {
        load = .waiting
        image = await Thumbs.shared.still(for: bug.localID)
        do {
            let (recording, url) = try await model.store.recording(for: bug)
            let playback = Playback(url: url, duration: recording.bug.duration)
            withAnimation(.easeOut(duration: 0.3)) { load = .ready(recording, playback) }
            if image == nil { image = await Thumbs.shared.make(for: bug.localID, video: url, at: recording.moment) }
            playback.seek(to: min(recording.moment, playback.duration))
            await playback.load(timeline: false)
        } catch is CancellationError {
        } catch {
            withAnimation(.easeOut(duration: 0.3)) { load = .failed }
        }
    }
}

/// How far the fix is, in one line under his words.
struct StateLine: View {
    var bug: Bug

    var body: some View {
        switch bug.state {
        case .sent, .fixing:
            StepsBar(state: bug.state)
        case .fixed, .done:
            if let fix = bug.fix {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                        Text(fix.headline)
                        if let link = fix.pullRequest {
                            Spacer()
                            Link(destination: link) {
                                Image(systemName: "arrow.up.right.square").font(.title3).frame(width: 44, height: 28, alignment: .trailing)
                            }
                            .foregroundStyle(Color.quiet)
                            .accessibilityLabel("Pull request")
                        }
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.lime)
                    Text(verbatim: fix.summary).font(.callout).lineLimit(2).minimumScaleFactor(0.85)
                }
            } else {
                Label("Fixed", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.bold)).foregroundStyle(Color.lime)
            }
        case .sending:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Sending").font(.subheadline.weight(.semibold))
            }
        case .draft:
            Label("Not sent", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.trouble)
        }
    }
}

/// Sent, Fixing, Fixed.
struct StepsBar: View {
    var state: BugState
    private let steps: [BugState] = [.sent, .fixing, .fixed]
    private var reached: Int { steps.firstIndex(of: state) ?? (state == .done ? 2 : -1) }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().fill(index <= reached ? Color.lime : .white.opacity(0.24)).frame(height: 4)
                    Text(step.title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(index <= reached ? .white : Color.quiet)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .animation(.smooth, value: state)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue(Text(state.title))
    }
}
