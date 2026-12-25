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
    let cells = CalendarGrid(year: year, month: month, firstWeekday: firstWeekday).cells
    #expect(cells.count == rows * 7)
    let inside = cells.filter(\.isInMonth)
    #expect(inside.map(\.day) == Array(1...days))
    #expect(inside.first?.column == column && inside.first?.row == 0)
    #expect(cells.filter(\.isSunday).allSatisfy { $0.column == (8 - firstWeekday) % 7 })
}

@Test func neighborDaysBelongToTheirOwnMonths() {
    let cells = CalendarGrid(year: 2026, month: 1).cells
    #expect(cells.first?.key == "2025-12-28")
    #expect(cells.last?.key == "2026-01-31")
    #expect(CalendarGrid(year: 2026, month: 12).cells.last?.key == "2027-01-02")
}

@Test func namesFollowTheColumns() {
    #expect(CalendarGrid(year: 2026, month: 10).title(locale: english) == "October 2026")
    #expect(CalendarGrid(year: 2026, month: 10).weekdayNames(locale: english) == ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"])
    #expect(CalendarGrid(year: 2026, month: 10, firstWeekday: 2).weekdayNames(locale: english).first == "Mon")
}

@Test func notesStayWithTheirDatesWhenTheMonthChanges() {
    var calendar = CalendarGrid(year: 2026, month: 12)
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
    let calendar = CalendarGrid(year: 2026, month: 10)
    #expect(calendar.day(after: "2026-10-30", by: 1) == "2026-10-31")
    #expect(calendar.day(after: "2026-10-31", by: 1) == nil)
    #expect(calendar.day(after: "2026-10-03", by: -7) == nil)
}

@Test func layoutFillsTheFrameAndFindsDays() throws {
    let calendar = CalendarGrid(year: 2026, month: 10)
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

@Test(arguments: [
    // the day it is set to, first weekday, the first and last day shown, and the title
    ((2026, 10, 7), 1, "2026-10-04", "2026-10-10", "October 4 – 10, 2026"), ((2026, 10, 4), 2, "2026-09-28", "2026-10-04", "September 28 – October 4, 2026"),
    ((2026, 12, 31), 1, "2026-12-27", "2027-01-02", "December 27, 2026 – January 2, 2027"), ((2027, 2, 31), 1, "2027-02-28", "2027-03-06", "February 28 – March 6, 2027"),
])
func weeksHoldTheirDay(date: (Int, Int, Int), firstWeekday: Int, first: String, last: String, title: String) {
    let week = CalendarGrid(.week, year: date.0, month: date.1, day: date.2, firstWeekday: firstWeekday)
    #expect(week.cells.count == 7 && week.cells.allSatisfy(week.isWritable))
    #expect(week.cells.first?.key == first && week.cells.last?.key == last)
    // Its spaces are thin ones on some systems.
    #expect(week.title(locale: english).split(whereSeparator: \.isWhitespace).joined(separator: " ") == title)
    #expect(week.weekdayNames(locale: english).first == (firstWeekday == 1 ? "Sunday" : "Monday"))
}

@Test func movingGoesByWhatIsShown() {
    var calendar = CalendarGrid(.week, year: 2026, month: 12, day: 30)
    calendar.move(by: 1)
    #expect((calendar.year, calendar.month, calendar.day) == (2027, 1, 6))
    calendar.move(by: -1)
    #expect((calendar.year, calendar.month, calendar.day) == (2026, 12, 30))
    calendar.span = .month
    calendar.move(by: 1)
    #expect((calendar.year, calendar.month) == (2027, 1))
    calendar.span = .year
    calendar.move(by: 1)
    #expect((calendar.year, calendar.month) == (2028, 1))
    calendar.year = 9999
    calendar.move(by: 1)
    #expect(calendar.year == 9999)
}

@Test func notesAreTheSameInAMonthAndItsWeeks() {
    var calendar = CalendarGrid(year: 2026, month: 10, day: 14)
    calendar[day: "2026-10-14"].text = "Field trip"
    calendar.numberStyle.size = 17
    let month = calendar
    calendar.span = .week
    #expect(calendar.cells.contains { calendar[day: $0.key].text == "Field trip" })
    // Sizes nobody chose suit the week; the one that was chosen stays.
    #expect(calendar.noteStyle.size > month.noteStyle.size && calendar.numberStyle.size == 17)
    calendar.span = .year
    #expect(!calendar.isWritable("2026-10-14") && calendar.day(after: "2026-10-14", by: 1) == nil)
    calendar.span = .month
    #expect(calendar == month)
}

@Test(arguments: [CGSize(width: 540, height: 720), CGSize(width: 720, height: 540), CGSize(width: 60, height: 40), CGSize(width: 40, height: 60)])
func weeksAndYearsFillTheFrame(size: CGSize) throws {
    let frame = CGRect(origin: CGPoint(x: 36, y: 36), size: size), roomy = frame.insetBy(dx: -0.01, dy: -0.01)
    let week = CalendarLayout(CalendarGrid(.week, year: 2026, month: 10), in: frame)
    #expect(week.days.count == 7 && week.weekdays.count == 7)
    #expect(abs((week.days.last?.frame.maxX ?? 0) - frame.maxX) < 0.01 && abs((week.days.last?.frame.maxY ?? 0) - frame.maxY) < 0.01)
    for (day, name) in zip(week.days, week.weekdays) {
        #expect(week.day(at: day.note.center)?.cell.key == day.cell.key)
        #expect(day.frame.contains(day.note) && !day.note.intersects(day.number) && !day.number.intersects(name) && !day.note.intersects(name))
    }
    // One below the other in a tall frame, and side by side in a wide one.
    #expect((week.days[0].frame.minX == week.days[1].frame.minX) == (size.height > size.width))

    let year = CalendarLayout(CalendarGrid(.year, year: 2028), in: frame)
    #expect(year.days.isEmpty && year.months.count == 12)
    #expect(year.months.map(\.days.count) == [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31])
    for (index, month) in year.months.enumerated() {
        #expect(month.days.allSatisfy { roomy.contains($0.frame) && $0.frame.minY >= month.weekdays[0].maxY - 0.01 })
        #expect(roomy.contains(month.name) && year.title.intersection(month.name).height < 0.01)
        for other in year.months[(index + 1)...] { #expect(!month.name.intersects(other.name) && !other.days.contains { $0.frame.intersects(month.name) }) }
    }
}
