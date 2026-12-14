import Foundation

public enum DayHourNavigation {
    public static func index(of key: DayHour, in days: [Date], calendar: Calendar) -> Int? {
        guard (0..<24).contains(key.hour),
              let dayIndex = days.firstIndex(where: { calendar.isDate($0, inSameDayAs: key.day) }) else {
            return nil
        }
        return dayIndex * 24 + key.hour
    }

    public static func key(at index: Int, in days: [Date]) -> DayHour? {
        guard index >= 0, index < days.count * 24 else { return nil }
        return DayHour(day: days[index / 24], hour: index % 24)
    }

    public static func moving(_ key: DayHour, byHours delta: Int, in days: [Date],
                              calendar: Calendar) -> DayHour? {
        guard let index = index(of: key, in: days, calendar: calendar) else { return nil }
        return self.key(at: index + delta, in: days)
    }
}
