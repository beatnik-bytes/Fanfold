import CoreGraphics
import Foundation

/// Makes a page look as if it came out of a dot-matrix printer: every dot is either ink from the ribbon or bare paper.
public struct Retro: Codable, Equatable, Sendable {
    public enum Dots: String, Codable, CaseIterable, Sendable {
        case small, medium, large

        /// A dot's width in points. The Print Shop of 8-bit computers printed about as many as `medium`.
        public var size: Double {
            switch self {
            case .small: 0.5
            case .medium: 1
            case .large: 2
            }
        }
    }

    public enum Ribbon: String, Codable, CaseIterable, Sendable {
        case black, red, blue, green, brown, purple
        /// Yellow, red, blue and black bands, printed over each other for orange, green and violet.
        case color

        /// What the ribbon prints where red, green and blue light is taken away. Bit 0 takes red, bit 1 green, bit 2 blue.
        var inks: [RGBA] {
            let one: RGBA
            switch self {
            case .black: one = .black
            case .red: one = RGBA(red: 200, green: 30, blue: 40)
            case .blue: one = RGBA(red: 20, green: 70, blue: 170)
            case .green: one = RGBA(red: 0, green: 120, blue: 60)
            case .brown: one = RGBA(red: 110, green: 65, blue: 30)
            case .purple: one = RGBA(red: 100, green: 45, blue: 140)
            case .color:
                return [.white, RGBA(red: 0, green: 125, blue: 200), RGBA(red: 220, green: 30, blue: 105), RGBA(red: 90, green: 50, blue: 145),
                        RGBA(red: 250, green: 210, blue: 0), RGBA(red: 0, green: 140, blue: 70), RGBA(red: 225, green: 65, blue: 25), .black]
            }
            return [.white] + Array(repeating: one, count: 7)
        }
    }

    public var dots: Dots
    public var ribbon: Ribbon
    /// Shades become patterns of dots. Without them they are all ink or all paper.
    public var hasPatterns: Bool

    public init(dots: Dots = .medium, ribbon: Ribbon = .black, hasPatterns: Bool = true) {
        self.dots = dots
        self.ribbon = ribbon
        self.hasPatterns = hasPatterns
    }

    /// Calendars have small words, which larger dots make unreadable.
    public static func suggested(for kind: Project.Kind) -> Retro { Retro(dots: kind == .calendar ? .small : .medium) }

    /// The color that is printed as solid ink, or paper, for words and lines: a pattern would make them hard to read. Only what is nearly white is paper.
    func solid(_ color: RGBA) -> RGBA {
        let light = [color.red, color.green, color.blue].map { Double($0) / 255 }
        guard ribbon == .color else { return color.brightness < 0.8 ? RGBA.black.faded(like: color) : RGBA.white.faded(like: color) }
        let taken = light.map { 1 - $0 }, most = taken.max() ?? 0
        let parts = taken.map { most > 0.15 && $0 > most / 2 ? UInt8(0) : 255 }
        return RGBA(red: parts[0], green: parts[1], blue: parts[2], alpha: color.alpha)
    }

    /// The same for something on a color: lighter words on a dark color would get lost in its ink, so they are left out of it as paper.
    func solid(_ color: RGBA, on back: RGBA?) -> RGBA {
        let ink = solid(color)
        guard let back, back.brightness < 0.5, color.brightness > back.brightness + 0.1, ink.faded(like: back) == solid(back) else { return ink }
        return RGBA.white.faded(like: color)
    }

    /// How light a color must be to stay paper, from 0 to 255, for the 4 by 4 dots of the pattern.
    private var limits: [Int] {
        guard hasPatterns else { return Array(repeating: 128, count: 16) }
        // Nearly white and nearly black, up to half a step, are plain.
        return [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5].map { ($0 * 2 + 1) * 255 / 32 }
    }

