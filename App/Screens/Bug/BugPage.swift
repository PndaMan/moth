import MothCore
import SwiftUI

/// One bug, up close: what it looked like, what changed, and everything that happened, tied to the video's clock.
struct BugPage: View {
    @Environment(MothModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    let bug: Bug

    private enum Load { case waiting, ready(Recording, Playback), failed }

    @State private var load = Load.waiting
    @State private var after: UIImage?
    @State private var tab: BugTab
    @State private var full: Bool
    @State private var scrolled: CGFloat = 0
    @State private var look = 0
    @State private var working = false

    /// Opens scrolled down. Only for pictures.
    private let atEnd: Bool

    init(bug: Bug, tab: BugTab = .voice, full: Bool = false, atEnd: Bool = false) {
        self.bug = bug
        self.atEnd = atEnd
        _tab = State(initialValue: tab)
        _full = State(initialValue: full)
    }

    /// The live version: a fix can land while the page is open.
    private var now: Bug { model.store.bugs.first { $0.localID == bug.localID } ?? bug }
    private var picture: Still? { Stills.shared[bug] }

    var body: some View {
        GeometryReader { space in
            let safe = space.safeAreaInsets
            let whole = space.size.height + safe.top + safe.bottom
            // The video keeps a strip at the top however far you scroll, so a tapped line always has something to move.
            let rest = min(whole * 0.585, 540), least = safe.top + 150
            let height = full ? whole : max(least, rest - scrolled)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    media(height: height, small: full ? 0 : min(1, max(0, scrolled / (rest - least))))
                        .frame(height: height)
                        .clipShape(.rect(bottomLeadingRadius: full ? 0 : 38, bottomTrailingRadius: full ? 0 : 38, style: .continuous))
                        .padding(.bottom, full ? 0 : max(0, rest - height))
                        .offset(y: full ? 0 : scrolled)
                        .zIndex(1)
                    page
                        .padding(.top, 20)
                        .padding(.bottom, hasActions ? 110 : 40)
                        .opacity(full ? 0 : 1)
                        .accessibilityHidden(full)
                }
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(full)
            .defaultScrollAnchor(atEnd ? .bottom : .top)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, new in
                scrolled = new
            }
            .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) { actions.opacity(full ? 0 : 1).allowsHitTesting(!full) }
        .foregroundStyle(.white)
        .background { Backdrop(image: picture?.image) }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarVisibility(full ? .hidden : .automatic, for: .navigationBar)
        .statusBarHidden(full)
        .task { await open() }
        .task(id: now.fix) { await findAfter() }
        .onDisappear {
            if case .ready(_, let playback) = load { playback.close() }
            Sound.quiet()
        }
        .sensoryFeedback(.success, trigger: now.state) { $0 == .fixed && $1 == .done }
    }

    // MARK: Video

    @ViewBuilder private func media(height: CGFloat, small: CGFloat) -> some View {
        switch load {
        case .waiting:
            BugPicture(bug: bug, place: 0.58)
                .overlay { ProgressView().controlSize(.large).tint(.white).frame(width: 76, height: 76).glassEffect(.regular, in: .circle) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Loading")
        case .failed:
            BugPicture(bug: bug, place: 0.58)
                .overlay(.black.opacity(0.45))
                .overlay {
                    Button { Task { await open() } } label: { Label("Try again", systemImage: "arrow.clockwise") }
                        .buttonStyle(.side)
                        .fixedSize()
                }
        case .ready(let recording, let playback):
            BugMedia(playback: playback, edit: recording.edit, after: after, focus: picture?.focus ?? Still.middle,
                     events: recording.events, wide: full ? 1 : 0, small: small, look: look) {
                withAnimation(still ? .easeOut(duration: 0.15) : .smooth(duration: 0.4)) { full.toggle() }
            }
            .transition(.opacity)
        }
    }

    // MARK: Under it

    private var page: some View {
        VStack(alignment: .leading, spacing: 24) {
            FixWords(bug: now).padding(.horizontal, 20)
            VStack(spacing: 4) {
                TabStrip(tabs: BugTab.allCases, selection: $tab, title: { $0.title }, trouble: { trouble($0) })
                    .padding(.horizontal, 16)
                switch load {
                case .waiting: LoadingLines().padding(.horizontal, 20)
                case .failed: EmptyView()
                case .ready(let recording, let playback):
                    BugTabContent(tab: tab, recording: recording, bug: now, playback: playback) { time in
                        playback.pause()
                        playback.seek(to: time)
                        look += 1
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    private func trouble(_ tab: BugTab) -> Bool {
        guard case .ready(let recording, _) = load else { return false }
        return switch tab {
        case .network: recording.events.contains { $0.kind == .network && $0.isFailure }
        case .logs: recording.events.contains { $0.kind != .network && $0.isFailure }
        default: false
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
                        Button("Try again") { act { await model.resend(now) } }.buttonStyle(.main)
                    }
                }
            }
            .disabled(working)
            .padding(.horizontal, 20)
            .padding(.top, 44)
            .padding(.bottom, 8)
            .background {
                LinearGradient(colors: [.clear, .black.opacity(0.92)], startPoint: .top, endPoint: .init(x: 0.5, y: 0.45))
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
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
        do {
            let (recording, url) = try await model.store.recording(for: bug)
            await Stills.shared.find(bug, in: model.store)
            let playback = Playback(url: url, duration: recording.bug.duration)
            playback.seek(to: min(recording.moment, playback.duration))
            withAnimation(.easeOut(duration: 0.3)) { load = .ready(recording, playback) }
            await playback.load(timeline: false)
        } catch is CancellationError {
        } catch {
            withAnimation(.easeOut(duration: 0.3)) { load = .failed }
        }
    }

    private func findAfter() async {
        guard now.fix?.after != nil, let url = await model.services.after(now), let found = UIImage(contentsOfFile: url.path) else {
            after = nil
            return
        }
        let ready = await found.byPreparingForDisplay() ?? found
        withAnimation(.easeOut(duration: 0.3)) { after = ready }
    }
}

/// His words, and under them what changed. While it's still being fixed: what broke it, once that is known.
struct FixWords: View {
    var bug: Bug

    private var answer: String? {
        [bug.fix?.summary, bug.fix?.cause].compactMap(\.self).first { !$0.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 14) {
                Text(verbatim: bug.headline)
                    .font(answer == nil ? .title2.weight(.bold) : .body)
                    .foregroundStyle(answer == nil ? .white : .white.opacity(0.72))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                AppIcon(app: bug.app, size: 44)
            }
            if let answer {
                Text(verbatim: answer).font(.title2.weight(.bold))
            }
            if bug.state == .draft {
                Label("Not sent", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(Color.trouble)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
