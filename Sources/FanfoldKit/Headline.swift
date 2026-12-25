import AppKit
import CoreText

/// Big words stretched to fill their frame, along a shape.
public struct Headline: Codable, Equatable, Sendable {
    public enum Shape: String, Codable, CaseIterable, Sendable {
        case straight, arch, valley, wave, waveBack, dome, bowl, bridge, bulge, pinch, rise, fall, grow, shrink, tower, funnel
        /// The letters of these keep their form and stand along a line that bends.
        case bow, sag, hoop, cradle, halfCircle, halfCircleDown, ripple, rippleBack
    }

    public var text: String
    /// Its size and alignment don't count: the frame decides the size, and shorter lines are centered.
    public var style: TextStyle
    public var shape: Shape
    /// The letters change from the style's color at the top to this at the bottom.
    public var bottomColor: RGBA?
    public var outline: RGBA?
    public var outlineWidth: Double
    public var shadow: RGBA?

    public init(text: String = "", style: TextStyle = TextStyle(bold: true, alignment: .center), shape: Shape = .straight, bottomColor: RGBA? = nil,
                outline: RGBA? = nil, outlineWidth: Double = 1.5, shadow: RGBA? = nil) {
        self.text = text
        self.style = style
        self.shape = shape
        self.bottomColor = bottomColor
        self.outline = outline
        self.outlineWidth = outlineWidth
        self.shadow = shadow
    }

    /// The text as it is typed on the page: plain, straight, and as large as fits.
    public func typing(in size: CGSize) -> StyledText {
        var style = style
        style.size = 100
        style.alignment = .center
        let natural = TextLayout.size(text.isEmpty ? " " : text, style, width: .greatestFiniteMagnitude)
        style.size = max(6, floor(100 * min(size.width / (natural.width + 4), size.height / max(natural.height, 1), 1.5)))
        return StyledText(text, style)
    }
}

extension Headline.Shape {
    /// Where a point of the straight text goes. Both are 0 to 1 across and down.
    func bend(_ point: CGPoint) -> CGPoint {
        let (u, v) = (point.x, point.y)
        /// 0 at the ends, 1 in the middle.
        let hill = 1 - (2 * u - 1) * (2 * u - 1)
        func between(_ top: Double, _ bottom: Double) -> CGPoint { CGPoint(x: u, y: top + (bottom - top) * v) }
        switch self {
        case .straight, .bow, .sag, .hoop, .cradle, .halfCircle, .halfCircleDown, .ripple, .rippleBack: return point
        // The arch and the wave have the measures of the old Print Shop's.
        case .arch: return between(0.4 * (1 - hill), 1 - 0.4 * hill)
        case .valley: return between(0.4 * hill, 0.6 + 0.4 * hill)
        case .wave, .waveBack:
            let swing = 0.15 * sin(2 * .pi * (u + 0.05)) * (self == .wave ? 1 : -1)
            return between(0.15 + swing, 0.85 + swing)
        case .dome: return between(0.6 * (1 - hill), 1)
        case .bowl: return between(0, 0.4 + 0.6 * hill)
        case .bridge: return between(0, 1 - 0.5 * hill)
        case .bulge: return between(0.3 * (1 - hill), 1 - 0.3 * (1 - hill))
        case .pinch: return between(0.3 * hill, 1 - 0.3 * hill)
        case .rise: return between(0.45 * (1 - u), 0.55 + 0.45 * (1 - u))
        case .fall: return between(0.45 * u, 0.55 + 0.45 * u)
        case .grow: return between(0.3 * (1 - u), 1 - 0.3 * (1 - u))
        case .shrink: return between(0.3 * u, 1 - 0.3 * u)
        case .tower, .funnel:
            let width = 0.55 + 0.45 * (self == .tower ? v : 1 - v)
            return CGPoint(x: 0.5 + (u - 0.5) * width, y: v)
        }
    }
}

extension Headline.Shape {
    /// The shape that text fills, to choose from.
    public func outline(in frame: CGRect) -> CGPath {
        let steps = (0...24).map { Double($0) / 24 }
        if let line {
            // A band as high as letters are in a few words.
            let edge = steps.map { line.place($0 * 6, of: 6, up: 1) } + steps.reversed().map { line.place($0 * 6, of: 6, up: 0) }
            let band = CGMutablePath()
            band.addLines(between: edge.map(\.point))
            band.closeSubpath()
            let bounds = band.boundingBoxOfPath
            var fit = CGAffineTransform(translationX: frame.minX, y: frame.minY).scaledBy(x: frame.width / bounds.width, y: -frame.height / bounds.height)
                .translatedBy(x: -bounds.minX, y: -bounds.maxY)
            return band.copy(using: &fit) ?? band
        }
        let edge = steps.map { CGPoint(x: $0, y: 0) } + steps.reversed().map { CGPoint(x: $0, y: 1) }
        let path = CGMutablePath()
        path.addLines(between: edge.map {
            let bent = bend($0)
            return CGPoint(x: frame.minX + bent.x * frame.width, y: frame.minY + bent.y * frame.height)
        })
        path.closeSubpath()
        return path
    }
}

