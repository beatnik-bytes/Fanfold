import FanfoldKit
import SwiftUI

extension CalendarGrid {
    /// This year, month or week.
    static func now(_ span: Span) -> CalendarGrid {
        let now = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: .now)
        return CalendarGrid(span, year: now.year ?? 2026, month: now.month ?? 1, day: now.day ?? 1, firstWeekday: Calendar.current.firstWeekday)
    }
}

extension CalendarGrid.Span {
    var label: String { rawValue.capitalized }
}

struct SpanPicker: View {
    @Binding var calendar: CalendarGrid

    var body: some View {
        Picker("Shows a", selection: $calendar.span) { ForEach(CalendarGrid.Span.allCases, id: \.self) { Text($0.label) } }
            .pickerStyle(.segmented)
    }
}

struct FirstWeekdayPicker: View {
    @Binding var calendar: CalendarGrid
    private static let weekdays = DateFormatter().standaloneWeekdaySymbols ?? []

    var body: some View {
        Picker("Week starts on", selection: $calendar.firstWeekday) { ForEach(1...7, id: \.self) { Text(Self.weekdays[$0 - 1]) } }
    }
}

/// Chooses the year, the month or the week, with arrows to the ones before and after.
struct CalendarDate: View {
    @Binding var calendar: CalendarGrid
    private static let months = DateFormatter().standaloneMonthSymbols ?? []

    var body: some View {
        let name = calendar.span.label
        HStack {
            Button("Previous \(name)", systemImage: "chevron.left") { calendar.move(by: -1) }
            switch calendar.span {
            case .year: year
            case .month:
                Picker("Month", selection: $calendar.month) { ForEach(1...12, id: \.self) { Text(Self.months[$0 - 1]) } }
                year
            case .week:
                // The calendar counts its days in Greenwich, wherever the Mac is.
                DatePicker("A day of the week", selection: $calendar.date, displayedComponents: .date)
                    .environment(\.timeZone, .gmt)
                    .environment(\.calendar, CalendarGrid.gregorian)
            }
            Button("Next \(name)", systemImage: "chevron.right") { calendar.move(by: 1) }
        }
        .labelsHidden()
        .labelStyle(.iconOnly)
    }

    private var year: some View {
        TextField("Year", value: Binding { calendar.year } set: { calendar.year = min(max($0, 1), 9999) }, format: .number.grouping(.never))
            .frame(width: 52)
    }
}
