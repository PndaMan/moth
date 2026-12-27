import SwiftUI

/// The colours of the bug's own video, far out of focus. It ties every screen to what was recorded.
struct Backdrop: View {
    var image: UIImage?

    var body: some View {
        Color.black
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 50, opaque: true)
                        .saturation(1.4)
                        .brightness(-0.12)
                        .opacity(0.55)
                        .scaleEffect(1.25)
                        // A glow at the top. Light pictures would otherwise lie right behind the words further down.
                        .overlay {
                            LinearGradient(stops: [.init(color: .clear, location: 0.05), .init(color: .black.opacity(0.88), location: 0.5)],
                                           startPoint: .top, endPoint: .bottom)
                        }
                        .transition(.opacity)
                } else {
                    // Nothing recorded yet: a lamp somewhere above, which is where a moth goes.
                    RadialGradient(colors: [Color(hex: 0x5C6B2C), Color(hex: 0x1F2A12), .black],
                                   center: .init(x: 0.5, y: 0.16), startRadius: 0, endRadius: 520)
                }
            }
            .clipped()
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.5), value: image)
            .accessibilityHidden(true)
    }
}

extension View {
    /// The dark glass card that rows sit on.
    func glassCard(radius: CGFloat = 30) -> some View {
        glassEffect(.regular.tint(.black.opacity(0.28)), in: .rect(cornerRadius: radius))
    }

    /// Keeps white text readable on any video.
    func onVideo() -> some View {
        shadow(color: .black.opacity(0.75), radius: 6, y: 1)
    }
}