/// A line for letters to stand on. Its measures are lengths of text, with y upward.
struct HeadlineLine {
    /// The part of a circle that it goes along, in radians: its middle is up, or down if this is less than 0. 0 for a wave.
    var turn: Double
    /// How high the wave goes, for each length of it.
    var wave = 0.0
    /// Its length is at least this many times the letters' size.
    var least = 5.0

    /// The point `up` from the line after `along` of its `length`, and how far a letter there is turned, counterclockwise.
    func place(_ along: Double, of length: Double, up: Double) -> (point: CGPoint, angle: Double) {
        let part = length > 0 ? along / length - 0.5 : 0
        if turn == 0 {
            let phase = 2 * .pi * (part + 0.5), angle = atan(wave * 2 * .pi * cos(phase))
            return (CGPoint(x: along - length / 2 - up * sin(angle), y: wave * length * sin(phase) + up * cos(angle)), angle)
        }
        let radius = max(length, 0.01) / abs(turn), angle = -part * turn
        // Letters stand outside a circle whose middle is below them, and inside one that is above.
        let distance = turn > 0 ? radius + up : max(radius - up, 0)
        return (CGPoint(x: distance * sin(part * abs(turn)), y: (turn > 0 ? 1 : -1) * distance * cos(part * turn)), angle)
    }
}

extension Headline.Shape {
    /// The line whose letters keep their form, if it is that kind of shape. The measures are those of the old Print Shop's.
    var line: HeadlineLine? {
        switch self {
        case .bow: HeadlineLine(turn: .pi / 3)
        case .sag: HeadlineLine(turn: -.pi / 3)
        case .hoop: HeadlineLine(turn: .pi * 0.6, least: 8)
        case .cradle: HeadlineLine(turn: -.pi * 0.6, least: 8)
        case .halfCircle: HeadlineLine(turn: .pi)
        case .halfCircleDown: HeadlineLine(turn: -.pi)
        case .ripple: HeadlineLine(turn: 0, wave: 0.07)
        case .rippleBack: HeadlineLine(turn: 0, wave: -0.07)
        default: nil
        }
    }
}

extension Headline {
    /// Its letters' width for each point of height, unstretched.
    var naturalShape: Double {
        let ink = Self.letters(text, style, shape.line).area
        return ink.isNull || ink.height <= 0 || ink.width <= 0 ? 1 : ink.width / ink.height
    }

    /// The letters' outlines in a frame, y downward.
    func path(in frame: CGRect) -> CGPath {
        let (letters, ink) = Self.letters(text, style, shape.line)
        guard !letters.isEmpty, ink.width > 0, ink.height > 0, frame.width > 0, frame.height > 0 else { return CGMutablePath() }
        func place(_ point: CGPoint) -> CGPoint {
            let bent = shape.bend(CGPoint(x: (point.x - ink.minX) / ink.width, y: (ink.maxY - point.y) / ink.height))
            return CGPoint(x: frame.minX + bent.x * frame.width, y: frame.minY + bent.y * frame.height)
        }
        let result = CGMutablePath()
        // Straight sides bend too, so everything becomes steps of about a point and a half on paper.
        let across = frame.width / ink.width, down = frame.height / ink.height
        var last = CGPoint.zero, first = CGPoint.zero
        func steps(_ points: [CGPoint], _ at: (Double) -> CGPoint) {
            let length = zip([last] + points, points).reduce(0) { $0 + hypot(($1.1.x - $1.0.x) * across, ($1.1.y - $1.0.y) * down) }
            let count = max(Int(length / 1.5), 1)
            for step in 1...count { result.addLine(to: place(at(Double(step) / Double(count)))) }
            last = points[points.count - 1]
        }
        letters.applyWithBlock { element in
            let points = element.pointee.points, start = last
            switch element.pointee.type {
            case .moveToPoint:
                (last, first) = (points[0], points[0])
                result.move(to: place(last))
            case .addLineToPoint:
                let a = points[0]
                steps([a]) { t in start.mixed(a, t) }
            case .addQuadCurveToPoint:
                let (a, b) = (points[0], points[1])
                steps([a, b]) { t in start.mixed(a, t).mixed(a.mixed(b, t), t) }
            case .addCurveToPoint:
                let (a, b, c) = (points[0], points[1], points[2])
                steps([a, b, c]) { t in
                    let middle = a.mixed(b, t)
                    return start.mixed(a, t).mixed(middle, t).mixed(middle.mixed(b.mixed(c, t), t), t)
                }
            case .closeSubpath:
                let a = first
                if last != a { steps([a]) { t in start.mixed(a, t) } }
                result.closeSubpath()
            @unknown default: break
            }
        }
        return result
    }

