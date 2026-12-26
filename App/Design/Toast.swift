import SwiftUI

/// One word that says it worked, under the Dynamic Island, then gone.
struct Toast: Equatable, Identifiable {
    enum Kind: Equatable { case sent, deleted, done, trouble }
    let id = UUID()
    var kind: Kind
    var text: LocalizedStringKey

    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

struct ToastView: View {
    var toast: Toast

    var body: some View {
        HStack(spacing: 10) {
            switch toast.kind {
            case .sent: PixelMoth().frame(width: 24, height: 22)
            case .deleted: Image(systemName: "trash.fill")
            case .done: Image(systemName: "checkmark").foregroundStyle(Color.lime)
            case .trouble: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.trouble)
            }
            Text(toast.text)
        }
        .font(.headline)
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .frame(minHeight: 46)
        .glassEffect(.regular.tint(.black.opacity(0.35)), in: .capsule)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func toast(_ toast: Binding<Toast?>) -> some View {
        overlay(alignment: .top) {
            if let shown = toast.wrappedValue {
                ToastView(toast: shown)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .id(shown.id)
                    .task {
                        AccessibilityNotification.Announcement(String(localized: shown.spoken)).post()
                        try? await Task.sleep(for: .seconds(2.2))
                        if toast.wrappedValue == shown { toast.wrappedValue = nil }
                    }
            }
        }
        .animation(.bouncy(duration: 0.45), value: toast.wrappedValue)
    }
}

private extension Toast {
    var spoken: String.LocalizationValue {
        switch kind {
        case .sent: "Sent"
        case .deleted: "Deleted"
        case .done: "Done"
        case .trouble: "That did not work"
        }
    }
}
