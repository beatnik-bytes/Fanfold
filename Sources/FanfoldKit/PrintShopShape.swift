import CoreGraphics
import Foundation

/// What fills a page, a box or a shape in an old project (record `CBKD`, and within `PATH`), and how many bytes tell it.
enum PrintShopFill {
    case none
    case color(RGBA)
    case blend(Blend)
    /// A small bitmap that is repeated.
    case texture

    static func read(_ data: Bytes, at start: Int = 0) throws -> (fill: PrintShopFill, length: Int) {
        switch try data.short(start) {
        case 0: return (.none, 4)
        case 1: return (.color(try data.color(start + 4)), 10)
        case 2:
            let count = try data.long(start + 80)
            guard (1...100).contains(count) else { throw PrintShopRecord.Failure.damaged("\(count) colors in a blend") }
            // Each a color, where the middle to the next one is, and its place.
            let stops = try (0..<count).map { index in
                let at = start + 84 + index * 14
                return Blend.Stop(try data.color(at), at: min(max(try data.float(at + 10), 0), 1))
            }
            // Counted the other way around.
            let turns = -(try data.float(start + 14)) / (2 * .pi)
            let angle = ((turns - turns.rounded(.down)) * 360).rounded().truncatingRemainder(dividingBy: 360)
            return (.blend(Blend(stops, angle: angle, isRound: try data.short(start + 4) != 3)), 84 + count * 14)
        case 0x5447: return (.texture, 12 + (try data.long(start + 8)))
        default: throw PrintShopRecord.Failure.damaged("unknown fill")
        }
    }
}

/// A drawn shape or straight line (record `PATH`): steps, points in twentieths of a point, a fill and a line.
struct PrintShopShape {
    var steps: ShapeSteps
    var fill: PrintShopFill
    /// Where the fill is in the record, for its texture.
    var fillStart: Int
    var outline: RGBA?
    /// In points.
    var width: Double

    /// The steps and their points as they are stored, and where the record goes on after them.
    static func steps(_ data: Bytes) throws -> (steps: ShapeSteps, end: Int) {
        var at = 4
        func next() throws -> Int {
            defer { at += 2 }
            return try data.short(at)
        }
        var plan: [(kind: Int, count: Int)] = []
        while true {
            let kind = try next()
            if kind == 4 { break }
            guard (0...3).contains(kind) else { throw PrintShopRecord.Failure.damaged("step \(kind) of a shape") }
            plan.append((kind, kind < 2 ? 1 : try next()))
        }
        let count = try data.long(at)
        at += 4
        guard count == plan.reduce(0, { $0 + [1, 0, $1.count, 3 * $1.count][$1.kind] }), count > 0, plan.first?.kind == 0 else {
            throw PrintShopRecord.Failure.damaged("\(count) points of a shape")
        }
        var points = try (0..<count).map { CGPoint(x: try data.float(at + $0 * 8), y: try data.float(at + $0 * 8 + 4)) }[...]
        at += count * 8
        func take() -> CGPoint { points.removeFirst() }
        var steps: [ShapeSteps.Step] = []
        for (kind, count) in plan {
            switch kind {
            case 0: steps.append(.move(take()))
            case 1: steps.append(.close)
            case 2: for _ in 0..<count { steps.append(.line(take())) }
            default: for _ in 0..<count { steps.append(.curve(take(), take(), take())) }
            }
        }
        return (ShapeSteps(steps), at)
    }

    init(_ data: Bytes) throws {
        let (steps, at) = try Self.steps(data)
        // The object's frame is what the outline touches.
        let bounds = steps.path(in: CGRect(x: 0, y: 0, width: 1, height: 1)).boundingBoxOfPath
        self.steps = steps.mapped {
            CGPoint(x: bounds.width > 0 ? ($0.x - bounds.minX) / bounds.width : 0.5, y: bounds.height > 0 ? ($0.y - bounds.minY) / bounds.height : 0.5)
        }
        // The bounds again, and numbers not understood.
        fillStart = at + 60
        let inside = try PrintShopFill.read(data, at: fillStart)
        fill = inside.fill
        let line = try PrintShopFill.read(data, at: fillStart + inside.length)
        if case .color(let color) = line.fill { outline = color }
        width = Double(min(try data.long(fillStart + inside.length + line.length), 144))
    }
}

extension ShapeSteps {
    func mapped(_ change: (CGPoint) -> CGPoint) -> ShapeSteps {
        ShapeSteps(steps.map { step in
            switch step {
            case .move(let point): .move(change(point))
            case .line(let point): .line(change(point))
            case .curve(let a, let b, let point): .curve(change(a), change(b), change(point))
            case .close: .close
            }
        })
    }

    /// Every point is on the edge of the area from 0 to 1, and all its corners are there.
    var isWholeRectangle: Bool {
        var points: [CGPoint] = []
        for step in steps {
            switch step {
            case .move(let point), .line(let point): points.append(point)
            case .curve(let a, let b, let point): points += [a, b, point]
            case .close: break
            }
        }
        func isEdge(_ value: Double) -> Bool { min(abs(value), abs(value - 1)) < 0.01 }
        // Each side may be made of several curves, but its middle points are where its ends are.
        return points.allSatisfy { isEdge($0.x) && isEdge($0.y) } && Set(points.map { [$0.x.rounded(), $0.y.rounded()] }).count == 4
    }

    /// The shape of ours that it is, if any, so that it can be told and changed.
    var form: DrawnShape.Form? {
        func close(_ a: CGPoint, _ b: CGPoint) -> Bool { abs(a.x - b.x) < 0.01 && abs(a.y - b.y) < 0.01 }
        var corners: [CGPoint] = [], curves: [CGPoint] = []
        for step in steps {
            switch step {
            case .move(let point): corners.append(point); curves.append(point)
            case .line(let point): corners.append(point)
            case .curve(let a, let b, let point): curves += [a, b, point]
            case .close: break
            }
        }
        if steps.count == 5, corners.count == 4, steps.last == .close,
           [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)].allSatisfy({ corner in corners.contains { close($0, corner) } }) {
            return .rectangle
        }
        // Four quarter circles: every point is on the oval, or beside it where the handles are.
        if curves.count == 13, steps.count == 6, curves.enumerated().allSatisfy({ index, point in
            abs(hypot(point.x - 0.5, point.y - 0.5) - (index % 3 == 0 ? 0.5 : 0.5706)) < 0.01
        }) { return .oval }
        return nil
    }
}
