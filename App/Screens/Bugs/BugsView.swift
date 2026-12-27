import MothCore
import SwiftUI

/// Home. What is ready to check is big and in front, the rest sits smaller underneath.
struct BugsView: View {
    @Environment(MothModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var type
    @Namespace private var zoom
    /// Bugs on their way out after Works.
    @State private var working: Set<UUID> = []
    /// How tall the row of bugs being fixed came out. Its titles decide that.
    @State private var row: CGFloat = 190

    /// Whether the last problem is about the token, and not about the connection.
    private func needsToken(_ sentence: String) -> Bool {
        model.services.github.repo == nil || [GitHubError.signedOut, .noAccess].map(\.sentence).contains(sentence)
    }

    private var ready: [Bug] { model.bugs.filter { $0.state == .fixed } }
    private var fixing: [Bug] { model.bugs.filter { [.draft, .sending, .sent, .fixing].contains($0.state) } }
    private var done: [Bug] { model.bugs.filter { $0.state == .done } }

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Text("Bugs")
                        .font(.largeTitle.weight(.heavy))
                        .frame(minHeight: 48)
                        .padding(.leading, 20)
                        .padding(.trailing, 144)
                        .accessibilityAddTraits(.isHeader)
                    if let problem = model.services.problem() { trouble(problem) }
                    if !ready.isEmpty { check(space.size) }
                    if !fixing.isEmpty { inWork(space.size) }
                    if !done.isEmpty { closed(space.size) }
                }
                .padding(.top, 4)
                .padding(.bottom, 100)
                .animation(still ? .easeOut(duration: 0.2) : .smooth(duration: 0.42), value: model.bugs)
            }
            .scrollIndicators(.hidden)
            .refreshable { await model.store.refresh() }
        }
        .overlay { if model.bugs.isEmpty { NoBugs() } }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 10) {
                if !model.bugs.isEmpty { corner("magnifyingglass", "Search", .search) }
                corner("slider.horizontal.3", "Settings", .settings)
            }
            .padding(.trailing, 20)
            .padding(.top, 4)
        }
        .overlay(alignment: .bottom) {
            RecordButton()
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .padding(.top, 50)
                .background {
                    LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
        }
        .background { Backdrop(image: (ready.first ?? fixing.first ?? done.first).flatMap { Stills.shared[$0]?.image }) }
        // Renaming brings up the keyboard. The cards behind it keep their size.
        .ignoresSafeArea(.keyboard)
        .foregroundStyle(.white)
        .toolbarVisibility(.hidden, for: .navigationBar)
        .navigationDestination(for: Bug.self) { bug in
            BugPage(bug: bug).navigationTransition(.zoom(sourceID: bug.localID, in: zoom))
        }
        .task { await model.store.refresh() }
        .sensoryFeedback(.success, trigger: done.count) { $1 > $0 }
    }

    private func corner(_ symbol: String, _ label: LocalizedStringKey, _ place: Place) -> some View {
        NavigationLink(value: place) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 48, height: 48)
                .contentShape(.circle)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// GitHub didn't answer. The bugs below are the ones from last time.
    private func trouble(_ sentence: String) -> some View {
        Button {
            if needsToken(sentence) { model.connecting = true } else { Task { await model.store.refresh() } }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.trouble)
                Text(verbatim: sentence).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: needsToken(sentence) ? "chevron.right" : "arrow.clockwise").font(.subheadline.weight(.bold)).foregroundStyle(Color.quiet)
            }
            .font(.callout.weight(.semibold))
            .padding(.horizontal, 18)
            .frame(minHeight: 52)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.vertical, -10)
    }

    // MARK: Ready to check

    /// How tall a card to check is at least. A little less than it could be when that lets the second row end above the
    /// Record button before he scrolls: the title, the headings and the gaps take 188, the button and some air 80.
    private func card(_ page: CGFloat) -> CGFloat {
        fixing.isEmpty || type.isAccessibilitySize ? 398 : min(398, max(240, page - 188 - 80 - row))
    }

    private func check(_ page: CGSize) -> some View {
        let width = page.width
        return Shelf(title: "Ready to check", count: ready.count, snaps: true) {
            ForEach(ready, id: \.localID) { bug in
                CheckCard(bug: bug, height: card(page.height), busy: working.contains(bug.localID)) {
                    working.insert(bug.localID)
                    Task {
                        _ = await model.works(bug)
                        working.remove(bug.localID)
                    }
                }
                .frame(width: ready.count > 1 ? width - 68 : width - 40)
                .matchedTransitionSource(id: bug.localID, in: zoom) { $0.clipShape(.rect(cornerRadius: 34, style: .continuous)) }
                .transition(.asymmetric(insertion: .opacity, removal: still ? .opacity : .move(edge: .top).combined(with: .scale(scale: 0.7)).combined(with: .opacity)))
            }
        }
    }

    // MARK: The rest

    private func inWork(_ page: CGSize) -> some View {
        let big = ready.isEmpty
        return Shelf(title: "Being fixed", count: fixing.count) {
            ForEach(fixing, id: \.localID) { bug in
                tile(bug, size: big ? CGSize(width: 206, height: 276) : CGSize(width: 156, height: 176), page: page,
                     font: big ? .title3.weight(.bold) : .callout.weight(.bold), icon: big ? 42 : 32)
            }
        } tall: { row = $0 }
    }

    /// The last few. The heading leads to all of them.
    private func closed(_ page: CGSize) -> some View {
        Shelf(title: "Done", count: done.count, more: .done) {
            ForEach(done.prefix(8), id: \.localID) { bug in
                tile(bug, size: CGSize(width: 140, height: 152), page: page, font: .subheadline.weight(.bold), icon: 26)
            }
        }
    }

    /// At the largest type sizes a tile gets nearly the whole width, or its words would break in half.
    private func tile(_ bug: Bug, size: CGSize, page: CGSize, font: Font, icon: CGFloat) -> some View {
        Group {
            if bug.state == .draft {
                // Never sent, so it can still be tidied: back to the editor.
                Button { model.edit(bug) } label: { BugTile(bug: bug, height: size.height, font: font, icon: icon) }
                    .overlay(alignment: .top) { again(bug).padding(10) }
            } else {
                NavigationLink(value: bug) { BugTile(bug: bug, height: size.height, font: font, icon: icon) }
            }
        }
        .buttonStyle(PressStyle())
        .frame(width: type.isAccessibilitySize ? page.width - 68 : type.isRoomy ? max(210, size.width) : size.width)
        .frame(maxHeight: .infinity)
        .bugMenu(bug)
        .matchedTransitionSource(id: bug.localID, in: zoom) { $0.clipShape(.rect(cornerRadius: 24, style: .continuous)) }
    }

    private func again(_ bug: Bug) -> some View {
        Button {
            working.insert(bug.localID)
            Task {
                await model.resend(bug)
                working.remove(bug.localID)
            }
        } label: {
            Label("Try again", systemImage: "arrow.clockwise")
                .font(.footnote.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(Color.record, in: .capsule)
        }
        .disabled(working.contains(bug.localID))
        .accessibilityHint("Not sent")
    }
}

