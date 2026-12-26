import SwiftUI

/// The moth from the app icon, drawn cell by cell so it stays sharp at every size.
struct PixelMoth: View, Animatable {
    /// 1 is wings open, 0 is wings folded up.
    var open: Double = 1

    nonisolated var animatableData: Double {
        get { open }
        set { open = newValue }
    }

    static let art = [
        "..a..........a..", "...a........a...", "....a......a....", ".....a.aa.a.....",
        "www...abba...www", "wwwww.abba.wwwww", "wwowwwabbawwwoww", "wooowwabbawwooow",
        "wwowwwabbawwwoww", ".wwwwwabbawwwww.", "..wwwwabbawwww..", "...hhhabbahhh...",
        "..hhhhabbahhhh..", "..hhhh.aa.hhhh..", "...hh..aa..hh...",
    ]
    private static let palette: [Character: Color] = [
        "a": Color(hex: 0x8BD450), "b": Color(hex: 0xD7F5A6), "w": Color(hex: 0xF4F4EC),
        "o": Color(hex: 0xFF5D3B), "h": Color(hex: 0xA9A99C),
    ]

    var body: some View {
        let open = open
        Canvas { context, size in
            let cell = min(size.width / 16, size.height / 15)
            let origin = CGPoint(x: (size.width - cell * 16) / 2, y: (size.height - cell * 15) / 2)
            for (y, row) in Self.art.enumerated() {
                for (x, key) in row.enumerated() {
                    guard let color = Self.palette[key] else { continue }
                    // Only the wings fold. They close towards the body, and lift a little as they do.
                    let wing = y > 3 && (x < 6 || x > 9)
                    let fold = wing ? 0.35 + 0.65 * open : 1
                    let hinge = x < 8 ? 6.0 : 10.0
                    let left = wing ? hinge + (Double(x) - hinge) * fold : Double(x)
                    let lift = wing ? (1 - open) * abs(Double(x) + 0.5 - 8) * -0.12 : 0
                    // A hair of overlap, or the gaps between cells show as thin lines.
                    let rect = CGRect(x: origin.x + left * cell, y: origin.y + (Double(y) + lift) * cell,
                                      width: cell * fold + 0.35, height: cell + 0.35)
                    context.fill(Path(rect), with: .color(color))
                }
            }
        }
        .aspectRatio(16 / 15, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// The app icon as a tile, for inside the app.
struct MothTile: View {
    var size: CGFloat
    var open: Double = 1

    var body: some View {
        PixelMoth(open: open)
            .padding(size * 0.11)
            .frame(width: size, height: size)
            .background(Color.night, in: .rect(cornerRadius: size * 0.225, style: .continuous))
    }
}

/// A moth that beats its wings now and then, the way a real one does when it rests.
struct RestingMoth: View {
    var size: CGFloat
    @State private var open = 1.0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        MothTile(size: size, open: open)
            .task {
                guard !still else { return }
                while !Task.isCancelled {
                    for _ in 0..<2 {
                        withAnimation(.easeIn(duration: 0.12)) { open = 0.1 }
                        try? await Task.sleep(for: .milliseconds(130))
                        withAnimation(.easeOut(duration: 0.2)) { open = 1 }
                        try? await Task.sleep(for: .milliseconds(210))
                    }
                    try? await Task.sleep(for: .seconds(2.6))
                }
            }
    }
}
