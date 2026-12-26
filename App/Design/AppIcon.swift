import SwiftUI

/// The icon of the app a bug is in. Says which app without a word.
struct AppIcon: View {
    var app: String
    var size: CGFloat

    var body: some View {
        picture
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: size * 0.23, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: size * 0.12, y: size * 0.05)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: app))
    }

    @ViewBuilder private var picture: some View {
        if let image = UIImage(named: "apps/\(app)") {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            // An app Moth has no picture for: its first letter, always on the same colour.
            let hue = Double(app.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 360 }) / 360
            Text(verbatim: String(app.prefix(1)).uppercased())
                .font(.system(size: size * 0.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hue: hue, saturation: 0.55, brightness: 0.5))
        }
    }
}