/// A heading, how many, and a row to swipe through. Everything in the row is as tall as the tallest.
private struct Shelf<Content: View>: View {
    var title: LocalizedStringKey
    var count: Int
    var snaps = false
    /// Where the heading leads, if there is more than the row shows.
    var more: Place?
    @ViewBuilder var content: Content
    var tall: (CGFloat) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let more {
                NavigationLink(value: more) {
                    HStack {
                        heading
                        Spacer(minLength: 12)
                        Image(systemName: "chevron.right").font(.headline.weight(.bold)).foregroundStyle(.white.opacity(0.55))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits([.isHeader, .isButton])
            } else {
                heading
                    .padding(.horizontal, 20)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 10) { content }
                    .fixedSize(horizontal: false, vertical: true)
                    .scrollTargetLayout(isEnabled: snaps)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall($0) }
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .automatic))
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private var heading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(title)
            Text(count, format: .number)
                .foregroundStyle(.white.opacity(0.55))
                .contentTransition(.numericText(value: Double(count)))
        }
        .font(.title2.weight(.bold))
    }
}

/// A fixed bug: the video, its title, and the only question left.
private struct CheckCard: View {
    @Environment(MothModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    var bug: Bug
    var height: CGFloat
    var busy: Bool
    var works: () -> Void

    var body: some View {
        NavigationLink(value: bug) {
            VStack(spacing: 0) {
                // On a short iPhone the picture gives way, so the row below still shows its titles.
                Spacer(minLength: height < 300 ? 40 : 110)
                words
                    .padding(.horizontal, 16)
                    .padding(.top, 60)
                    // Room for the two buttons, which lie on top.
                    .padding(.bottom, 86)
                    .background { Shade(solid: 0.3) }
            }
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: .infinity)
            .background { BugPicture(bug: bug, place: 0.31, moves: true) }
            .clipShape(.rect(cornerRadius: 34, style: .continuous))
            .contentShape(.rect(cornerRadius: 34, style: .continuous))
        }
        .buttonStyle(PressStyle(scale: 0.99))
        .overlay(alignment: .bottom) {
            HStack(spacing: 10) {
                Button("Still broken") { model.record(again: bug) }.buttonStyle(CardButtonStyle())
                Button("Works", action: works).buttonStyle(CardButtonStyle(main: true))
            }
            .disabled(busy)
            .padding(16)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .bugMenu(bug)
        .accessibilityElement(children: .contain)
    }

    private var words: some View {
        let layout = type.isRoomy
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 10)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 14))
        return layout {
            BugTitle(bug).font(.title2.weight(.bold))
            AppIcon(app: bug.app, size: 50)
        }
    }
}

