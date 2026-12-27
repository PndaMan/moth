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

extension Date {
    /// "Today", "Yesterday", "24 Dec", and with the year once that isn't this one.
    var day: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return String(localized: "Today") }
        if calendar.isDateInYesterday(self) { return String(localized: "Yesterday") }
        let short = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return formatted(calendar.isDate(self, equalTo: .now, toGranularity: .year) ? short : short.year())
    }

    /// "December", and with the year once that isn't this one.
    var monthName: String {
        let month = Date.FormatStyle.dateTime.month(.wide)
        return formatted(Calendar.current.isDate(self, equalTo: .now, toGranularity: .year) ? month : month.year())
    }
}
