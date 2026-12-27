import MothCore
import SwiftUI

/// Renaming and deleting a bug, the same from every card, tile and row. Sits once at the root of the app.
struct BugActions: ViewModifier {
    @Bindable var model: MothModel
    @State private var title = ""

    func body(content: Content) -> some View {
        content
            // Out here, because an alert ignores what hangs on its field.
            .titleLimit($title)
            .alert("Rename", isPresented: Binding(get: { model.renaming != nil }, set: { if !$0 { model.renaming = nil } }), presenting: model.renaming) { bug in
                TextField("Title", text: $title)
                Button("Cancel", role: .cancel) {}
                Button("Save") { model.rename(bug, to: title) }.disabled(title.trimmed.isEmpty)
            }
            .onChange(of: model.renaming) { _, bug in if let bug { title = bug.name } }
            .alert("Delete this bug?", isPresented: Binding(get: { model.removing != nil }, set: { if !$0 { model.removing = nil } }), presenting: model.removing) { bug in
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) { model.remove(bug) }
            } message: { bug in
                Text(verbatim: bug.headline)
            }
    }
}

extension View {
    /// Hold a bug to rename or delete it.
    func bugMenu(_ bug: Bug) -> some View { modifier(BugMenu(bug: bug)) }

    /// Stops at the longest title there may be, so it always fits everywhere.
    func titleLimit(_ text: Binding<String>) -> some View {
        onChange(of: text.wrappedValue) { _, new in
            if new.count > Title.longest { text.wrappedValue = String(new.prefix(Title.longest)) }
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

private struct BugMenu: ViewModifier {
    @Environment(MothModel.self) private var model
    var bug: Bug

    func body(content: Content) -> some View {
        content.contextMenu {
            Button("Rename", systemImage: "pencil") { model.renaming = bug }
            Button("Delete", systemImage: "trash", role: .destructive) { model.removing = bug }
        }
    }
}
