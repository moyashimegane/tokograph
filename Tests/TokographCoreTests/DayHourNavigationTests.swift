import XCTest
@testable import TokographCore

final class DayHourNavigationTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private var days: [Date] {
        let start = calendar.date(from: DateComponents(year: 2026, month: 8, day: 20))!
        return (0..<3).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    func testIndexUsesCalendarDayAndHour() {
        let sameDayAtNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: days[1])!
        XCTAssertEqual(DayHourNavigation.index(of: DayHour(day: sameDayAtNoon, hour: 7),
                                               in: days, calendar: calendar), 31)
    }

    func testMovingCrossesMidnightInBothDirections() {
        let late = DayHour(day: days[1], hour: 23)
        let early = DayHour(day: days[1], hour: 0)
        XCTAssertEqual(DayHourNavigation.moving(late, byHours: 1, in: days, calendar: calendar),
                       DayHour(day: days[2], hour: 0))
        XCTAssertEqual(DayHourNavigation.moving(early, byHours: -1, in: days, calendar: calendar),
                       DayHour(day: days[0], hour: 23))
    }

    func testMovingStopsAtLoadedWindowEdges() {
        XCTAssertNil(DayHourNavigation.moving(DayHour(day: days[0], hour: 0),
                                              byHours: -1, in: days, calendar: calendar))
        XCTAssertNil(DayHourNavigation.moving(DayHour(day: days[2], hour: 23),
                                              byHours: 1, in: days, calendar: calendar))
    }

    func testInvalidHourIsRejected() {
        XCTAssertNil(DayHourNavigation.index(of: DayHour(day: days[0], hour: 24),
                                             in: days, calendar: calendar))
    }
}
