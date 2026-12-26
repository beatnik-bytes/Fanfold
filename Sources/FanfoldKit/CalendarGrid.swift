import CoreGraphics
import Foundation

/// A year, a month, a week or a day, with what is written in its days and hours.
public struct CalendarGrid: Codable, Equatable, Sendable {
    public enum Span: String, Codable, CaseIterable, Sendable {
        case year, month, week, day

        /// The sizes a new calendar has.
        var look: (weekday: Double, number: Double, note: Double) {
            switch self {
            case .year: (9, 11, 11)
            case .month: (13, 13, 11)
            case .week: (15, 26, 14)
            case .day: (13, 14, 14)
            }
        }
    }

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

    /// How much it shows. Changing it keeps what is written, and the sizes someone chose.
    public var span: Span {
        didSet {
            let (old, new) = (oldValue.look, span.look)
            if weekdayStyle.size == old.weekday { weekdayStyle.size = new.weekday }
            if numberStyle.size == old.number { numberStyle.size = new.number }
            if noteStyle.size == old.note { noteStyle.size = new.note }
        }
    }
    public var year: Int
    public var month: Int
    /// The day shown, or one of the week shown. Past the end of the month it means its last day.
    public var day: Int
    /// 1 is Sunday, as in Foundation's Calendar.
    public var firstWeekday: Int
    public var showsTitle = true
    public var showsNeighborDays = true
    public var titleStyle = TextStyle(size: 40, bold: true, alignment: .center)
    /// The names of a year's months.
    public var monthStyle = Self.monthLook
    private static let monthLook = TextStyle(size: 15, bold: true, alignment: .center)
    public var weekdayStyle: TextStyle
    public var numberStyle: TextStyle
    public var noteStyle: TextStyle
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
    /// The hours a day has rows for, the last one included.
    public private(set) var firstHour = 8
    public private(set) var lastHour = 18
    public var usesTwentyFourHours = false
    /// By date ("2026-10-31"), or by date and hour ("2026-10-31T09"), so a day's text stays with its date when the month is changed and comes back with it.
    public private(set) var days: [String: Day] = [:]

    public init(_ span: Span = .month, year: Int, month: Int = 1, day: Int = 1, firstWeekday: Int = 1) {
        self.span = span
        self.year = year
        self.month = month
        self.day = day
        self.firstWeekday = firstWeekday
        weekdayStyle = TextStyle(size: span.look.weekday, bold: true, alignment: .center)
        numberStyle = TextStyle(size: span.look.number, bold: true)
        // Appointments are read as a list.
        noteStyle = TextStyle(size: span.look.note, alignment: span == .day ? .left : .center)
    }

