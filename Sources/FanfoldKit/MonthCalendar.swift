import CoreGraphics
import Foundation

/// A month's grid, with what is written in its days.
public struct MonthCalendar: Codable, Equatable, Sendable {
    public struct Day: Codable, Equatable, Sendable {
        public var text: String { didSet { runs = StyledText.runs(runs, from: oldValue, to: text) } }
        /// Its own look; without one it follows `noteStyle`.
        public var style: TextStyle? {
            didSet {
                guard let oldValue, let style else { return runs = [] }
                runs = StyledText.runs(runs, restyledFrom: oldValue, to: style)
            }
        }
        /// Only if parts of the text look different.
        public private(set) var runs: [StyleRun] = []
        public var fill: RGBA?

        public init(text: String = "", style: TextStyle? = nil, fill: RGBA? = nil) {
            self.text = text
            self.style = style
            self.fill = fill
        }

        public init(_ styled: StyledText) {
            text = styled.text
            style = styled.style
            runs = styled.runs
        }

        /// Version 2 had no runs.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            text = try container.decode(String.self, forKey: .text)
            style = try container.decodeIfPresent(TextStyle.self, forKey: .style)
            runs = try container.decodeIfPresent([StyleRun].self, forKey: .runs) ?? []
            fill = try container.decodeIfPresent(RGBA.self, forKey: .fill)
        }

        /// The look of a day without its own stays that of the calendar.
        mutating func write(_ styled: StyledText) {
            text = styled.text
            runs = style == nil ? [] : styled.runs
        }

        var isBlank: Bool { self == Day() }
    }

    public var year: Int
    public var month: Int
    /// 1 is Sunday, as in Foundation's Calendar.
    public var firstWeekday: Int
    public var showsTitle = true
    public var showsNeighborDays = true
    public var titleStyle = TextStyle(size: 40, bold: true, alignment: .center)
    public var weekdayStyle = TextStyle(size: 13, bold: true, alignment: .center)
    public var numberStyle = TextStyle(size: 13, bold: true)
    public var noteStyle = TextStyle(size: 11, alignment: .center)
    /// The color of Sunday's name and dates.
    public var sundayColor = RGBA.red
    /// The color of Sunday's name, if it isn't that of Sunday's dates.
    public var sundayNameColor: RGBA?
    public var lineColor = RGBA.black
    public var lineWidth = 1.0
    /// Whether the weekday names have a box around them.
    public var framesWeekdays = false
    /// Six rows even for a month that needs fewer, so that every month has the same grid.
    public var alwaysSixWeeks = false
    /// Whether the squares before the 1st and after the last day can be written in, whether or not they show their dates.
    public var writesInNeighborDays = false
    /// By date ("2026-10-31"), so a day's text stays with its date when the month is changed and comes back with it.
    public private(set) var days: [String: Day] = [:]

    public init(year: Int, month: Int, firstWeekday: Int = 1) {
        self.year = year
        self.month = month
        self.firstWeekday = firstWeekday
    }

    /// Version 2 had none of the settings that are optional here.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        year = try container.decode(Int.self, forKey: .year)
        month = try container.decode(Int.self, forKey: .month)
        firstWeekday = try container.decode(Int.self, forKey: .firstWeekday)
        showsTitle = try container.decode(Bool.self, forKey: .showsTitle)
        showsNeighborDays = try container.decode(Bool.self, forKey: .showsNeighborDays)
        titleStyle = try container.decode(TextStyle.self, forKey: .titleStyle)
        weekdayStyle = try container.decode(TextStyle.self, forKey: .weekdayStyle)
        numberStyle = try container.decode(TextStyle.self, forKey: .numberStyle)
        noteStyle = try container.decode(TextStyle.self, forKey: .noteStyle)
        sundayColor = try container.decode(RGBA.self, forKey: .sundayColor)
        lineColor = try container.decode(RGBA.self, forKey: .lineColor)
        days = try container.decode([String: Day].self, forKey: .days)
        sundayNameColor = try container.decodeIfPresent(RGBA.self, forKey: .sundayNameColor)
        lineWidth = try container.decodeIfPresent(Double.self, forKey: .lineWidth) ?? 1
        framesWeekdays = try container.decodeIfPresent(Bool.self, forKey: .framesWeekdays) ?? false
        alwaysSixWeeks = try container.decodeIfPresent(Bool.self, forKey: .alwaysSixWeeks) ?? false
        writesInNeighborDays = try container.decodeIfPresent(Bool.self, forKey: .writesInNeighborDays) ?? false
    }

    public func styled(day key: String) -> StyledText {
        let day = self[day: key]
        return StyledText(day.text, day.style ?? noteStyle, runs: day.runs)
    }

    public subscript(day key: String) -> Day {
        get { days[key] ?? Day() }
        set { days[key] = newValue.isBlank ? nil : newValue }
    }

    public static func key(year: Int, month: Int, day: Int) -> String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public mutating func move(byMonths count: Int) {
        let index = min(max(year * 12 + month - 1 + count, 12), 9999 * 12 + 11)
        (year, month) = (index / 12, index % 12 + 1)
    }

    /// Plain date arithmetic: no time zone may shift a day.
    private static let gregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        gregorian.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    private static func formatter(_ template: String, _ locale: Locale) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = gregorian
        formatter.timeZone = .gmt
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter
    }

    public func title(locale: Locale = .current) -> String {
        Self.formatter("MMMMyyyy", locale).string(from: Self.date(year, month, 1))
    }

    /// Short weekday names, in the order of the columns.
    public func weekdayNames(locale: Locale = .current) -> [String] {
        let names = Self.formatter("EEE", locale).shortStandaloneWeekdaySymbols ?? []
        return (0..<7).map { names[(firstWeekday - 1 + $0) % 7] }
    }

    public struct Cell: Equatable, Sendable {
        public var key: String
        public var day: Int
        public var isInMonth: Bool
        public var isSunday: Bool
        public var row: Int
        public var column: Int
    }

    /// Whole weeks: four to six rows of seven, with the neighboring months' days at the ends.
    public var cells: [Cell] {
        let calendar = Self.gregorian
        let first = Self.date(year, month, 1)
        let lead = (calendar.component(.weekday, from: first) - firstWeekday + 7) % 7
        let length = calendar.range(of: .day, in: .month, for: first)?.count ?? 0
        return (0..<(alwaysSixWeeks ? 42 : (lead + length + 6) / 7 * 7)).map { index in
            let date = calendar.date(byAdding: .day, value: index - lead, to: first) ?? first
            let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
            return Cell(key: Self.key(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0), day: parts.day ?? 0,
                        isInMonth: index >= lead && index < lead + length, isSunday: parts.weekday == 1,
                        row: index / 7, column: index % 7)
        }
    }

    /// Whether text can be written in a square of the grid.
    public func isWritable(_ cell: Cell) -> Bool { cell.isInMonth || writesInNeighborDays }

    /// The day `count` days after `key`, if it can be written in.
    public func day(after key: String, by count: Int) -> String? {
        let keys = cells.filter(isWritable).map(\.key)
        guard let index = keys.firstIndex(of: key), keys.indices.contains(index + count) else { return nil }
        return keys[index + count]
    }
}

