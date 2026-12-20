import Foundation

public enum DayHourNavigation {
    public enum Destination: Equatable {
        case loaded(DayHour)
        /// Outside the loaded days: the caller has to load another window to show it.
        case needsLoading(DayHour)
    }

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

    /// Where a move by `delta` hours lands, or nil when there is nowhere to go: days after
    /// `today` have no usage to show.
    public static func destination(from key: DayHour, byHours delta: Int, in days: [Date],
                                   today: Date, calendar: Calendar) -> Destination? {
        let lastDay = calendar.startOfDay(for: today)
        if let loaded = moving(key, byHours: delta, in: days, calendar: calendar) {
            return calendar.startOfDay(for: loaded.day) <= lastDay ? .loaded(loaded) : nil
        }
        guard (0..<24).contains(key.hour) else { return nil }
        let hours = key.hour + delta
        let hour = ((hours % 24) + 24) % 24
        guard let shifted = calendar.date(byAdding: .day, value: (hours - hour) / 24, to: key.day) else {
            return nil
        }
        let day = calendar.startOfDay(for: shifted)
        guard day <= lastDay else { return nil }
        let destination = DayHour(day: day, hour: hour)
        return index(of: destination, in: days, calendar: calendar) == nil
            ? .needsLoading(destination) : .loaded(destination)
    }
}
