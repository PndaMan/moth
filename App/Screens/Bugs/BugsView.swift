import MothCore
import SwiftUI

/// Stands in until Aidan picks the overview's design.
struct BugsView: View {
    @Environment(MothModel.self) private var model

    var body: some View {
        List {
            section("To check", model.bugs.filter { $0.state == .fixed })
            section("With Claude", model.bugs.filter { [.draft, .sending, .sent, .fixing].contains($0.state) })
            section("Done", model.bugs.filter { $0.state == .done })
        }
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle("Bugs")
        .toolbar {
            NavigationLink(value: Place.settings) { Label("Settings", systemImage: "slider.horizontal.3") }
        }
        .refreshable { await model.store.refresh() }
        .task { await model.store.refresh() }
        .safeAreaInset(edge: .bottom) {
            Button("Record", systemImage: "record.circle") { model.record() }
                .buttonStyle(.side)
                .fixedSize()
                .padding(.bottom, 6)
        }
    }

    @ViewBuilder private func section(_ title: LocalizedStringKey, _ bugs: [Bug]) -> some View {
        if !bugs.isEmpty {
            Section(title) {
                ForEach(bugs, id: \.localID) { bug in
                    NavigationLink(value: bug) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: bug.quote).font(.headline)
                            HStack {
                                Text(verbatim: bug.app)
                                Text(bug.state.title)
                            }
                            .font(.subheadline)
                            .foregroundStyle(Color.quiet)
                        }
                    }
                }
            }
        }
    }
}