    /// Turns red, green, blue and unused bytes, one pixel for each dot, into ink and paper. The pattern goes by the place on the page, so that
    /// parts of a page fit together.
    func print(_ pixels: UnsafeMutableBufferPointer<UInt8>, width: Int, bytesPerRow: Int, column: Int, row: Int) {
        let limits = limits, inks = ribbon.inks, isColor = ribbon == .color
        for y in 0..<(pixels.count / max(bytesPerRow, 1)) {
            for x in 0..<width {
                let at = y * bytesPerRow + x * 4, limit = limits[((row + y) & 3) * 4 + ((column + x) & 3)]
                let (red, green, blue) = (Int(pixels[at]), Int(pixels[at + 1]), Int(pixels[at + 2]))
                let index = if isColor {
                    (red < limit ? 1 : 0) | (green < limit ? 2 : 0) | (blue < limit ? 4 : 0)
                } else {
                    (299 * red + 587 * green + 114 * blue) < limit * 1000 ? 7 : 0
                }
                let ink = inks[index]
                (pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3]) = (ink.red, ink.green, ink.blue, 255)
            }
        }
    }
}

private extension RGBA {
    var brightness: Double { (0.299 * Double(red) + 0.587 * Double(green) + 0.114 * Double(blue)) / 255 }
    func faded(like other: RGBA) -> RGBA { RGBA(red: red, green: green, blue: blue, alpha: other.alpha) }
}

extension Retro {
    /// The project with its words and lines in solid ink, or left out of what is dark behind them.
    func inked(_ package: ProjectPackage) -> ProjectPackage {
        var package = package
        let project = package.project
        for (index, object) in project.objects.enumerated() {
            // The nearest color behind its middle. What a picture has there isn't known.
            let back = project.objects[..<index].last { $0.panel == object.panel && $0.opacity > 0.5 && $0.color != nil && $0.contains(object.frame.center) }?.color
            package.project.objects[index].content = inked(object.content, on: back ?? project.backgrounds[object.panel]?.color)
        }
        return package
    }

    private func inked(_ style: TextStyle, on back: RGBA?) -> TextStyle {
        var style = style
        style.color = solid(style.color, on: back)
        return style
    }

    private func inked(_ text: StyledText, on back: RGBA?) -> StyledText {
        StyledText(text.text, inked(text.style, on: back), runs: text.runs.map { StyleRun(length: $0.length, style: inked($0.style, on: back)) })
    }

    private func inked(_ content: PageObject.Content, on back: RGBA?) -> PageObject.Content {
        switch content {
        case .picture, .border, .line: return content
        case .text(let box):
            return .text(TextBox(inked(box.styled, on: box.fill ?? back), vertical: box.vertical, fill: box.fill, border: box.border.map { solid($0, on: back) },
                                 borderWidth: box.borderWidth))
        case .headline(let headline): return .headline(inked(headline, on: back))
        case .shape(var shape):
            shape.outline = shape.outline.map { solid($0, on: back) }
            return .shape(shape)
        case .calendar(var calendar):
            // Before the calendar's own look changes, which days without one have.
            for (key, day) in calendar.days where !day.text.isEmpty {
                var new = CalendarGrid.Day(inked(calendar.styled(day: key), on: day.fill ?? back))
                new.fill = day.fill
                calendar[day: key] = new
            }
            for part in [\CalendarGrid.titleStyle, \.monthStyle, \.weekdayStyle, \.numberStyle] { calendar[keyPath: part] = inked(calendar[keyPath: part], on: back) }
            calendar.sundayColor = solid(calendar.sundayColor, on: back)
            calendar.sundayNameColor = calendar.sundayNameColor.map { solid($0, on: back) }
            calendar.lineColor = solid(calendar.lineColor, on: back)
            return .calendar(calendar)
        }
    }

    /// Its letters stay apart from their outline and shadow. A shadow, and letters that change color, are shades: patterns.
    private func inked(_ old: Headline, on back: RGBA?) -> Headline {
        var new = old
        new.outlineWidth = max(old.outlineWidth, dots.size)
        new.outline = old.outline.map { solid($0, on: back) }
        guard old.bottomColor == nil else { return new }
        new.style = inked(old.style, on: old.outline ?? old.shadow ?? back)
        // Letters of paper need an edge.
        if old.outline == nil, let shadow = old.shadow, new.style.color != solid(old.style.color) { new.outline = solid(shadow) }
        return new
    }
}

private extension PageObject {
    /// The one color it covers its frame with, if it does.
    var color: RGBA? {
        switch content {
        case .text(let box): box.fill
        case .shape(let shape): shape.fill?.color
        default: nil
        }
    }
}

private extension Fill {
    var color: RGBA? { if case .color(let color) = self { color } else { nil } }
}
