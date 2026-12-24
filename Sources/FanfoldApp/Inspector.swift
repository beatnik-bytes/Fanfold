import AppKit
import FanfoldKit
import SwiftUI

/// Settings of what is selected, or of the page.
struct Inspector: View {
    @Binding var package: ProjectPackage
    let state: EditorState

    var body: some View {
        Form {
            if let id = state.selection, let object = package[id] {
                switch object.content {
                case .text(let box): TextControls(box: content(id, box) { .text($0) })
                case .headline(let headline): HeadlineControls(headline: content(id, headline) { .headline($0) })
                case .calendar(let calendar): CalendarControls(calendar: content(id, calendar) { .calendar($0) }, day: state.day)
                case .border(let border): BorderControls(border: content(id, border) { .border($0) }, change: { state.showArt(.borders) })
                case .line: LineControls { state.showArt(.lines) }
                case .picture: EmptyView()
                }
                PlacementControls(object: Binding { package[id] ?? object } set: { package[id] = $0 })
            } else {
                PageControls(project: $package.project)
            }
        }
        .formStyle(.grouped)
    }

    private func content<Value>(_ id: UUID, _ value: Value, _ wrap: @escaping (Value) -> PageObject.Content) -> Binding<Value> {
        Binding { value } set: {
            package[id]?.content = wrap($0)
            package.growToFit(id)
        }
    }
}

private struct PageControls: View {
    @Binding var project: Project

    private func inches(_ points: CGFloat) -> String { Double(points / 72).formatted(.number.precision(.fractionLength(0...2))) }

