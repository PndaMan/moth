import MothCore
import SwiftUI

/// Everything the list can be narrowed by. The list behind it changes with every tap, and the button says how many are left.
struct FilterSheet: View {
    @Binding var filter: BugFilter
    var bugs: [Bug]
    var text: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type

    private var found: Int { filter.apply(to: bugs, finding: text).count }

    var body: some View {
        NavigationStack {
            Form {
                Section("App") { apps }
                Section("Show") {
                    Picker("Show", selection: $filter.show) {
                        ForEach(BugFilter.Show.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                Section {
                    if !filter.spots(in: bugs).isEmpty {
                        NavigationLink {
                            SpotList(filter: $filter, bugs: bugs, text: text)
                        } label: {
                            LabeledContent("Screen") { spotNames }
                        }
                    }
                    Picker("When", selection: $filter.when) {
                        ForEach(BugFilter.When.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Sort", selection: $filter.oldestFirst) {
                        Text("Newest first").tag(false)
                        Text("Oldest first").tag(true)
                    }
                }
                .tint(Color.quiet)
            }
            .listSectionSpacing(.compact)
            .contentMargins(.top, 8, for: .scrollContent)
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Reset") { filter = BugFilter() }.disabled(filter == BugFilter())
                }
            }
        }
        // Outside the stack, so it stays while a screen is being picked.
        .safeAreaBar(edge: .bottom) { show }
        .presentationDetents(type.isAccessibilitySize ? [.large] : [.height(596), .large])
        .sensoryFeedback(.selection, trigger: filter)
        .tint(.white)
        .preferredColorScheme(.dark)
    }

    private var show: some View {
        Button { dismiss() } label: {
            switch found {
            case 0: Text("No bugs found")
            case 1: Text("Show 1 bug")
            default: Text("Show \(found) bugs").contentTransition(.numericText(value: Double(found)))
            }
        }
        .buttonStyle(MainOrSide(main: found > 0))
        .animation(.snappy(duration: 0.25), value: found)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    // MARK: Apps

    /// The ones with a bug, the most first.
    private var names: [String] {
        Dictionary(grouping: bugs, by: \.app).sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.map(\.key)
    }

    /// How many bugs an app has, with everything else as it's set now.
    private func count(_ app: String) -> Int {
        var only = filter
        only.apps = [app]
        return only.apply(to: bugs, finding: text).count
    }

    @ViewBuilder private var apps: some View {
        if type.isAccessibilitySize {
            ForEach(names, id: \.self) { app in
                CheckRow(on: filter.apps.contains(app), count: count(app)) { toggle(app) } label: {
                    AppIcon(app: app, size: 44)
                    Text(verbatim: app).lineLimit(1).minimumScaleFactor(0.5)
                }
            }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 6)], spacing: 14) {
                ForEach(names, id: \.self) { app in
                    AppPick(app: app, count: count(app), on: filter.apps.contains(app), dim: !filter.apps.isEmpty) { toggle(app) }
                }
            }
            .padding(.top, 4)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    private func toggle(_ app: String) {
        withAnimation(.snappy(duration: 0.2)) {
            if filter.apps.remove(app) == nil { filter.apps.insert(app) }
        }
    }

    private var spotNames: Text {
        switch filter.spots.count {
        case 0: Text("Any")
        case 1: Text(verbatim: filter.spots.first!.place)
        default: Text(filter.spots.count, format: .number)
        }
    }
}

private struct MainOrSide: ButtonStyle {
    var main: Bool
    func makeBody(configuration: Configuration) -> some View {
        if main { MainButtonStyle().makeBody(configuration: configuration) } else { SideButtonStyle().makeBody(configuration: configuration) }
    }
}

/// An app's icon to tap, with how many bugs it would leave.
private struct AppPick: View {
    var app: String
    var count: Int
    var on: Bool
    /// Another one is picked and this one isn't.
    var dim: Bool
    var tap: () -> Void

    var body: some View {
        Button(action: tap) {
            VStack(spacing: 7) {
                AppIcon(app: app, size: 58)
                    .padding(5)
                    .overlay {
                        RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(.white, lineWidth: 3).opacity(on ? 1 : 0)
                    }
                    .overlay(alignment: .topTrailing) {
                        if on {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 22, weight: .bold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.black, .white)
                                .offset(x: 6, y: -6)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                VStack(spacing: 1) {
                    Text(verbatim: app).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(count, format: .number).font(.footnote).foregroundStyle(Color.quiet).contentTransition(.numericText())
                }
            }
            .foregroundStyle(.white)
            .opacity(on || !(dim || count == 0) ? 1 : 0.55)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle(scale: 0.94))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: app))
        .accessibilityValue(Text(count, format: .number))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// A line to tick, as in iOS settings.
private struct CheckRow<Label: View>: View {
    var on: Bool
    var count: Int
    var tap: () -> Void
    @ViewBuilder var label: Label
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Button(action: tap) {
            HStack(spacing: 14) {
                // At the largest sizes the count goes, or the name would have no room.
                label
                Spacer(minLength: 0)
                if type < .accessibility3 { Text(count, format: .number).foregroundStyle(Color.quiet) }
                Image(systemName: "checkmark").fontWeight(.bold).opacity(on ? 1 : 0)
            }
            .foregroundStyle(.white)
            .contentShape(.rect)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The screens of his apps that a bug was on.
struct SpotList: View {
    @Binding var filter: BugFilter
    var bugs: [Bug]
    var text: String

    var body: some View {
        let spots = Dictionary(grouping: filter.spots(in: bugs), by: \.app)
        List {
            ForEach(spots.keys.sorted(), id: \.self) { app in
                Section {
                    ForEach(spots[app] ?? [], id: \.self) { spot in
                        CheckRow(on: filter.spots.contains(spot), count: count(spot)) {
                            if filter.spots.remove(spot) == nil { filter.spots.insert(spot) }
                        } label: {
                            Text(verbatim: spot.place).multilineTextAlignment(.leading)
                        }
                    }
                } header: {
                    HStack(spacing: 8) {
                        AppIcon(app: app, size: 22).accessibilityHidden(true)
                        Text(verbatim: app).textCase(nil)
                    }
                }
            }
        }
        .navigationTitle("Screen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func count(_ spot: BugFilter.Spot) -> Int {
        var only = filter
        only.spots = [spot]
        return only.apply(to: bugs, finding: text).count
    }
}
