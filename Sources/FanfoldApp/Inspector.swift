import AppKit
import FanfoldKit
import SwiftUI

/// Settings of what is selected, or of the page.
struct Inspector: View {
    @Binding var package: ProjectPackage
    let state: EditorState
    let editor: Editor

    var body: some View {
        Form {
            if !editor.chosen.isEmpty { ArrangeControls(editor: editor) }
            if let id = state.selection, let object = package[id] {
                switch object.content {
                case .text(let box): TextControls(box: content(id, box) { .text($0) })
                case .headline(let headline): HeadlineControls(headline: content(id, headline) { .headline($0) })
                case .calendar(let calendar): CalendarControls(calendar: content(id, calendar) { .calendar($0) }, day: state.day)
                case .border(let border): BorderControls(border: content(id, border) { .border($0) }, change: { state.showArt(.borders) })
                case .line: LineControls { state.showArt(.lines) }
                case .shape(let shape): ShapeControls(shape: content(id, shape) { .shape($0) }, picture: choosePicture)
                case .picture: EmptyView()
                }
                PlacementControls(object: Binding { package[id] ?? object } set: { package[id] = $0 })
            } else if editor.chosen.isEmpty {
                PageControls(project: $package.project)
                Section(package.project.kind == .card ? "Background of the \(state.panel.rawValue.capitalized)" : "Background") {
                    FillControls(fill: $package.project.backgrounds[state.panel], picture: choosePicture)
                }
                RetroControls(retro: $package.project.retro, kind: package.project.kind)
            }
        }
        .formStyle(.grouped)
    }

