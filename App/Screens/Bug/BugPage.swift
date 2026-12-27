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
    /// The title is being typed.
    @FocusState private var naming: Bool
    @Environment(\.dismiss) private var dismiss

    /// Opens scrolled down. Only for pictures.
    private let atEnd: Bool
    private let startNaming: Bool

    init(bug: Bug, tab: BugTab = .voice, full: Bool = false, atEnd: Bool = false, naming: Bool = false) {
        startNaming = naming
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
        .overlay(alignment: .bottom) { if !naming { actions.opacity(full ? 0 : 1).allowsHitTesting(!full) } }
        .foregroundStyle(.white)
        .background { Backdrop(image: picture?.image) }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarVisibility(full ? .hidden : .automatic, for: .navigationBar)
        .statusBarHidden(full)
        .task { await open() }
        .task { if startNaming { naming = true } }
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
            BugHead(bug: now, naming: $naming, play: said).padding(.horizontal, 20)
            if let before { HappenedBefore(bug: before).padding(.horizontal, 20) }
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

    /// Plays his words from where he says what broke. nil until the video is here.
    private var said: (() -> Void)? {
        guard case .ready(let recording, let playback) = load else { return nil }
        let quote = recording.bug.quote
        let start = Phrase.split(recording.words).first { quote.localizedCaseInsensitiveContains($0.text) }?.start ?? 0
        return {
            look += 1
            playback.seek(to: max(0, start - 0.2))
            playback.play()
        }
    }

    /// The older bug with the same cause or in the same spot.
    private var before: Bug? {
        now.fix?.before.flatMap { number in model.store.bugs.first { $0.id == number } }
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
                        Button("Works") { act { if await model.works(now) { dismiss() } } }.buttonStyle(.main)
                    } else {
                        Button("Try again") { act { await model.resend(now) } }.buttonStyle(.main)
                    }
                }
            }
            .disabled(working)
            // They stay in place over the page, so they stop growing before their words no longer fit.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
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

/// What broke, his own words for it, and what changed. The title is a field: tap it and type.
private struct BugHead: View {
    @Environment(MothModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    var bug: Bug
    var naming: FocusState<Bool>.Binding
    var play: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            let layout = type.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
            layout {
                VStack(alignment: .leading, spacing: 5) {
                    TitleField(bug: bug, naming: naming)
                    Text(verbatim: [bug.place, bug.recordedAt.day].compactMap(\.self).joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(Color.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                AppIcon(app: bug.app, size: 48)
            }
            if let spoken = bug.spoken {
                HStack(spacing: 14) {
                    Button { play?() } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color.limeInk)
                            .frame(width: 44, height: 44)
                            .background(Color.lime, in: .circle)
                            .contentShape(.circle)
                    }
                    .buttonStyle(PressStyle(scale: 0.92))
                    .disabled(play == nil)
                    .opacity(play == nil ? 0.4 : 1)
                    .accessibilityLabel("Play your words")
                    Text(verbatim: spoken).font(.body).foregroundStyle(.white.opacity(0.85)).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let summary = bug.fix?.summary, !summary.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "checkmark").font(.headline.weight(.heavy)).foregroundStyle(Color.lime).accessibilityLabel("Fixed")
                    Text(verbatim: summary).font(.title3.weight(.semibold))
                }
            } else if let cause = bug.fix?.cause, !cause.isEmpty {
                Text(verbatim: cause).font(.title3.weight(.semibold))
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

/// The title, changed right where it stands.
private struct TitleField: View {
    @Environment(MothModel.self) private var model
    var bug: Bug
    var naming: FocusState<Bool>.Binding
    @State private var text = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            TextField("Title", text: $text, axis: .vertical)
                .font(.title2.weight(.bold))
                .focused(naming)
                .submitLabel(.done)
                .titleLimit($text)
                .accessibilityAddTraits(.isHeader)
                // Return ends the typing. It never becomes a second line.
                .onChange(of: text) { _, new in
                    guard new.contains(where: \.isNewline) else { return }
                    text = new.split(whereSeparator: \.isNewline).joined(separator: " ")
                    naming.wrappedValue = false
                }
            if naming.wrappedValue {
                Text(verbatim: "\(text.count)/\(Title.longest)").font(.footnote.monospacedDigit()).foregroundStyle(Color.quiet)
            } else {
                Button { naming.wrappedValue = true } label: {
                    Image(systemName: "pencil").font(.body.weight(.semibold)).foregroundStyle(Color.quiet)
                        .frame(width: 32, height: 32).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Rename")
            }
        }
        .onChange(of: bug.name, initial: true) { _, name in if !naming.wrappedValue { text = name } }
        .onChange(of: naming.wrappedValue) { _, typing in
            guard !typing else { return }
            // Emptied means never mind.
            if text.trimmed.isEmpty { text = bug.name } else if text.trimmed != bug.name { model.rename(bug, to: text) }
        }
    }
}

/// The same trouble, some time ago.
private struct HappenedBefore: View {
    var bug: Bug

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text("Happened before")
            } icon: {
                Image(systemName: "arrow.counterclockwise").foregroundStyle(.orange)
            }
            .font(.headline)
            NavigationLink(value: Place.bug(bug)) {
                BugRow(bug: bug, showsApp: false)
                    .padding(.vertical, 10)
                    .padding(.leading, 10)
                    .padding(.trailing, 16)
                    .glassCard(radius: 24)
            }
            .buttonStyle(PressStyle(scale: 0.98))
        }
    }
}
