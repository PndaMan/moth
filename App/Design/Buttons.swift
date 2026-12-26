import SwiftUI

/// The one main action on a screen: Send, Works, Done, Record.
struct MainButtonStyle: ButtonStyle {
    var wide = true
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(enabled ? Color.limeInk : .white.opacity(0.45))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 22)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: wide ? 54 : 48)
            .contentShape(.capsule)
            .glassEffect(enabled ? .regular.tint(.lime).interactive() : .regular, in: .capsule)
            .animation(.snappy, value: enabled)
    }
}

/// Everything beside the main action.
struct SideButtonStyle: ButtonStyle {
    var wide = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 22)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: wide ? 54 : 48)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// A small pill inside a row: Add, Connect.
struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(.white.opacity(configuration.isPressed ? 0.3 : 0.18), in: .capsule)
            // The pill looks small but the finger gets the full 44 points.
            .padding(.vertical, 4)
            .contentShape(.rect)
    }
}

extension ButtonStyle where Self == MainButtonStyle {
    static var main: MainButtonStyle { MainButtonStyle() }
    static var mainSmall: MainButtonStyle { MainButtonStyle(wide: false) }
}
extension ButtonStyle where Self == SideButtonStyle {
    static var side: SideButtonStyle { SideButtonStyle() }
}
extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }
}

/// A round glass button holding one symbol.
struct RoundButton: View {
    var symbol: String
    var label: LocalizedStringKey
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .contentShape(.circle)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The glass strip that switches between a few views. A red dot marks one that holds an error.
struct TabStrip<Tab: Hashable & Identifiable>: View {
    var tabs: [Tab]
    @Binding var selection: Tab
    var title: @MainActor (Tab) -> LocalizedStringKey
    var trouble: @MainActor (Tab) -> Bool = { _ in false }
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                Button {
                    withAnimation(.snappy(duration: 0.28)) { selection = tab }
                } label: {
                    HStack(spacing: 5) {
                        Text(title(tab)).lineLimit(1).minimumScaleFactor(0.6)
                        if trouble(tab) {
                            Circle().fill(Color.trouble).frame(width: 6, height: 6)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(selection == tab ? .white : Color.quiet)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background {
                        if selection == tab {
                            Capsule().fill(.white.opacity(0.2)).matchedGeometryEffect(id: "on", in: space)
                        }
                    }
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(title(tab)))
                .accessibilityValue(trouble(tab) ? Text("Has errors") : Text(verbatim: ""))
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.white.opacity(0.09), in: .capsule)
        .sensoryFeedback(.selection, trigger: selection)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}