/// Darkens a picture under white words, however many lines they take.
private struct Shade: View {
    /// How far down it is dark enough to read on.
    var solid: CGFloat
    var body: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.78), location: solid),
                               .init(color: .black.opacity(0.9), location: 1)], startPoint: .top, endPoint: .bottom)
    }
}

/// Buttons on a video card. Solid, because glass on glass turns to mud.
struct CardButtonStyle: ButtonStyle {
    var main = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(main ? Color.limeInk : .white)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(main ? AnyShapeStyle(Color.lime) : AnyShapeStyle(.white.opacity(0.2)), in: .capsule)
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

struct PressStyle: ButtonStyle {
    var scale = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

/// A bug that needs nothing from him right now.
private struct BugTile: View {
    @Environment(MothModel.self) private var model
    var bug: Bug
    /// At least this tall. More when the title needs it.
    var height: CGFloat
    var font: Font
    var icon: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 46)
            // The title has the whole width, so ordinary long words fit on a line.
            VStack(alignment: .leading, spacing: 7) {
                BugTitle(bug).font(font)
                HStack(spacing: 6) {
                    Text(verbatim: bug.recordedAt.day).font(.caption.weight(.medium)).foregroundStyle(Color.quiet).lineLimit(1)
                    Spacer(minLength: 0)
                    AppIcon(app: bug.app, size: icon)
                }
            }
            .padding(.horizontal, 11)
            .padding(.top, 34)
            .padding(.bottom, 11)
            .background { Shade(solid: 0.32) }
        }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: .infinity)
        .background { BugPicture(bug: bug, place: 0.26) }
        .overlay(alignment: .topTrailing) { mark.padding(10) }
        .clipShape(.rect(cornerRadius: 24, style: .continuous))
        .contentShape(.rect(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(bug.name), \(bug.app)"))
        .accessibilityValue(bug.state == .draft || bug.state == .sending ? Text(bug.state.title) : Text(verbatim: ""))
    }

    /// Only an upload on its way needs a sign.
    @ViewBuilder private var mark: some View {
        if bug.state == .sending {
            let part = model.services.progress(bug) ?? 0
            Circle().stroke(.white.opacity(0.25), lineWidth: 4)
                .overlay { Circle().trim(from: 0, to: max(0.04, part)).stroke(Color.lime, style: .init(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)) }
                .frame(width: 20, height: 20)
                .padding(7)
                .background(.black.opacity(0.6), in: .circle)
                .animation(.smooth, value: part)
        }
    }
}

struct RecordButton: View {
    @Environment(MothModel.self) private var model

    var body: some View {
        Button { model.record() } label: {
            HStack(spacing: 12) {
                Circle().fill(Color.record).padding(3).overlay(Circle().strokeBorder(.white, lineWidth: 3)).frame(width: 26, height: 26)
                Text("Record").font(.title3.weight(.bold))
            }
            .padding(.horizontal, 26)
            .frame(minHeight: 60)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Record")
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Nothing recorded yet.
private struct NoBugs: View {
    var body: some View {
        VStack(spacing: 20) {
            RestingMoth(size: 112)
            Text("No bugs").font(.title2.weight(.bold))
        }
        .padding(.bottom, 40)
        .accessibilityElement(children: .combine)
        .allowsHitTesting(false)
    }
}