    /// Version 2 had none of the settings that are optional here, versions before 9 only months, and version 9 no hours.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        span = try container.decodeIfPresent(Span.self, forKey: .span) ?? .month
        day = try container.decodeIfPresent(Int.self, forKey: .day) ?? 1
        monthStyle = try container.decodeIfPresent(TextStyle.self, forKey: .monthStyle) ?? Self.monthLook
        usesTwentyFourHours = try container.decodeIfPresent(Bool.self, forKey: .usesTwentyFourHours) ?? false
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
        setHours(from: try container.decodeIfPresent(Int.self, forKey: .firstHour) ?? 8, to: try container.decodeIfPresent(Int.self, forKey: .lastHour) ?? 18)
    }

    /// What is written in hours that are no longer shown is kept.
    public mutating func setHours(from first: Int, to last: Int) {
        firstHour = min(max(first, 0), 23)
        lastHour = min(max(last, firstHour), 23)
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

    /// To the next years, months, weeks or days, or back.
    public mutating func move(by count: Int) {
        switch span {
        case .year: year = min(max(year + count, 1), 9999)
        case .month: move(byMonths: count)
        case .week, .day: date = Self.gregorian.date(byAdding: .day, value: (span == .week ? 7 : 1) * count, to: date) ?? date
        }
    }

    /// The day the calendar is set to, at midnight in Greenwich.
    public var date: Date {
        get {
            let length = Self.gregorian.range(of: .day, in: .month, for: Self.date(year, month, 1))?.count ?? 28
            return Self.date(year, month, min(max(day, 1), length))
        }
        set {
            guard newValue >= Self.date(1, 1, 1), newValue <= Self.date(9999, 12, 31) else { return }
            let parts = Self.gregorian.dateComponents([.year, .month, .day], from: newValue)
            (year, month, day) = (parts.year ?? year, parts.month ?? month, parts.day ?? day)
        }
    }

    /// Plain date arithmetic: no time zone may shift a day.
    public static let gregorian: Calendar = {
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
        switch span {
        case .year: return Self.formatter("yyyy", locale).string(from: Self.date(year, 1, 1))
        case .month: return Self.formatter("MMMMyyyy", locale).string(from: Self.date(year, month, 1))
        case .day: return Self.formatter("EEEEMMMMdyyyy", locale).string(from: date)
        case .week:
            let formatter = DateIntervalFormatter()
            formatter.calendar = Self.gregorian
            formatter.timeZone = .gmt
            formatter.locale = locale
            formatter.dateTemplate = "MMMMdyyyy"
            return formatter.string(from: weekStart, to: Self.gregorian.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart)
        }
    }

    /// The month alone, as over the months of a year.
    func monthName(locale: Locale = .current) -> String { Self.formatter("LLLL", locale).string(from: Self.date(year, month, 1)) }

    private var weekStart: Date {
        let back = (Self.gregorian.component(.weekday, from: date) - firstWeekday + 7) % 7
        return Self.gregorian.date(byAdding: .day, value: -back, to: date) ?? date
    }

    /// Weekday names in the order of the columns: a letter each in a year, whole in a week, and short in a month.
    public func weekdayNames(locale: Locale = .current) -> [String] {
        let formatter = Self.formatter("EEE", locale)
        let names = switch span {
        case .year: formatter.veryShortStandaloneWeekdaySymbols ?? []
        case .month: formatter.shortStandaloneWeekdaySymbols ?? []
        case .week, .day: formatter.standaloneWeekdaySymbols ?? []
        }
        return (0..<7).map { names[(firstWeekday - 1 + $0) % 7] }
    }

    public struct Cell: Equatable, Sendable {
        public var key: String
        public var day: Int
        /// Only in a day, whose first row is for the whole of it.
        public var hour: Int?
        public var isInMonth: Bool
        public var isSunday: Bool
        public var row: Int
        public var column: Int
    }

    /// Whole weeks: four to six rows of seven, with the neighboring months' days at the ends. A week is one row, a day has a row
    /// for itself and one for each hour, and a year has its days in `months`.
    public var cells: [Cell] {
        switch span {
        case .year: []
        case .month: monthCells
        case .week: (0..<7).map { index in
            let parts = Self.gregorian.dateComponents([.year, .month, .day, .weekday],
                                                      from: Self.gregorian.date(byAdding: .day, value: index, to: weekStart) ?? weekStart)
            return Cell(key: Self.key(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0), day: parts.day ?? 0,
                        isInMonth: true, isSunday: parts.weekday == 1, row: 0, column: index)
        }
        case .day: dayCells
        }
    }

    private var dayCells: [Cell] {
        let parts = Self.gregorian.dateComponents([.year, .month, .day], from: date), number = parts.day ?? 0
        let key = Self.key(year: parts.year ?? 0, month: parts.month ?? 0, day: number)
        return [Cell(key: key, day: number, isInMonth: true, isSunday: false, row: 0, column: 0)] + (firstHour...lastHour).map {
            Cell(key: key + String(format: "T%02d", $0), day: number, hour: $0, isInMonth: true, isSunday: false, row: $0 - firstHour + 1, column: 0)
        }
    }

    /// The date in a square, or the time beside a row of a day.
    public func label(of cell: Cell, locale: Locale = .current) -> String {
        guard span == .day else { return String(cell.day) }
        return cell.hour.map { hourName($0, locale: locale) } ?? "All day"
    }

    public func hourName(_ hour: Int, locale: Locale = .current) -> String {
        if usesTwentyFourHours { return String(format: "%d:00", hour) }
        let formatter = Self.formatter("h", locale)
        formatter.dateFormat = "h a"
        return formatter.string(from: Date(timeIntervalSinceReferenceDate: Double(hour) * 3600))
    }

    /// The months of its year, all with six rows so that they line up.
    var months: [CalendarGrid] {
        (1...12).map { number in
            var calendar = self
            (calendar.month, calendar.alwaysSixWeeks) = (number, true)
            return calendar
        }
    }

    var monthCells: [Cell] {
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

    /// Whether a day is shown and can be written in.
    public func isWritable(_ key: String) -> Bool { cells.contains { $0.key == key && isWritable($0) } }

    /// The day `count` days after `key`, if it can be written in.
    public func day(after key: String, by count: Int) -> String? {
        let keys = cells.filter(isWritable).map(\.key)
        guard let index = keys.firstIndex(of: key), keys.indices.contains(index + count) else { return nil }
        return keys[index + count]
    }
}

/// Where the parts of a calendar are on the page. A week has its days side by side in a wide frame, and one below the other in a tall one.
/// A day's hours are always below each other.
public struct CalendarLayout: Sendable {
    public struct Placed: Sendable {
        public var cell: CalendarGrid.Cell
        public var isWritable: Bool
        public var frame: CGRect
        public var number: CGRect
        public var note: CGRect
    }

    public let title: CGRect
    public let weekdays: [CGRect]
    public let grid: CGRect
    public let days: [Placed]
    /// The lines of the grid, from side to side and from top to bottom.
    let rows: [CGFloat]
    let columns: [CGFloat]
    /// A year's months.
    let months: [Month]

    /// A small month of a year, which can't be written in.
    struct Month {
        var calendar: CalendarGrid
        var name: CGRect
        var weekdays: [CGRect]
        var days: [(cell: CalendarGrid.Cell, frame: CGRect)]

        init(_ calendar: CalendarGrid, in frame: CGRect) {
            self.calendar = calendar
            // As many heights of a row as the text needs, but never more than half.
            let (name, rest) = frame.divided(atDistance: min(calendar.monthStyle.size * 1.5, frame.height / 4), from: .minYEdge)
            let (names, grid) = rest.divided(atDistance: min(calendar.weekdayStyle.size * 1.6, frame.height / 6), from: .minYEdge)
            let width = frame.width / 7, height = grid.height / 6
            self.name = name
            weekdays = (0..<7).map { CGRect(x: names.minX + CGFloat($0) * width, y: names.minY, width: width, height: names.height) }
            days = calendar.monthCells.filter(\.isInMonth).map {
                ($0, CGRect(x: grid.minX + CGFloat($0.column) * width, y: grid.minY + CGFloat($0.row) * height, width: width, height: height))
            }
        }
    }

    public init(_ calendar: CalendarGrid, in frame: CGRect) {
        let titleHeight = calendar.showsTitle ? calendar.titleStyle.size * 1.5 : 0
        let isTall = frame.height > frame.width
        if calendar.span == .year || calendar.span == .day || calendar.span == .week && isTall {
            let (title, grid) = frame.divided(atDistance: min(titleHeight, frame.height / 2), from: .minYEdge)
            self.title = title
            self.grid = grid
            if calendar.span == .year {
                let across = isTall ? 3 : 4, down = 12 / across
                let gap = min(grid.width, grid.height) * 0.03
                let width = (grid.width + gap) / CGFloat(across), height = (grid.height + gap) / CGFloat(down)
                months = calendar.months.enumerated().map { index, month in
                    Month(month, in: CGRect(x: grid.minX + CGFloat(index % across) * width, y: grid.minY + CGFloat(index / across) * height,
                                            width: width - gap, height: height - gap))
                }
                (weekdays, days, rows, columns) = ([], [], [], [])
                return
            }
            let cells = calendar.cells, isDay = calendar.span == .day
            let height = grid.height / CGFloat(cells.count), side = grid.width * (isDay ? 0.16 : 0.22)
            let nameHeight = isDay ? 0 : min(calendar.weekdayStyle.size * 1.6, height / 2)
            months = []
            rows = (0...cells.count).map { grid.minY + CGFloat($0) * height }
            columns = [grid.minX, grid.minX + side, grid.maxX]
            let lines = rows
            weekdays = (0..<(isDay ? 0 : 7)).map { CGRect(x: grid.minX, y: lines[$0], width: side, height: nameHeight).insetBy(dx: min(3, side / 4), dy: 0) }
            days = cells.enumerated().map { index, cell in
                let frame = CGRect(x: grid.minX, y: lines[index], width: grid.width, height: height)
                let (label, rest) = frame.divided(atDistance: side, from: .minXEdge)
                return Placed(cell: cell, isWritable: true, frame: frame,
                              number: CGRect(x: label.minX, y: label.minY + nameHeight, width: side, height: height - nameHeight).insetBy(dx: min(3, side / 4), dy: 0),
                              note: rest.insetBy(dx: min(6, rest.width / 8), dy: min(4, height / 8)))
            }
            return
        }
        months = []
        // Never more than half the height, so the days keep some room in a small frame.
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
        let rowCount = (cells.last?.row ?? 0) + 1, rowHeight = grid.height / CGFloat(rowCount)
        rows = (0...rowCount).map { grid.minY + grid.height * CGFloat($0) / CGFloat(rowCount) }
        columns = (0...7).map { grid.minX + grid.width * CGFloat($0) / 7 }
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
