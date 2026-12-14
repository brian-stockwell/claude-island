import Foundation

/// Quick mute: no bulges, chimes or celebration until a moment; persisted in UserDefaults.
public enum Mute {
    public enum Option: String, CaseIterable, Sendable { case oneHour, untilTomorrow }
    public static let defaultsKey = "muteUntil"
    public static let morningHour = 8

    /// When a mute chosen at `now` ends: +1 h, or the next 8:00 local time (DST-safe via Calendar).
    public static func until(_ o: Option, now: Date, calendar: Calendar = .current) -> Date {
        switch o {
        case .oneHour: return now.addingTimeInterval(3600)
        case .untilTomorrow:
            return calendar.nextDate(after: now, matching: DateComponents(hour: morningHour, minute: 0, second: 0),
                                     matchingPolicy: .nextTime) ?? now.addingTimeInterval(12 * 3600)
        }
    }

    /// Menu titles, shared by the status menu and the list's footer menu. "Until" names the real end:
    /// before 8:00 the mute ends this morning.
    public static func title(_ o: Option?, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        switch o {
        case .oneHour?: return "Mute for 1 Hour"
        case .untilTomorrow?:
            let end = until(.untilTomorrow, now: now, calendar: calendar)
            let f = DateFormatter()
            f.locale = locale; f.timeZone = calendar.timeZone
            f.dateStyle = .none; f.timeStyle = .short
            return "Mute Until " + (calendar.isDate(end, inSameDayAs: now) ? "" : "Tomorrow ") + f.string(from: end)
        case nil: return "Unmute"
        }
    }

    /// The stored mute end if it is still in the future (an expired one is removed).
    public static func load(_ d: UserDefaults, now: Date) -> Date? {
        let t = d.double(forKey: defaultsKey)
        guard t > 0 else { return nil }
        let until = Date(timeIntervalSince1970: t)
        if until <= now { d.removeObject(forKey: defaultsKey); return nil }
        return until
    }

    public static func save(_ until: Date?, _ d: UserDefaults) {
        if let until { d.set(until.timeIntervalSince1970, forKey: defaultsKey) } else { d.removeObject(forKey: defaultsKey) }
    }
}
