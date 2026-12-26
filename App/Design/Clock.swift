import Foundation

extension TimeInterval {
    /// 0:06, the way a video player writes it.
    var clock: String {
        let whole = Int(self.rounded(.down))
        return String(format: "%d:%02d", max(0, whole) / 60, max(0, whole) % 60)
    }

    /// "1 minute, 6 seconds" for VoiceOver.
    var spoken: String {
        Duration.seconds(max(0, self)).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
    }
}

extension Date {
    /// "Today at 21:04".
    var friendly: String {
        let format = DateFormatter()
        format.dateStyle = .medium
        format.timeStyle = .short
        format.doesRelativeDateFormatting = true
        return format.string(from: self)
    }
}
