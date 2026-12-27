import MothCore
import SwiftUI

/// Every bug there ever was: open ones on top, done ones by month. Search and the filter sit where the thumb is.
struct AllBugsView: View {
    @Environment(MothModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var filter: BugFilter
    @State private var text: String
    @State private var finding: Bool
    @State private var choosing: Bool

    init(filter: BugFilter = BugFilter(), text: String = "", finding: Bool = false, choosing: Bool = false) {
        _filter = State(initialValue: filter)
        _text = State(initialValue: text)
        _finding = State(initialValue: finding)
        _choosing = State(initialValue: choosing)
    }

    var body: some View {
        let found = filter.apply(to: model.bugs, finding: text)
        List {
            if filter.count > 0 {
                FilterChips(filter: $filter)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listSectionSeparator(.hidden)
            }
            ForEach(BugSection.split(found)) { section in
                Section {
                    ForEach(section.bugs, id: \.localID) { row($0) }
                } header: {
                    heading(section)
                }
                .listSectionSeparator(.hidden)
            }
        }
        // Grouped, so a heading scrolls away with its month and never lies over a row.
        .listStyle(.grouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .animation(still ? nil : .smooth(duration: 0.3), value: filter)
        .overlay { if found.isEmpty { nothing } }
        .background { Backdrop(image: model.bugs.first.flatMap { Stills.shared[$0]?.image }) }
        .foregroundStyle(.white)
        .navigationTitle("All bugs")
        .navigationBarTitleDisplayMode(.large)
        .toolbarVisibility(.visible, for: .navigationBar)
        .searchable(text: $text, isPresented: $finding, prompt: "Search bugs")
        .autocorrectionDisabled()
        .toolbar {
            ToolbarItem(placement: .bottomBar) { filterButton }
            ToolbarSpacer(.fixed, placement: .bottomBar)
            DefaultToolbarItem(kind: .search, placement: .bottomBar)
        }
        .sheet(isPresented: $choosing) { FilterSheet(filter: $filter, bugs: model.bugs, text: text) }
        .refreshable { await model.store.refresh() }
    }

    // MARK: Parts

    private func heading(_ section: BugSection) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            if let month = section.month { Text(verbatim: month.monthName) } else { Text("Open") }
            Text(section.bugs.count, format: .number).foregroundStyle(.white.opacity(0.55))
        }
        .font(.title3.weight(.bold))
        .foregroundStyle(.white)
        .textCase(nil)
        .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 6, trailing: 20))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func row(_ bug: Bug) -> some View {
        Group {
            if bug.state == .draft {
                // Never sent, so it can still be tidied: back to the editor.
                Button { model.edit(bug) } label: { BugRow(bug: bug) }
            } else {
                NavigationLink(value: Place.bug(bug)) { BugRow(bug: bug) }
            }
        }
        .navigationLinkIndicatorVisibility(.hidden)
        .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20))
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(.white.opacity(0.13))
        .swipeActions(allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) { model.removing = bug }
            Button("Rename", systemImage: "pencil") { model.renaming = bug }.tint(.gray)
        }
        .bugMenu(bug)
    }

    private var filterButton: some View {
        Button { choosing = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease")
                if filter.count > 0 { Text(filter.count, format: .number).monospacedDigit() }
            }
            .fontWeight(.bold)
            .foregroundStyle(filter.count > 0 ? .black : .white)
        }
        .filled(filter.count > 0)
        .accessibilityLabel("Filter")
        .accessibilityValue(filter.count > 0 ? Text("\(filter.count) on") : Text(verbatim: ""))
    }

    private var nothing: some View {
        VStack(spacing: 18) {
            Text("No bugs found").font(.title3.weight(.bold))
            if filter.count > 0 {
                Button("Clear filters") { filter = BugFilter(oldestFirst: filter.oldestFirst) }
                    .buttonStyle(.side)
                    .fixedSize()
            }
        }
        .foregroundStyle(.white)
    }
}

private extension View {
    /// White while something is being left out, plain glass otherwise.
    @ViewBuilder func filled(_ on: Bool) -> some View {
        if on { buttonStyle(.glassProminent).tint(.white) } else { self }
    }
}

/// What is being left out right now, each with an x.
struct FilterChips: View {
    @Binding var filter: BugFilter

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(filter.apps.sorted(), id: \.self) { app in
                    chip(Text(verbatim: app), app: app) { filter.apps.remove(app) }
                }
                ForEach(filter.spots.sorted(), id: \.self) { spot in
                    chip(Text(verbatim: spot.place), app: spot.app) { filter.spots.remove(spot) }
                }
                if filter.show != .all { chip(Text(filter.show.title)) { filter.show = .all } }
                if filter.when != .any { chip(Text(filter.when.title)) { filter.when = .any } }
            }
        }
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .padding(.vertical, 6)
    }

    private func chip(_ title: Text, app: String? = nil, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 8) {
                if let app { AppIcon(app: app, size: 22) }
                title.font(.subheadline.weight(.semibold)).lineLimit(1)
                Image(systemName: "xmark").font(.caption2.weight(.heavy)).foregroundStyle(Color.quiet)
            }
            .foregroundStyle(.white)
            .padding(.leading, app == nil ? 14 : 9)
            .padding(.trailing, 13)
            .frame(minHeight: 36)
            .glassEffect(.regular.interactive(), in: .capsule)
            // The chip looks small but the finger gets the full 44 points.
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint("Removes this filter")
        .accessibilityAddTraits(.isButton)
    }
}

extension BugFilter.Show {
    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .open: "Open"
        case .done: "Done"
        }
    }
}

extension BugFilter.When {
    var title: LocalizedStringKey {
        switch self {
        case .any: "Any time"
        case .week: "Last 7 days"
        case .month: "Last 30 days"
        case .quarter: "Last 90 days"
        }
    }
}
