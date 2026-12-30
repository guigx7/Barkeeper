import Foundation

/// A time of day, picked with arrows.
struct ClockTime: Equatable, Sendable {
    let hour: Int
    let minute: Int

    init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    private init(total: Int) {
        let day = 24 * 60, wrapped = ((total % day) + day) % day
        self.init(hour: wrapped / 60, minute: wrapped % 60)
    }

    private var total: Int { hour * 60 + minute }

    func addingHours(_ hours: Int) -> ClockTime { ClockTime(total: total + hours * 60) }

    /// The next or previous multiple of five minutes, carrying into the hour.
    func steppingMinutes(up: Bool) -> ClockTime {
        ClockTime(total: up ? (total / 5 + 1) * 5 : ((total + 4) / 5 - 1) * 5)
    }

    /// The first half hour at least an hour ahead.
    static func suggestion(after now: ClockTime) -> ClockTime {
        ClockTime(total: (now.total + 60 + 29) / 30 * 30)
    }

    static func now(_ calendar: Calendar = .current) -> ClockTime {
        let parts = calendar.dateComponents([.hour, .minute], from: Date())
        return ClockTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }
}
