import MothCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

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
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("GitHub").font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 0) {
                    step(1, "Make a token") {
                        Button("Open") { openURL(Self.page) }.buttonStyle(.pill)
                    }
                    Rule()
                    step(2, "Only select repositories", detail: "moth-bugs") {}
                    Rule()
                    step(3, "Generate, then copy") {}
                    Rule()
                    step(4, "Bring it here") {
                        PasteControl { text in Task { await connect(text) } }
                            .frame(width: 108, height: 40)
                            .disabled(check == .checking)
                    }
                }
                .padding(.horizontal, 20)
                .background(.white.opacity(0.08), in: .rect(cornerRadius: 28, style: .continuous))
                result.frame(minHeight: 30)
            }
            .padding(.horizontal, 24)
            .padding(.top, 38)
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(.white)
        .presentationDetents([.height(520), .large])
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

    private func step(_ number: Int, _ text: LocalizedStringKey, detail: String? = nil, @ViewBuilder action: () -> some View) -> some View {
        HStack(spacing: 14) {
            Text(verbatim: "\(number)")
                .font(.subheadline.weight(.bold))
                .frame(width: 28, height: 28)
                .background(.white.opacity(0.16), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(text).font(.body.weight(.semibold)).minimumScaleFactor(0.8)
                if let detail { Text(verbatim: detail).font(.subheadline.weight(.semibold)).foregroundStyle(Color.lime) }
            }
            Spacer(minLength: 0)
            action()
        }
        .padding(.vertical, 10)
        .frame(minHeight: 64)
        .accessibilityElement(children: .contain)
    }

    private var result: some View {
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
            check = .wrong((error as? GitHubError)?.sentence ?? error.localizedDescription)
        }
    }
}

/// Apple's own paste button: it hands over the clipboard with no question asked, and Moth sees nothing until it's pressed.
private struct PasteControl: UIViewRepresentable {
    var act: @MainActor (String) -> Void

    final class Catcher: UIView {
        var act: (@MainActor (String) -> Void)?

        override func paste(itemProviders: [NSItemProvider]) {
            guard let item = itemProviders.first(where: { $0.canLoadObject(ofClass: String.self) }) else { return }
            _ = item.loadObject(ofClass: String.self) { [weak self] text, _ in
                guard let text else { return }
                Task { @MainActor [weak self] in self?.act?(text) }
            }
        }
    }

    func makeUIView(context: Context) -> Catcher {
        let catcher = Catcher()
        catcher.pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers: [UTType.plainText.identifier, UTType.utf8PlainText.identifier])
        let look = UIPasteControl.Configuration()
        look.displayMode = .iconAndLabel
        look.cornerStyle = .capsule
        look.baseBackgroundColor = UIColor(Color.lime)
        look.baseForegroundColor = UIColor(Color.limeInk)
        let button = UIPasteControl(configuration: look)
        button.target = catcher
        button.translatesAutoresizingMaskIntoConstraints = false
        catcher.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: catcher.leadingAnchor), button.trailingAnchor.constraint(equalTo: catcher.trailingAnchor),
            button.topAnchor.constraint(equalTo: catcher.topAnchor), button.bottomAnchor.constraint(equalTo: catcher.bottomAnchor),
        ])
        return catcher
    }

    func updateUIView(_ view: Catcher, context: Context) { view.act = act }
}
