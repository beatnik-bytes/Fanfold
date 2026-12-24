import CoreGraphics
import Foundation

/// A drawn shape, or a plain straight line. It is stretched to its frame.
public struct DrawnShape: Codable, Equatable, Sendable {
    public enum Form: String, Codable, CaseIterable, Sendable {
        case rectangle, rounded, oval, triangle, diamond, pentagon, star, heart, burst, arrow, line
        /// With steps of its own, from an old project.
        case custom
    }

    public var form: Form
    /// Only a custom shape has them.
    public var steps: ShapeSteps?
    public var fill: Fill?
    public var outline: RGBA?
    public var outlineWidth: Double

    public init(_ form: Form, fill: Fill? = nil, outline: RGBA? = nil, outlineWidth: Double = 1) {
        self.form = form
        self.fill = fill
        self.outline = outline
        self.outlineWidth = outlineWidth
    }

    public init(_ steps: ShapeSteps, fill: Fill? = nil, outline: RGBA? = nil, outlineWidth: Double = 1) {
        self.init(.custom, fill: fill, outline: outline, outlineWidth: outlineWidth)
        self.steps = steps
    }

    /// The look of one just added.
    public static func new(_ form: Form) -> DrawnShape {
        form == .line ? DrawnShape(.line, outline: .black, outlineWidth: 3) : DrawnShape(form, fill: .color(RGBA(red: 70, green: 140, blue: 220)))
    }

    public func path(in frame: CGRect) -> CGPath {
        func corners(_ points: [CGPoint]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: frame.minX + $0.x * frame.width, y: frame.minY + $0.y * frame.height) })
            path.closeSubpath()
            return path
        }
        /// Points around the middle, the first at the top, moved out to touch the frame. Every other one is nearer the middle by `inner`.
        func round(_ count: Int, inner: Double = 1) -> CGPath {
            let points = (0..<count).map { index in
                let angle = Double(index) * 2 * .pi / Double(count) - .pi / 2, reach = index % 2 == 0 ? 1 : inner
                return CGPoint(x: cos(angle) * reach, y: sin(angle) * reach)
            }
            let left = points.map(\.x).min() ?? 0, right = points.map(\.x).max() ?? 1
            let top = points.map(\.y).min() ?? 0, bottom = points.map(\.y).max() ?? 1
            return corners(points.map { CGPoint(x: ($0.x - left) / (right - left), y: ($0.y - top) / (bottom - top)) })
        }
        switch form {
        case .rectangle: return CGPath(rect: frame, transform: nil)
        case .rounded:
            let radius = min(frame.width, frame.height) * 0.2
            return CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
        case .oval: return CGPath(ellipseIn: frame, transform: nil)
        case .triangle: return corners([CGPoint(x: 0.5, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)])
        case .diamond: return round(4)
        case .pentagon: return round(5)
        case .star: return round(10, inner: 0.382)
        case .burst: return round(32, inner: 0.8)
        case .arrow: return corners([(0, 0.3), (0.6, 0.3), (0.6, 0), (1, 0.5), (0.6, 1), (0.6, 0.7), (0, 0.7)].map { CGPoint(x: $0.0, y: $0.1) })
        case .heart: return ShapeSteps.heart.path(in: frame)
        case .line:
            let path = CGMutablePath()
            path.move(to: CGPoint(x: frame.minX, y: frame.midY))
            path.addLine(to: CGPoint(x: frame.maxX, y: frame.midY))
            return path
        case .custom: return steps?.path(in: frame) ?? CGPath(rect: frame, transform: nil)
        }
    }

    /// Whether a point is on what is drawn: one with only an outline can be clicked through.
    func contains(_ point: CGPoint, in frame: CGRect) -> Bool {
        let path = path(in: frame)
        if fill != nil, form != .line, path.contains(point) { return true }
        return path.copy(strokingWithWidth: max(outlineWidth, 10), lineCap: .butt, lineJoin: .miter, miterLimit: 10).contains(point)
    }
}

/// A shape's outline in a square of 1 by 1, y downward. Saved as text, as in an SVG file: "M0 0L1 0C1 0.5 0.5 1 0 1Z".
public struct ShapeSteps: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        case move(CGPoint)
        case line(CGPoint)
        case curve(CGPoint, CGPoint, CGPoint)
        case close
    }

    public var steps: [Step]

    public init(_ steps: [Step]) { self.steps = steps }

    static let heart = ShapeSteps([
        .move(CGPoint(x: 0.5, y: 1)), .curve(CGPoint(x: 0.4, y: 0.85), CGPoint(x: 0, y: 0.6), CGPoint(x: 0, y: 0.3)),
        .curve(CGPoint(x: 0, y: -0.1), CGPoint(x: 0.42, y: -0.1), CGPoint(x: 0.5, y: 0.2)),
        .curve(CGPoint(x: 0.58, y: -0.1), CGPoint(x: 1, y: -0.1), CGPoint(x: 1, y: 0.3)),
        .curve(CGPoint(x: 1, y: 0.6), CGPoint(x: 0.6, y: 0.85), CGPoint(x: 0.5, y: 1)), .close,
    ])

    func path(in frame: CGRect) -> CGPath {
        func place(_ point: CGPoint) -> CGPoint { CGPoint(x: frame.minX + point.x * frame.width, y: frame.minY + point.y * frame.height) }
        let path = CGMutablePath()
        for step in steps {
            // A path must start with a move, or Core Graphics stops the app.
            switch step {
            case .move(let point): path.move(to: place(point))
            case _ where path.isEmpty: continue
            case .line(let point): path.addLine(to: place(point))
            case .curve(let a, let b, let point): path.addCurve(to: place(point), control1: place(a), control2: place(b))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}

extension ShapeSteps: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer(), text = try container.decode(String.self)
        func damaged() -> DecodingError { .dataCorruptedError(in: container, debugDescription: "not a shape") }
        var steps: [Step] = []
        var rest = Substring(text)
        while let letter = rest.popFirst() {
            let words = rest.prefix { !$0.isLetter || $0 == "e" }
            rest = rest.dropFirst(words.count)
            let numbers = words.split(separator: " ").compactMap { Double($0) }
            guard numbers.allSatisfy(\.isFinite) else { throw damaged() }
            func point(_ index: Int) -> CGPoint { CGPoint(x: numbers[index * 2], y: numbers[index * 2 + 1]) }
            switch (letter, numbers.count) {
            case ("M", 2): steps.append(.move(point(0)))
            case ("L", 2): steps.append(.line(point(0)))
            case ("C", 6): steps.append(.curve(point(0), point(1), point(2)))
            case ("Z", 0): steps.append(.close)
            default: throw damaged()
            }
        }
        self.init(steps)
    }

    public func encode(to encoder: any Encoder) throws {
        func text(_ points: CGPoint...) -> String { points.map { "\(Double($0.x)) \(Double($0.y))" }.joined(separator: " ") }
        var container = encoder.singleValueContainer()
        try container.encode(steps.map { step in
            switch step {
            case .move(let point): "M" + text(point)
            case .line(let point): "L" + text(point)
            case .curve(let a, let b, let point): "C" + text(a, b, point)
            case .close: "Z"
            }
        }.joined())
    }
}
