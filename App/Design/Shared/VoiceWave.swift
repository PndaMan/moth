import SwiftUI

/// Voice levels as rounded bars. Used live, in the timeline, on the Lock Screen and in the Dynamic Island.
struct VoiceWave: View {
    /// 0...1, oldest first.
    var levels: [Float]
    var color: Color = .lime
    /// How much of each step the bar fills.
    var fill: CGFloat = 0.56

    var body: some View {
        Canvas { context, size in
            guard !levels.isEmpty else { return }
            let step = size.width / CGFloat(levels.count)
            let width = max(1, step * fill)
            for (index, level) in levels.enumerated() {
                // Quiet still shows as a dot, so you can see that it is listening.
                let height = max(width, size.height * CGFloat(min(1, max(0, level))))
                let rect = CGRect(x: CGFloat(index) * step + (step - width) / 2, y: (size.height - height) / 2,
                                  width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }
}
