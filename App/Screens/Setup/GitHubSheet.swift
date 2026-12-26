import SwiftUI

/// Make a token on GitHub, paste it here. It opens one private repo and nothing else.
struct GitHubSheet: View {
    @Environment(MothModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var check: Check

    enum Check: Equatable { case waiting, checking, wrong(String), good }

    init(check: Check = .waiting) { _check = State(initialValue: check) }

    /// GitHub fills in the name and the two permissions. The repo itself still has to be picked there.
    static let page = URL(string: "https://github.com/settings/personal-access-tokens/new?name=Moth&target_name=PndaMan&expires_in=366&contents=write&issues=write")!

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("GitHub").font(.largeTitle.weight(.bold)).padding(.top, 38).accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 0) {
                step(1, "Only select repositories", detail: "moth-bugs")
                Rule()
                step(2, "Generate token", detail: nil)
                Rule()
                step(3, "Copy, then paste here", detail: nil)
            }
            .padding(.horizontal, 20)
            .background(.white.opacity(0.08), in: .rect(cornerRadius: 28, style: .continuous))
            .padding(.top, 22)

            result.frame(minHeight: 56).padding(.top, 14)
            Spacer(minLength: 0)

            VStack(spacing: 12) {
                Button { openURL(Self.page) } label: { Label("Open GitHub", systemImage: "arrow.up.right") }
                    .buttonStyle(.side)
                PasteButton(payloadType: String.self) { texts in
                    guard let text = texts.first else { return }
                    Task { @MainActor in await connect(text) }
                }
                .labelStyle(.titleAndIcon)
                .buttonBorderShape(.capsule)
                .controlSize(.extraLarge)
                .tint(.lime)
                .disabled(check == .checking)
                .frame(maxWidth: .infinity)
            }
            .padding(.bottom, 10)
        }
        .padding(.horizontal, 24)
        .foregroundStyle(.white)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .sensoryFeedback(trigger: check) { _, new in
            switch new {
            case .good: .success
            case .wrong: .error
            default: nil
            }
        }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey, detail: String?) -> some View {
        HStack(spacing: 14) {
            Text(verbatim: "\(number)")
                .font(.subheadline.weight(.bold))
                .frame(width: 28, height: 28)
                .background(.white.opacity(0.16), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(text).font(.body.weight(.semibold))
                if let detail { Text(verbatim: detail).font(.subheadline.monospaced()).foregroundStyle(Color.lime) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var result: some View {
        HStack(spacing: 10) {
            switch check {
            case .waiting:
                EmptyView()
            case .checking:
                ProgressView().tint(.white)
                Text("Checking")
            case .wrong(let why):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.trouble)
                Text(verbatim: why)
            case .good:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.lime)
                Text("Connected")
            }
        }
        .font(.headline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: check)
    }

    private func connect(_ text: String) async {
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        check = .checking
        do {
            try await model.services.github.connect(token: token)
            check = .good
            // The token shouldn't stay on the clipboard for another app to read.
            UIPasteboard.general.items = []
            try? await Task.sleep(for: .seconds(0.9))
            dismiss()
        } catch {
            check = .wrong(error.localizedDescription)
        }
    }
}