    var body: some View {
        Section(project.kind == .card ? "Card" : project.kind == .banner ? "Banner" : "Page") {
            Picker("Paper", selection: Binding { project.paper } set: { project.setSheet(paper: $0) }) {
                ForEach(Project.Paper.allCases, id: \.self) { Text($0.label) }
            }
            if let fold = project.fold {
                Picker("Fold", selection: Binding { fold } set: { project.setSheet(fold: $0) }) {
                    Text("Quarter").tag(Fold.quarter)
                    Text("Half").tag(Fold.half)
                }
                .pickerStyle(.segmented)
            }
            if let length = project.length {
                Stepper(value: Binding { length } set: { project.setSheet(length: $0) }, in: 1...Project.longest) {
                    LabeledContent("Length", value: length == 1 ? "1 sheet" : "\(length) sheets")
                }
            }
            Picker(project.kind == .card ? "Shape" : project.kind == .banner ? "Direction" : "Orientation",
                   selection: Binding { project.orientation } set: { project.setSheet(orientation: $0) }) {
                ForEach(Project.Orientation.allCases, id: \.self) { Text(project.kind == .banner ? ($0 == .wide ? "Across" : "Down") : $0.label) }
            }
            .pickerStyle(.segmented)
            if project.kind == .card || project.kind == .banner {
                let size = project.size(of: .front)
                LabeledContent(project.kind == .card ? "Folded size" : "Size", value: "\(inches(size.width)) × \(inches(size.height)) in")
            }
        }
        Section {
            Text("Select something on the page to change it. Double-click text or a calendar day to type.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct TextControls: View {
    @Binding var box: TextBox

    var body: some View {
        Section("Text") {
            StyleControls(style: $box.style)
            Picker("Position", selection: $box.vertical) {
                ForEach(TextBox.Vertical.allCases, id: \.self) { Text($0.rawValue.capitalized) }
            }
        }
        Section("Box") {
            OptionalColor("Background", color: $box.fill, initial: .paleGray)
            OptionalColor("Outline", color: $box.border, initial: .black)
            if box.border != nil {
                LabeledContent("Outline thickness") {
                    TextField("Outline thickness", value: Binding { box.borderWidth } set: { box.borderWidth = min(max($0, 0.25), 24) },
                              format: .number.precision(.fractionLength(0...2)))
                        .labelsHidden()
                        .frame(width: 60)
                }
            }
        }
    }
}

private struct HeadlineControls: View {
    @Binding var headline: Headline

    var body: some View {
        Section("Headline") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(Headline.Shape.allCases, id: \.self) { shape in
                    Button { headline.shape = shape } label: {
                        SwiftUI.Canvas { context, size in
                            // The shape itself, as in the old Print Shop.
                            context.fill(Path(shape.outline(in: CGRect(origin: .zero, size: size).insetBy(dx: 5, dy: 5))), with: .foreground)
                        }
                        .frame(height: 30)
                        .foregroundStyle(headline.shape == shape ? Color.white : Color.primary)
                        .background(headline.shape == shape ? Color.accentColor : Color.primary.opacity(0.06), in: .rect(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help(shape.label)
                    .accessibilityLabel(shape.label)
                    .accessibilityAddTraits(headline.shape == shape ? .isSelected : [])
                }
            }
            StyleControls(style: $headline.style, aligns: false, sizes: false)
            OptionalColor("Second color", color: $headline.bottomColor, initial: .red)
            OptionalColor("Outline", color: $headline.outline, initial: .black)
            if headline.outline != nil {
                LabeledContent("Outline thickness") {
                    TextField("Outline thickness", value: Binding { headline.outlineWidth } set: { headline.outlineWidth = min(max($0, 0.25), 24) },
                              format: .number.precision(.fractionLength(0...2)))
                        .labelsHidden()
                        .frame(width: 60)
                }
            }
            OptionalColor("Shadow", color: $headline.shadow, initial: .gray)
        }
    }
}

private struct BorderControls: View {
    @Binding var border: Border
    let change: () -> Void

    var body: some View {
        Section("Border") {
            Slider(value: $border.thickness, in: Border.thicknesses) { Text("Thickness") }
            Button("Change Border…", action: change).help("Double-click another border in the art library")
        }
    }
}

private struct LineControls: View {
    let change: () -> Void

    var body: some View {
        Section("Line") {
            Button("Change Line…", action: change).help("Double-click another line in the art library")
        }
    }
}

private struct CalendarControls: View {
    @Binding var calendar: MonthCalendar
    let day: String?

    private static let months = DateFormatter().standaloneMonthSymbols ?? []
    private static let weekdays = DateFormatter().standaloneWeekdaySymbols ?? []

    var body: some View {
        Section("Month") {
            HStack {
                Button("Previous Month", systemImage: "chevron.left") { calendar.move(byMonths: -1) }
                Picker("Month", selection: $calendar.month) {
                    ForEach(1...12, id: \.self) { Text(Self.months[$0 - 1]) }
                }
                TextField("Year", value: Binding { calendar.year } set: { calendar.year = min(max($0, 1), 9999) },
                          format: .number.grouping(.never))
                    .frame(width: 52)
                Button("Next Month", systemImage: "chevron.right") { calendar.move(byMonths: 1) }
            }
            .labelsHidden()
            .labelStyle(.iconOnly)
        }
        if let day, let number = Int(day.suffix(2)) {
            Section("Day \(number)") {
                StyleControls(style: Binding { calendar[day: day].style ?? calendar.noteStyle } set: { calendar[day: day].style = $0 })
                OptionalColor("Background", color: $calendar[day: day].fill, initial: .paleGray)
                if calendar[day: day].style != nil {
                    Button("Use the Look of the Other Days") { calendar[day: day].style = nil }
                }
            }
        }
        Section("Days") {
            Picker("Week starts on", selection: $calendar.firstWeekday) {
                ForEach(1...7, id: \.self) { Text(Self.weekdays[$0 - 1]) }
            }
            Toggle("Dates of neighboring months", isOn: $calendar.showsNeighborDays)
            Toggle("Write in neighboring months", isOn: $calendar.writesInNeighborDays)
            Toggle("Always six weeks", isOn: $calendar.alwaysSixWeeks)
            StyleColor("Sundays", color: Binding { calendar.sundayColor } set: {
                calendar.sundayColor = $0
                calendar.sundayNameColor = nil
            })
            StyleColor("Lines", color: $calendar.lineColor)
            LabeledContent("Line thickness") {
                TextField("Line thickness", value: Binding { calendar.lineWidth } set: { calendar.lineWidth = min(max($0, 0.25), 12) },
                          format: .number.precision(.fractionLength(0...2)))
                    .labelsHidden()
                    .frame(width: 60)
            }
        }
        Section("Title") {
            Toggle("Show title", isOn: $calendar.showsTitle)
            if calendar.showsTitle { StyleControls(style: $calendar.titleStyle) }
        }
        Section("Weekday Names") { StyleControls(style: $calendar.weekdayStyle) }
        Section("Dates") { StyleControls(style: $calendar.numberStyle, aligns: false) }
        Section("Text in Days") { StyleControls(style: $calendar.noteStyle) }
    }
}

private struct PlacementControls: View {
    @Binding var object: PageObject

    var body: some View {
        Section("Size and Position (inches)") {
            Grid {
                GridRow {
                    inches("Left", $object.frame.origin.x)
                    inches("Top", $object.frame.origin.y)
                }
                GridRow {
                    inches("Width", Binding { object.frame.width } set: { object.frame.size.width = max($0, PageObject.minimumSide) })
                    inches("Height", Binding { object.frame.height } set: { object.frame.size.height = max($0, PageObject.minimumSide) })
                }
            }
            LabeledContent("Rotation") {
                HStack {
                    TextField("Rotation", value: $object.rotation, format: .number.precision(.fractionLength(0...1))).labelsHidden()
                    Stepper("Rotation", value: $object.rotation, step: 5).labelsHidden()
                }
                .frame(width: 90)
            }
            LabeledContent("Opacity") {
                TextField("Opacity", value: Binding { object.opacity } set: { object.opacity = min(max($0, 0), 1) }, format: .percent)
                    .labelsHidden()
                    .frame(width: 60)
            }
        }
    }

    private func inches(_ name: String, _ value: Binding<CGFloat>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            TextField(name, value: Binding { Double(value.wrappedValue) / 72 } set: { value.wrappedValue = $0 * 72 },
                      format: .number.precision(.fractionLength(0...2)))
                .labelsHidden()
        }
    }
}

private struct StyleControls: View {
    @Binding var style: TextStyle
    var aligns = true
    /// A headline's size comes from its frame.
    var sizes = true

    private static let families = NSFontManager.shared.availableFontFamilies

    var body: some View {
        Picker("Font", selection: $style.family) {
            // Fonts this Mac doesn't have stay chosen, and say so.
            if !Self.families.contains(style.family) { Text("\(style.family) (missing)").tag(style.family) }
            ForEach(Self.families, id: \.self) { Text($0) }
        }
        HStack {
            if sizes {
                TextField("Size", value: Binding { style.size } set: { style.size = min(max($0, 4), 400) },
                          format: .number.precision(.fractionLength(0...1)))
                    .frame(width: 44)
                Stepper("Size", value: $style.size, in: 4...400)
            }
            Spacer()
            Toggle("Bold", systemImage: "bold", isOn: $style.bold)
            Toggle("Italic", systemImage: "italic", isOn: $style.italic)
            StyleColor("Color", color: $style.color)
        }
        .labelsHidden()
        .toggleStyle(.button)
        .labelStyle(.iconOnly)
        if aligns {
            Picker("Alignment", selection: $style.alignment) {
                Label("Left", systemImage: "text.alignleft").tag(TextStyle.Alignment.left)
                Label("Center", systemImage: "text.aligncenter").tag(TextStyle.Alignment.center)
                Label("Right", systemImage: "text.alignright").tag(TextStyle.Alignment.right)
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
        }
    }
}

private struct StyleColor: View {
    let name: String
    @Binding var color: RGBA

    init(_ name: String, color: Binding<RGBA>) {
        self.name = name
        _color = color
    }

    var body: some View {
        ColorPicker(name, selection: Binding { color.cgColor } set: { if let new = RGBA(cgColor: $0) { color = new } })
    }
}

private struct OptionalColor: View {
    let name: String
    @Binding var color: RGBA?
    let initial: RGBA

    init(_ name: String, color: Binding<RGBA?>, initial: RGBA) {
        self.name = name
        _color = color
        self.initial = initial
    }

    var body: some View {
        LabeledContent(name) {
            HStack {
                if color != nil { StyleColor(name, color: Binding { color ?? initial } set: { color = $0 }) }
                Toggle(name, isOn: Binding { color != nil } set: { color = $0 ? initial : nil })
            }
            .labelsHidden()
        }
    }
}

private extension Headline.Shape {
    var label: String {
        switch self {
        case .waveBack: "Wave Back"
        default: rawValue.capitalized
        }
    }
}

private extension Project.Paper {
    var label: String {
        switch self {
        case .letter: "US Letter"
        case .legal: "US Legal"
        case .a4: "A4"
        case .tabloid: "Tabloid"
        }
    }
}

private extension Project.Orientation {
    var label: String {
        switch self {
        case .tall: "Tall"
        case .wide: "Wide"
        }
    }
}
