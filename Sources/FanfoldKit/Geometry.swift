import CoreGraphics
import Foundation

extension CGRect {
    public var center: CGPoint { CGPoint(x: midX, y: midY) }

    public init(center: CGPoint, size: CGSize) {
        self.init(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }
}

extension CGPoint {
    /// Turned clockwise as seen on a page whose y grows downward.
    func rotated(by degrees: Double, about center: CGPoint) -> CGPoint {
        let angle = degrees * .pi / 180
        let (dx, dy) = (x - center.x, y - center.y)
        return CGPoint(x: center.x + dx * cos(angle) - dy * sin(angle), y: center.y + dx * sin(angle) + dy * cos(angle))
    }
}

public enum Handle: CaseIterable, Sendable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    /// Where it sits in the frame: 0, 0.5 or 1 across and down.
    var unit: CGPoint {
        switch self {
        case .topLeft: CGPoint(x: 0, y: 0)
        case .top: CGPoint(x: 0.5, y: 0)
        case .topRight: CGPoint(x: 1, y: 0)
        case .right: CGPoint(x: 1, y: 0.5)
        case .bottomRight: CGPoint(x: 1, y: 1)
        case .bottom: CGPoint(x: 0.5, y: 1)
        case .bottomLeft: CGPoint(x: 0, y: 1)
        case .left: CGPoint(x: 0, y: 0.5)
        }
    }

    public var isCorner: Bool { unit.x != 0.5 && unit.y != 0.5 }
}

extension PageObject {
    public static let minimumSide = 12.0

    /// A page point as the object sees it when it is not rotated.
    public func unrotated(_ point: CGPoint) -> CGPoint { point.rotated(by: -rotation, about: frame.center) }

    /// A border doesn't cover what it goes around, nor a shape what is beside it.
    public func contains(_ point: CGPoint) -> Bool {
        let point = unrotated(point)
        if case .border(let border) = content, border.inside(frame).contains(point) { return false }
        if case .shape(let shape) = content { return shape.contains(point, in: frame) }
        return frame.contains(point)
    }

    /// Where the handle is on the page.
    public func position(of handle: Handle) -> CGPoint {
        CGPoint(x: frame.minX + frame.width * handle.unit.x, y: frame.minY + frame.height * handle.unit.y)
            .rotated(by: rotation, about: frame.center)
    }

    /// The object with `handle` dragged to `point` and the opposite side staying where it is on the page.
    public func resized(_ handle: Handle, to point: CGPoint, keepingShape: Bool) -> PageObject {
        let unit = handle.unit
        let target = unrotated(point)
        let anchor = CGPoint(x: frame.minX + frame.width * (1 - unit.x), y: frame.minY + frame.height * (1 - unit.y))
        var size = frame.size
        if unit.x != 0.5 { size.width = max((target.x - anchor.x) * (unit.x == 1 ? 1 : -1), Self.minimumSide) }
        if unit.y != 0.5 { size.height = max((target.y - anchor.y) * (unit.y == 1 ? 1 : -1), Self.minimumSide) }
        if keepingShape, handle.isCorner, frame.width > 0, frame.height > 0 {
            let scale = max(size.width / frame.width, size.height / frame.height)
            size = CGSize(width: frame.width * scale, height: frame.height * scale)
        }
        let center = CGPoint(x: anchor.x + size.width * (unit.x - 0.5), y: anchor.y + size.height * (unit.y - 0.5))
        var result = self
        result.frame = CGRect(center: center.rotated(by: rotation, about: frame.center), size: size)
        return result
    }
}

/// Lines a dragged frame sticks to when it comes close.
public struct Snapping: Sendable {
    public var vertical: [CGFloat]
    public var horizontal: [CGFloat]

    public init(page: CGSize, margin: CGFloat, others: [CGRect], guides: Guides = Guides()) {
        vertical = [margin, page.width / 2, page.width - margin] + others.flatMap { [$0.minX, $0.midX, $0.maxX] } + guides.vertical.map { CGFloat($0) }
        horizontal = [margin, page.height / 2, page.height - margin] + others.flatMap { [$0.minY, $0.midY, $0.maxY] } + guides.horizontal.map { CGFloat($0) }
    }

    public struct Result: Equatable, Sendable {
        public var frame: CGRect
        /// The lines it stuck to, to show while dragging.
        public var vertical: CGFloat?
        public var horizontal: CGFloat?
    }

    /// An object that is not turned, its handle dragged to a point; the edges that move stick.
    public func resize(_ object: PageObject, _ handle: Handle, to point: CGPoint, keepingShape: Bool, within distance: CGFloat) -> (object: PageObject, lines: Result) {
        func nearest(_ place: CGFloat, _ lines: [CGFloat]) -> CGFloat? {
            lines.filter { abs($0 - place) <= distance }.min { abs($0 - place) < abs($1 - place) }
        }
        let x = handle.unit.x == 0.5 ? nil : nearest(point.x, vertical), y = handle.unit.y == 0.5 ? nil : nearest(point.y, horizontal)
        let resized = object.resized(handle, to: CGPoint(x: x ?? point.x, y: y ?? point.y), keepingShape: keepingShape)
        // One that keeps its shape may stick on one side only.
        let place = resized.position(of: handle)
        return (resized, Result(frame: resized.frame, vertical: x.flatMap { abs($0 - place.x) < 0.01 ? $0 : nil }, horizontal: y.flatMap { abs($0 - place.y) < 0.01 ? $0 : nil }))
    }

    public func snap(_ frame: CGRect, within distance: CGFloat) -> Result {
        func nearest(_ edges: [CGFloat], _ lines: [CGFloat]) -> (offset: CGFloat, line: CGFloat)? {
            edges.flatMap { edge in lines.map { (offset: $0 - edge, line: $0) } }
                .filter { abs($0.offset) <= distance }
                .min { abs($0.offset) < abs($1.offset) }
        }
        let x = nearest([frame.minX, frame.midX, frame.maxX], vertical)
        let y = nearest([frame.minY, frame.midY, frame.maxY], horizontal)
        return Result(frame: frame.offsetBy(dx: x?.offset ?? 0, dy: y?.offset ?? 0), vertical: x?.line, horizontal: y?.line)
    }
}
