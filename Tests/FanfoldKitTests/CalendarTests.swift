import CoreGraphics
import Foundation
import Testing
@testable import FanfoldKit

private let english = Locale(identifier: "en_US")

@Test(arguments: [
    // year, month, first weekday, rows, column of the 1st, days
    (2026, 10, 1, 5, 4, 31), (2026, 10, 2, 5, 3, 31), (2026, 2, 1, 4, 0, 28), (2026, 8, 1, 6, 6, 31), (2028, 2, 1, 5, 2, 29),
])
func monthsFallOnTheRightDays(year: Int, month: Int, firstWeekday: Int, rows: Int, column: Int, days: Int) {
    let cells = MonthCalendar(year: year, month: month, firstWeekday: firstWeekday).cells
    #expect(cells.count == rows * 7)
    let inside = cells.filter(\.isInMonth)
    #expect(inside.map(\.day) == Array(1...days))
    #expect(inside.first?.column == column && inside.first?.row == 0)
    #expect(cells.filter(\.isSunday).allSatisfy { $0.column == (8 - firstWeekday) % 7 })
}

@Test func neighborDaysBelongToTheirOwnMonths() {
    let cells = MonthCalendar(year: 2026, month: 1).cells
    #expect(cells.first?.key == "2025-12-28")
    #expect(cells.last?.key == "2026-01-31")
    #expect(MonthCalendar(year: 2026, month: 12).cells.last?.key == "2027-01-02")
}

@Test func namesFollowTheColumns() {
    #expect(MonthCalendar(year: 2026, month: 10).title(locale: english) == "October 2026")
    #expect(MonthCalendar(year: 2026, month: 10).weekdayNames(locale: english) == ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"])
    #expect(MonthCalendar(year: 2026, month: 10, firstWeekday: 2).weekdayNames(locale: english).first == "Mon")
}

@Test func notesStayWithTheirDatesWhenTheMonthChanges() {
    var calendar = MonthCalendar(year: 2026, month: 12)
    calendar[day: "2026-12-25"].text = "Closed"
    calendar.move(byMonths: 1)
    #expect(calendar.year == 2027 && calendar.month == 1)
    #expect(calendar.cells.filter(\.isInMonth).allSatisfy { calendar[day: $0.key].text.isEmpty })
    calendar.move(byMonths: -1)
    #expect(calendar[day: "2026-12-25"].text == "Closed")
    calendar[day: "2026-12-25"].text = ""
    #expect(calendar.days.isEmpty)
}

@Test func nextDayStopsAtTheMonthsEnds() {
    let calendar = MonthCalendar(year: 2026, month: 10)
    #expect(calendar.day(after: "2026-10-30", by: 1) == "2026-10-31")
    #expect(calendar.day(after: "2026-10-31", by: 1) == nil)
    #expect(calendar.day(after: "2026-10-03", by: -7) == nil)
}

@Test func layoutFillsTheFrameAndFindsDays() throws {
    let calendar = MonthCalendar(year: 2026, month: 10)
    let frame = CGRect(x: 36, y: 36, width: 540, height: 720)
    let layout = CalendarLayout(calendar, in: frame)
    #expect(layout.title.minY == frame.minY)
    let last = try #require(layout.days.last)
    #expect(abs(last.frame.maxX - frame.maxX) < 0.01 && abs(last.frame.maxY - frame.maxY) < 0.01)
    for day in layout.days {
        #expect(layout.day(at: day.frame.center)?.cell.key == (day.cell.isInMonth ? day.cell.key : nil))
        #expect(day.frame.contains(day.note) && !day.note.intersects(day.number))
    }
    #expect(layout.day(at: layout.title.center) == nil)
    // A frame too small for its title still has days.
    #expect(CalendarLayout(calendar, in: CGRect(x: 0, y: 0, width: 60, height: 40)).grid.height >= 20)
}
