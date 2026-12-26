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
                        .padding(.trailing, 84)
                        .accessibilityAddTraits(.isHeader)
                    if let problem = model.services.problem() { trouble(problem) }
                    if !ready.isEmpty { check(space.size) }
                    if !fixing.isEmpty { inWork(space.size) }
                    if !done.isEmpty { closed }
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
            NavigationLink(value: Place.settings) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .contentShape(.circle)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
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
        .foregroundStyle(.white)
        .toolbarVisibility(.hidden, for: .navigationBar)
        .navigationDestination(for: Bug.self) { bug in
            BugPage(bug: bug).navigationTransition(.zoom(sourceID: bug.localID, in: zoom))
        }
        .task { await model.store.refresh() }
        .sensoryFeedback(.success, trigger: done.count) { $1 > $0 }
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

    /// How tall the first two rows are, so that the second one's words end above the Record button before he scrolls.
    /// A small phone or large type has no room for that, and there the page simply scrolls.
    private func heights(_ page: CGFloat) -> (card: CGFloat, tile: CGFloat) {
        // The title, two headings and the gaps take 188, the button at the bottom and a little air 80.
        let room = page - 188 - 80
        guard type <= .xLarge, room >= 480 else { return (398, 204) }
        let tile = min(204, max(180, room - 398))
        return (min(398, room - tile), tile)
    }

    private func check(_ page: CGSize) -> some View {
        let width = page.width
        return Shelf(title: "Ready to check", count: ready.count, snaps: true) {
            ForEach(ready, id: \.localID) { bug in
                CheckCard(bug: bug, height: heights(page.height).card, busy: working.contains(bug.localID)) {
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
                tile(bug, size: big ? CGSize(width: 206, height: 276) : CGSize(width: 156, height: heights(page.height).tile),
                     font: big ? .title3.weight(.bold) : .callout.weight(.bold), icon: big ? 42 : 32)
            }
        }
    }

    private var closed: some View {
        Shelf(title: "Done", count: done.count) {
            ForEach(done, id: \.localID) { bug in
                tile(bug, size: CGSize(width: 124, height: 152), font: .footnote.weight(.bold), icon: 26)
            }
        }
    }

    private func tile(_ bug: Bug, size: CGSize, font: Font, icon: CGFloat) -> some View {
        Group {
            if bug.state == .draft {
                // Never sent, so it can still be tidied: back to the editor.
                Button { model.edit(bug) } label: { BugTile(bug: bug, font: font, icon: icon) }
                    .overlay(alignment: .top) { again(bug).padding(10) }
            } else {
                NavigationLink(value: bug) { BugTile(bug: bug, font: font, icon: icon) }
            }
        }
        .buttonStyle(PressStyle())
        .frame(width: size.width, height: size.height)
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

/// A heading, how many, and a row to swipe through.
private struct Shelf<Content: View>: View {
    var title: LocalizedStringKey
    var count: Int
    var snaps = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(title)
                Text(count, format: .number)
                    .foregroundStyle(.white.opacity(0.55))
                    .contentTransition(.numericText(value: Double(count)))
            }
            .font(.title2.weight(.bold))
            .padding(.horizontal, 20)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) { content }.scrollTargetLayout(isEnabled: snaps)
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .automatic))
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}

/// A fixed bug: the video, his words, and the only question left.
private struct CheckCard: View {
    @Environment(MothModel.self) private var model
    var bug: Bug
    var height: CGFloat
    var busy: Bool
    var works: () -> Void

    var body: some View {
        NavigationLink(value: bug) {
            BugPicture(bug: bug, place: 0.31, moves: true)
                .frame(height: height)
                .overlay(alignment: .bottom) {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.8), location: 0.45),
                                           .init(color: .black.opacity(0.9), location: 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: height * 0.65)
                }
                .overlay(alignment: .bottom) {
                    HStack(alignment: .bottom, spacing: 14) {
                        Text(verbatim: bug.headline)
                            .font(.title2.weight(.bold))
                            .multilineTextAlignment(.leading)
                            .lineLimit(4)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        AppIcon(app: bug.app, size: 50)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 86)
                }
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
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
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
    var font: Font
    var icon: CGFloat

    var body: some View {
        BugPicture(bug: bug)
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.8), location: 0.72),
                                       .init(color: .black.opacity(0.9), location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottom) {
                HStack(alignment: .bottom, spacing: 8) {
                    Text(verbatim: bug.headline)
                        .font(font)
                        .multilineTextAlignment(.leading)
                        .lineLimit(5)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    AppIcon(app: bug.app, size: icon)
                }
                .padding(11)
            }
            .overlay(alignment: .topTrailing) { mark.padding(10) }
            // The tile keeps its size, so its words can only grow so far. The page behind it grows all the way.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .clipShape(.rect(cornerRadius: 24, style: .continuous))
            .contentShape(.rect(cornerRadius: 24, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: "\(bug.headline), \(bug.app)"))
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