    /// The text's outlines as the font has them, y upward, at a size that keeps their detail; and the area that fills the frame. That is their
    /// ink, not the lines' heights: there is no gap for letters like g when there are none. Along a line that bends it is whole letters, as in the
    /// old Print Shop, spaces and all.
    private static func letters(_ text: String, _ style: TextStyle, _ bent: HeadlineLine? = nil) -> (path: CGPath, area: CGRect) {
        var style = style
        style.size = 200
        let font = TextLayout.font(style), height = font.ascender - font.descender + font.leading
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { CTLineCreateWithAttributedString(NSAttributedString(string: String($0), attributes: [.font: font])) }
        let result = CGMutablePath()
        // All lines bend alike: as much as the longest.
        let longest = lines.map { CTLineGetTypographicBounds($0, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth($0) }.max() ?? 0
        // As in the old Print Shop, a few letters stand in the middle of a longer line, and the frame is that of the whole line.
        let length = max(longest, (bent?.least ?? 0) * style.size)
        var down = 0.0, cells = CGRect.null
        if let bent {
            for step in 0...24 {
                for up in [font.descender, font.ascender] { cells = cells.union(CGRect(origin: bent.place(length * Double(step) / 24, of: length, up: up).point, size: .zero)) }
            }
        }
        for line in lines {
            // An empty line is only a gap.
            defer { down += CTLineGetGlyphCount(line) == 0 ? height / 2 : height }
            let width = CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
            for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
                // Letters the font lacks come from another one.
                let attributes = CTRunGetAttributes(run) as NSDictionary
                guard let used = attributes[kCTFontAttributeName] as? NSFont else { continue }
                let count = CTRunGetGlyphCount(run)
                var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
                CTRunGetGlyphs(run, CFRange(), &glyphs)
                CTRunGetPositions(run, CFRange(), &places)
                var advances = [CGSize](repeating: .zero, count: count)
                CTRunGetAdvances(run, CFRange(), &advances)
                for (index, (glyph, place)) in zip(glyphs, places).enumerated() {
                    var move = CGAffineTransform(translationX: place.x - width / 2, y: place.y - down)
                    if let bent {
                        let half = advances[index].width / 2
                        let (point, angle) = bent.place(place.x + half + (length - width) / 2, of: length, up: place.y - down)
                        move = CGAffineTransform(translationX: point.x, y: point.y).rotated(by: angle).translatedBy(x: -half, y: 0)
                        cells = cells.union(CGRect(x: 0, y: font.descender, width: half * 2, height: font.ascender - font.descender).applying(move))
                    }
                    if let path = CTFontCreatePathForGlyph(used, glyph, nil) { result.addPath(path, transform: move) }
                }
            }
        }
        let ink = result.boundingBoxOfPath
        return (result, bent == nil || cells.isNull ? ink : cells.union(ink))
    }

    func draw(in frame: CGRect, _ context: CGContext) {
        // The outline and shadow stay inside the frame.
        let edge = outline == nil ? 0 : min(outlineWidth, min(frame.width, frame.height) / 4)
        let drop = shadow == nil ? 0 : min(frame.height * 0.06, frame.width * 0.06, 9)
        let area = CGRect(x: frame.minX + edge, y: frame.minY + edge, width: frame.width - 2 * edge - drop, height: frame.height - 2 * edge - drop)
        let letters = path(in: area)
        guard !letters.isEmpty else { return }
        context.setLineJoin(.round)
        func fill(_ color: RGBA, edged: Bool) {
            context.addPath(letters)
            context.setFillColor(color.cgColor)
            guard edged, edge > 0 else { return context.fillPath() }
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(2 * edge)
            context.drawPath(using: .fillStroke)
        }
        if let shadow {
            context.saveGState()
            context.translateBy(x: drop, y: drop)
            fill(shadow, edged: true)
            context.restoreGState()
        }
        if let outline { fill(outline, edged: true) }
        guard let bottomColor, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let gradient = CGGradient(colorsSpace: space, colors: [style.color.cgColor, bottomColor.cgColor] as CFArray, locations: nil)
        else { return fill(style.color, edged: false) }
        context.saveGState()
        context.addPath(letters)
        context.clip()
        context.drawLinearGradient(gradient, start: CGPoint(x: area.midX, y: area.minY), end: CGPoint(x: area.midX, y: area.maxY), options: [])
        context.restoreGState()
    }
}

private extension CGPoint {
    func mixed(_ other: CGPoint, _ part: Double) -> CGPoint { CGPoint(x: x + (other.x - x) * part, y: y + (other.y - y) * part) }
}
