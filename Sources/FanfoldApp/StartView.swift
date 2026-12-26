import FanfoldKit
import SwiftUI

/// What a new document asks first.
struct StartView: View {
    let start: (Project?) -> Void
    let use: (PrintShopImport) -> Void
    let importOld: () -> Void
    private enum Step { case kind, card, calendar, banner, design }
    @State private var step = Step.kind

    var body: some View {
        switch step {
        case .card: CardStart(back: { step = .kind }, start: start)
        case .calendar: CalendarStart(back: { step = .kind }, start: start)
        case .banner: BannerStart(back: { step = .kind }, start: start)
        case .design: DesignStart(back: { step = .kind }, use: use)
        case .kind:
            VStack(spacing: 20) {
                Text("What would you like to make?").font(.title2.bold())
                HStack(spacing: 16) {
                    tile("Greeting Card", "Folds from one sheet", "greetingcard") { step = .card }
                    tile("Calendar", "A year, month, week or day", "calendar") { step = .calendar }
                    tile("Banner", "Sheets taped end to end", "flag") { step = .banner }
                    tile("Sign", "One blank page", "doc") { start(nil) }
                }
                HStack(spacing: 12) {
                    Button("Start From a Ready-Made Design…") { step = .design }
                    Button("Open an Old Print Shop Project…", action: importOld)
                }
            }
            .padding(28)
        }
    }

    private func tile(_ name: String, _ detail: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 44, weight: .light)).frame(height: 56)
                Text(name).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            .frame(width: 158, height: 140)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 14))
    }
}

/// The card's fold and words, with a look at its front and inside.
private struct CardStart: View {
    let back: () -> Void
    let start: (Project?) -> Void
    @State private var fold = Fold.quarter
    @State private var orientation = Project.Orientation.tall
    @State private var greeting = Greeting.birthday

    private var project: Project { .card(fold, orientation: orientation, greeting: greeting) }