/// Where the parts of a month are on the page.
public struct CalendarLayout: Sendable {
    public struct Placed: Sendable {
        public var cell: MonthCalendar.Cell
        public var isWritable: Bool
        public var frame: CGRect
        public var number: CGRect
        public var note: CGRect
    }

    public let title: CGRect
    public let weekdays: [CGRect]
    public let grid: CGRect
    public let days: [Placed]

    public init(_ calendar: MonthCalendar, in frame: CGRect) {
        // Never more than half the height, so the days keep some room in a small frame.
        let titleHeight = calendar.showsTitle ? calendar.titleStyle.size * 1.5 : 0
        let weekdayHeight = calendar.weekdayStyle.size * (calendar.framesWeekdays ? 2 : 1.6)
        let squeeze = min(1, frame.height / 2 / (titleHeight + weekdayHeight))
        let columnWidth = frame.width / 7
        let (title, rest) = frame.divided(atDistance: titleHeight * squeeze, from: .minYEdge)
        let (names, grid) = rest.divided(atDistance: weekdayHeight * squeeze, from: .minYEdge)
        self.title = title
        self.grid = grid
        weekdays = (0..<7).map {
            CGRect(x: names.minX + CGFloat($0) * columnWidth, y: names.minY, width: columnWidth, height: names.height)
        }
        let cells = calendar.cells
        let rowHeight = grid.height / CGFloat((cells.last?.row ?? 0) + 1)
        let numberHeight = min(calendar.numberStyle.size * 1.3, rowHeight / 2)
        days = cells.map { cell in
            let frame = CGRect(x: grid.minX + CGFloat(cell.column) * columnWidth, y: grid.minY + CGFloat(cell.row) * rowHeight,
                               width: columnWidth, height: rowHeight)
            let inside = frame.insetBy(dx: min(3, columnWidth / 4), dy: min(2, rowHeight / 8))
            let (number, note) = inside.divided(atDistance: numberHeight, from: .minYEdge)
            return Placed(cell: cell, isWritable: calendar.isWritable(cell), frame: frame, number: number, note: note)
        }
    }

    /// The day at a point; none for the neighboring months' days, unless they can be written in.
    public func day(at point: CGPoint) -> Placed? { days.first { $0.isWritable && $0.frame.contains(point) } }
}
