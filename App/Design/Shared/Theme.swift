import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// Your voice, and the one main action on a screen. Nothing else is green.
    static let lime = Color(hex: 0x9BE15D)
    static let limeInk = Color(hex: 0x10210A)
    static let record = Color(hex: 0xFF453A)
    static let trouble = Color(hex: 0xFF6961)
    static let trimYellow = Color(hex: 0xFFD60A)
    static let night = Color(hex: 0x1D1D1B)
    static let quiet = Color.white.opacity(0.66)
}