    var body: some View {
        VStack(spacing: 20) {
            Text("Greeting Card").font(.title2.bold())
            HStack(alignment: .top, spacing: 24) {
                Form {
                    Picker("Fold", selection: $fold) {
                        Text("Quarter-fold: print one side, fold twice").tag(Fold.quarter)
                        Text("Half-fold: print both sides, fold once").tag(Fold.half)
                    }
                    .pickerStyle(.radioGroup)
                    Picker("Shape", selection: $orientation) {
                        Text("Tall").tag(Project.Orientation.tall)
                        Text("Wide").tag(Project.Orientation.wide)
                    }
                    .pickerStyle(.segmented)
                    Picker("Words", selection: $greeting) {
                        ForEach(Greeting.allCases, id: \.self) { Text($0.label) }
                    }
                }
                .frame(width: 340)
                HStack(spacing: 12) {
                    PanelImage(package: ProjectPackage(project: project), panel: .front)
                    PanelImage(package: ProjectPackage(project: project), panel: .inside)
                }
                .frame(width: 330, height: 200)
            }
            HStack {
                Button("Back", action: back).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Make Card") { start(project) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
    }
}

/// What the calendar shows, and its shape.
private struct CalendarStart: View {
    let back: () -> Void
    let start: (Project?) -> Void
    @State private var calendar = CalendarGrid.now(.month)
    @State private var orientation = Project.Orientation.tall

    private var project: Project { .calendar(calendar, orientation: orientation) }

    var body: some View {
        VStack(spacing: 20) {
            Text("Calendar").font(.title2.bold())
            HStack(alignment: .top, spacing: 24) {
                Form {
                    SpanPicker(calendar: $calendar)
                    LabeledContent(calendar.span.label) { CalendarDate(calendar: $calendar) }
                    Picker("Shape", selection: $orientation) {
                        Text("Tall").tag(Project.Orientation.tall)
                        Text("Wide").tag(Project.Orientation.wide)
                    }
                    .pickerStyle(.segmented)
                    if calendar.span == .day { HourControls(calendar: $calendar) } else { FirstWeekdayPicker(calendar: $calendar) }
                    Text(calendar.span == .year ? "The days of a year are too small to write in."
                        : calendar.span == .day ? "Double-click an hour to write in it." : "Double-click a day to write in it.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .frame(width: 340)
                PanelImage(package: ProjectPackage(project: project), panel: .front).frame(width: 300, height: 300)
            }
            HStack {
                Button("Back", action: back).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Make Calendar") { start(project) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
    }
}

/// The banner's words, direction and length.
private struct BannerStart: View {
    let back: () -> Void
    let start: (Project?) -> Void
    @State private var words = "Welcome Home"
    @State private var orientation = Project.Orientation.wide
    /// nil is as long as the words need.
    @State private var length: Int?

    private var project: Project { .banner(words, orientation: orientation, length: length) }

    var body: some View {
        let project = project, sheets = project.length ?? 1
        VStack(spacing: 20) {
            Text("Banner").font(.title2.bold())
            Form {
                TextField("Words", text: $words)
                Picker("Direction", selection: $orientation) {
                    Text("Across").tag(Project.Orientation.wide)
                    Text("Down").tag(Project.Orientation.tall)
                }
                .pickerStyle(.segmented)
                Toggle("As long as the words need", isOn: Binding { length == nil } set: { length = $0 ? nil : sheets })
                Stepper(sheets == 1 ? "1 sheet" : "\(sheets) sheets", value: Binding { sheets } set: { length = $0 }, in: 1...Project.longest)
            }
            .frame(width: 420)
            PanelImage(package: ProjectPackage(project: project), panel: .front, scale: 0.25).frame(width: 640, height: 200)
            HStack {
                Button("Back", action: back).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Make Banner") { start(project) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
    }
}

private struct PanelImage: View {
    let package: ProjectPackage
    let panel: Panel
    var scale = 1.0

    var body: some View {
        if let image = PageRenderer(package).image(panel, scale: scale) {
            Image(decorative: image, scale: 1).resizable().scaledToFit().border(.separator)
        }
    }
}

/// The sheets as they come out of the printer, with their folds, and what to do with them.
struct SheetPreview: View {
    let package: ProjectPackage

    var body: some View {
        let project = package.project, sides = project.sheets.count
        ScrollView {
            LazyVStack(spacing: 16) {
                Text(Self.guide(project)).multilineTextAlignment(.center).frame(maxWidth: 520)
                ForEach(0..<sides, id: \.self) { side in
                    if let image = PageRenderer(package).sheetImage(side, scale: 1.5) {
                        if sides > 1 { Text(project.kind == .banner ? "Sheet \(side + 1)" : side == 0 ? "Outside" : "Inside").font(.headline) }
                        Image(decorative: image, scale: 1.5).resizable().scaledToFit()
                            .overlay {
                                GeometryReader { space in
                                    Path { path in
                                        let scale = space.size.width / project.sheetSize.width
                                        for fold in project.folds {
                                            path.move(to: CGPoint(x: fold.from.x * scale, y: fold.from.y * scale))
                                            path.addLine(to: CGPoint(x: fold.to.x * scale, y: fold.to.y * scale))
                                        }
                                    }
                                    .stroke(.gray, style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                                }
                            }
                            .shadow(radius: 4)
                            .frame(maxWidth: 560)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .underPageBackgroundColor))
        .accessibilityLabel("The sheet as it is printed")
    }

    static func guide(_ project: Project) -> String {
        if project.kind == .banner {
            return "Print all the sheets. From the second one on, cut off the edge with the small print at its marks, lay the cut edge on the marks of the "
                + "sheet before it, and tape them together."
        }
        return switch (project.fold, project.orientation) {
        case (.half, _):
            "One sheet, printed on both sides. If your printer can't turn the paper over, choose One Side at a Time when you print. "
                + "Then fold on the dashed line with the front outside."
        case (_, .tall): "Hold the print toward you. Fold the top half back and down, then the left half back, behind the front."
        case (_, .wide): "Hold the print toward you. Fold the left half back, then the top half back and down, behind the front."
        }
    }
}

extension Greeting {
    var label: String {
        switch self {
        case .blank: "None"
        case .birthday: "Birthday"
        case .thanks: "Thank You"
        case .holidays: "Holidays"
        case .congratulations: "Congratulations"
        case .getWell: "Get Well"
        case .thinkingOfYou: "Thinking of You"
        }
    }
}
