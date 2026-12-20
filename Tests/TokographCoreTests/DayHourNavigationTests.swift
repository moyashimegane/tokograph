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

    private func destination(from key: DayHour, byHours delta: Int,
                             today: Date) -> DayHourNavigation.Destination? {
        DayHourNavigation.destination(from: key, byHours: delta, in: days,
                                      today: today, calendar: calendar)
    }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: days[0])!
    }

    func testDestinationStaysLoadedInsideWindow() {
        XCTAssertEqual(destination(from: DayHour(day: days[1], hour: 5), byHours: -24, today: days[2]),
                       .loaded(DayHour(day: days[0], hour: 5)))
        XCTAssertEqual(destination(from: DayHour(day: days[1], hour: 23), byHours: 1, today: days[2]),
                       .loaded(DayHour(day: days[2], hour: 0)))
    }

    func testDestinationNeverPassesToday() {
        let afternoon = calendar.date(bySettingHour: 15, minute: 30, second: 0, of: days[2])!
        XCTAssertNil(destination(from: DayHour(day: days[2], hour: 5), byHours: 24, today: afternoon))
        XCTAssertNil(destination(from: DayHour(day: days[2], hour: 23), byHours: 1, today: afternoon))
    }

    func testDestinationNeverPassesTodayInsideWindow() {
        XCTAssertNil(destination(from: DayHour(day: days[1], hour: 23), byHours: 1, today: days[1]))
        XCTAssertNil(destination(from: DayHour(day: days[1], hour: 5), byHours: 24, today: days[1]))
        XCTAssertEqual(destination(from: DayHour(day: days[1], hour: 22), byHours: 1, today: days[1]),
                       .loaded(DayHour(day: days[1], hour: 23)))
    }

    func testDestinationBeforeWindowNeedsLoading() {
        XCTAssertEqual(destination(from: DayHour(day: days[0], hour: 5), byHours: -24, today: days[2]),
                       .needsLoading(DayHour(day: day(-1), hour: 5)))
        XCTAssertEqual(destination(from: DayHour(day: days[0], hour: 0), byHours: -1, today: days[2]),
                       .needsLoading(DayHour(day: day(-1), hour: 23)))
    }

    func testDestinationAfterPastWindowNeedsLoadingUpToToday() {
        XCTAssertEqual(destination(from: DayHour(day: days[2], hour: 23), byHours: 1, today: day(3)),
                       .needsLoading(DayHour(day: day(3), hour: 0)))
        XCTAssertEqual(destination(from: DayHour(day: days[2], hour: 7), byHours: 24, today: day(9)),
                       .needsLoading(DayHour(day: day(3), hour: 7)))
    }

    func testDestinationReturnsToWindowFromOutside() {
        XCTAssertEqual(destination(from: DayHour(day: day(-1), hour: 23), byHours: 1, today: days[2]),
                       .loaded(DayHour(day: days[0], hour: 0)))
    }

    func testDestinationCountsCalendarDaysAcrossDSTChange() {
        // US DST ends on 2026-11-01, a 25-hour day.
        let dstDays = [DateComponents(year: 2026, month: 11, day: 2)].map { calendar.date(from: $0)! }
        let expected = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        XCTAssertEqual(DayHourNavigation.destination(from: DayHour(day: dstDays[0], hour: 0), byHours: -24,
                                                     in: dstDays, today: dstDays[0], calendar: calendar),
                       .needsLoading(DayHour(day: expected, hour: 0)))
    }

    func testInvalidHourIsRejected() {
        XCTAssertNil(destination(from: DayHour(day: days[0], hour: 24), byHours: -1, today: days[2]))
        XCTAssertNil(DayHourNavigation.index(of: DayHour(day: days[0], hour: 24),
                                             in: days, calendar: calendar))
    }
}