    private func choosePicture() -> Fill? {
        let choice = NSOpenPanel()
        choice.allowedContentTypes = [.image, .pdf]
        choice.message = "Choose a picture to fill it with"
        guard choice.runModal() == .OK, let url = choice.url else { return nil }
        do {
            guard let fill = package.addFill(try Data(contentsOf: url), type: url.pathExtension) else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: url])
            }
            return fill
        } catch {
            NSAlert(error: error).runModal()
            return nil
        }
    }

    private func content<Value>(_ id: UUID, _ value: Value, _ wrap: @escaping (Value) -> PageObject.Content) -> Binding<Value> {
        Binding { value } set: {
            let new = wrap($0)
            package.changeText(in: id) { $0[id]?.content = new }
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
            Text("Select something on the page to change it. Double-click text or a calendar day to type. Shift-click, or drag around things, to select several.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

/// The look of a dot-matrix printer, for all of the project.
private struct RetroControls: View {
    @Binding var retro: Retro?
    let kind: Project.Kind

    private func part<Value>(_ path: WritableKeyPath<Retro, Value>) -> Binding<Value> {
        Binding { (retro ?? Retro())[keyPath: path] } set: { retro?[keyPath: path] = $0 }
    }

    var body: some View {
        Section("Retro Look") {
            Toggle("Print as dots", isOn: Binding { retro != nil } set: { retro = $0 ? .suggested(for: kind) : nil })
            if retro != nil {
                Picker("Dots", selection: part(\.dots)) {
                    ForEach(Retro.Dots.allCases, id: \.self) { Text($0.rawValue.capitalized) }
                }
                .pickerStyle(.segmented)
                .help("Small dots keep small words readable")
                Picker("Ribbon", selection: part(\.ribbon)) {
                    ForEach(Retro.Ribbon.allCases, id: \.self) { Text($0 == .color ? "Four Colors" : $0.rawValue.capitalized) }
                }
                Toggle("Patterns for shades", isOn: part(\.hasPatterns))
                    .help("Colors and shades become patterns of dots; otherwise each is all ink or all paper")
            }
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

private struct ShapeControls: View {
    @Binding var shape: DrawnShape
    let picture: () -> Fill?

    var body: some View {
        Section("Shape") {
            // An old project's own shape can be changed for one of these, but not back.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(DrawnShape.Form.offered.filter { $0 != .line }, id: \.self) { form in
                    Button { shape.form = form } label: {
                        SwiftUI.Canvas { context, size in
                            context.fill(Path(DrawnShape(form).path(in: CGRect(origin: .zero, size: size).insetBy(dx: 12, dy: 5))), with: .foreground)
                        }
                        .frame(height: 30)
                        .foregroundStyle(shape.form == form ? Color.white : Color.primary)
                        .background(shape.form == form ? Color.accentColor : Color.primary.opacity(0.06), in: .rect(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help(form.label)
                    .accessibilityLabel(form.label)
                    .accessibilityAddTraits(shape.form == form ? .isSelected : [])
                }
            }
            .disabled(shape.form == .line)
        }
        if shape.form != .line { Section("Fill") { FillControls(fill: $shape.fill, picture: picture) } }
        Section(shape.form == .line ? "Line" : "Outline") {
            if shape.form == .line {
                StyleColor("Color", color: Binding { shape.outline ?? .black } set: { shape.outline = $0 })
            } else {
                OptionalColor("Outline", color: $shape.outline, initial: .black)
            }
            if shape.outline != nil {
                LabeledContent("Thickness") {
                    TextField("Thickness", value: Binding { shape.outlineWidth } set: { shape.outlineWidth = min(max($0, 0.25), 72) },
                              format: .number.precision(.fractionLength(0...2)))
                        .labelsHidden()
                        .frame(width: 60)
                }
            }
        }
    }
}

/// Nothing, a color, a blend of two or a picture.
private struct FillControls: View {
    @Binding var fill: Fill?
    let picture: () -> Fill?

    private enum Kind: String, CaseIterable { case none, color, blend, picture }

    private enum Direction: String, CaseIterable {
        case down, across, diagonal, round
        var angle: Double { self == .across ? 0 : self == .diagonal ? 45 : 90 }
    }

    private var kind: Kind {
        switch fill {
        case nil: .none
        case .color: .color
        case .blend: .blend
        case .picture: .picture
        }
    }

    /// The color to start with when the kind changes.
    private var color: RGBA {
        switch fill {
        case .color(let color): color
        case .blend(let blend): blend.stops.first?.color ?? .white
        default: RGBA(red: 150, green: 200, blue: 240)
        }
    }

    var body: some View {
        Picker("Fill", selection: Binding { kind } set: { new in
            switch new {
            case .none: fill = nil
            case .color: fill = .color(color)
            case .blend: fill = .blend(Blend(color, .white))
            case .picture: if let chosen = picture() { fill = chosen }
            }
        }) {
            ForEach(Kind.allCases, id: \.self) { Text($0.rawValue.capitalized) }
        }
        switch fill {
        case nil: EmptyView()
        case .color(let color): StyleColor("Color", color: Binding { color } set: { fill = .color($0) })
        case .blend(let blend):
            if let first = blend.stops.indices.first, let last = blend.stops.indices.last {
                stop("First color", blend, first)
                stop("Second color", blend, last)
            }
            Picker("Direction", selection: Binding { direction(of: blend) } set: { new in
                guard let new else { return }
                fill = .blend(Blend(blend.stops, angle: new.angle, isRound: new == .round))
            }) {
                if direction(of: blend) == nil { Text("Other").tag(Direction?.none) }
                ForEach(Direction.allCases, id: \.self) { Text($0.rawValue.capitalized).tag(Direction?.some($0)) }
            }
        case .picture: Button("Change Picture…") { if let chosen = picture() { fill = chosen } }
        }
    }

    private func stop(_ name: String, _ blend: Blend, _ index: Int) -> some View {
        StyleColor(name, color: Binding { blend.stops[index].color } set: {
            var blend = blend
            blend.stops[index].color = $0
            fill = .blend(blend)
        })
    }

    private func direction(of blend: Blend) -> Direction? {
        blend.isRound ? .round : Direction.allCases.first { $0 != .round && $0.angle == blend.angle }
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
    @Binding var calendar: CalendarGrid
    let day: String?

    var body: some View {
        Section("Calendar") {
            SpanPicker(calendar: $calendar)
            CalendarDate(calendar: $calendar)
        }
        if let day, let cell = calendar.cells.first(where: { $0.key == day && calendar.isWritable($0) }) {
            Section(calendar.span == .day ? calendar.label(of: cell) : "Day \(cell.day)") {
                StyleControls(style: Binding { calendar[day: day].style ?? calendar.noteStyle } set: { calendar[day: day].style = $0 })
                OptionalColor("Background", color: $calendar[day: day].fill, initial: .paleGray)
                if calendar[day: day].style != nil {
                    Button(calendar.span == .day ? "Use the Look of the Other Hours" : "Use the Look of the Other Days") { calendar[day: day].style = nil }
                }
            }
        }
        Section(calendar.span == .day ? "Hours" : "Days") {
            if calendar.span == .day { HourControls(calendar: $calendar) } else { FirstWeekdayPicker(calendar: $calendar) }
            if calendar.span == .month {
                Toggle("Dates of neighboring months", isOn: $calendar.showsNeighborDays)
                Toggle("Write in neighboring months", isOn: $calendar.writesInNeighborDays)
                Toggle("Always six weeks", isOn: $calendar.alwaysSixWeeks)
            }
            if calendar.span != .day {
                StyleColor("Sundays", color: Binding { calendar.sundayColor } set: {
                    calendar.sundayColor = $0
                    calendar.sundayNameColor = nil
                })
            }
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
        if calendar.span == .year { Section("Month Names") { StyleControls(style: $calendar.monthStyle) } }
        if calendar.span != .day { Section("Weekday Names") { StyleControls(style: $calendar.weekdayStyle) } }
        Section(calendar.span == .day ? "Times" : "Dates") { StyleControls(style: $calendar.numberStyle, aligns: false) }
        if calendar.span != .year { Section(calendar.span == .day ? "Text in Hours" : "Text in Days") { StyleControls(style: $calendar.noteStyle) } }
    }
}

private struct ArrangeControls: View {
    let editor: Editor

    var body: some View {
        Section(editor.chosen.count == 1 ? "Align with the Page" : "\(editor.chosen.count) Objects") {
            HStack(spacing: 4) {
                ForEach(Lineup.allCases, id: \.self) { lineup in
                    Button { editor.align(lineup) } label: { Image(systemName: lineup.symbol).frame(maxWidth: .infinity) }
                        .help("Align \(lineup.label)")
                        .accessibilityLabel("Align \(lineup.label)")
                }
            }
            if editor.chosen.count > 1 {
                if editor.canDistribute {
                    LabeledContent("Space evenly") {
                        Button("Across") { editor.distribute(across: true) }
                        Button("Down") { editor.distribute(across: false) }
                    }
                }
                HStack {
                    Button("Group") { editor.group() }
                    Button("Ungroup") { editor.ungroup() }.disabled(!editor.isGrouped)
                }
                Text("Double-click one object of a group to change only that one.").font(.callout).foregroundStyle(.secondary)
            }
        }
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

extension DrawnShape.Form {
    /// Those to choose from.
    static let offered = allCases.filter { $0 != .custom }

    var label: String {
        switch self {
        case .rounded: "Rounded Rectangle"
        case .custom: "Shape"
        default: rawValue.capitalized
        }
    }
}

private extension Headline.Shape {
    var label: String {
        switch self {
        case .waveBack: "Wave Back"
        case .bow: "Gentle Curve, Upright Letters"
        case .sag: "Gentle Curve Down, Upright Letters"
        case .hoop: "Curve, Upright Letters"
        case .cradle: "Curve Down, Upright Letters"
        case .halfCircle: "Half Circle"
        case .halfCircleDown: "Half Circle Down"
        case .ripple: "Ripple"
        case .rippleBack: "Ripple Back"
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
