import CoreGraphics
import Foundation

/// A small drawing that borders and lines are put together from.
public struct TrimPiece: Codable, Equatable, Sendable {
    /// Its file's name in the package's `media` folder.
    public var media: String
    /// Whether it is turned over on the opposite side or at the opposite end.
    public var isMirrored: Bool
    /// One long piece rather than many: plain stripes and boards.
    public var isStretched: Bool

    public init(media: String, isMirrored: Bool = true, isStretched: Bool = false) {
        self.media = media
        self.isMirrored = isMirrored
        self.isStretched = isStretched
    }
}

/// A piece where it goes on the page.
struct TrimCell: Equatable {
    var piece: TrimPiece
    var frame: CGRect
    var isFlippedAcross = false
    var isFlippedDown = false
}

/// A frame of repeated drawings, as the old Print Shop's borders are.
public struct Border: Codable, Equatable, Sendable {
    /// Where a piece goes. The parts for the bottom and the right are those of the top and the left.
    public enum Part: String, Codable, CodingKeyRepresentable, CaseIterable, Sendable {
        case corner
        case top, side
        /// Take turns with `top` and `side`.
        case nextTop, nextSide
        /// Beside the corners.
        case endTop, endSide
        case middleTop, middleSide
    }

    /// Those that all four corners and sides use.
    public var pieces: [Part: TrimPiece]
    /// As a share of the shorter side, so that it grows with the frame.
    public var thickness: Double { didSet { thickness = Self.sensible(thickness) } }

    public static let thicknesses = 0.02...0.3
    /// The old app's: for a whole page, and for a border around something on it.
    public static let pageThickness = 1.0 / 11, smallThickness = 1.0 / 13

    private static func sensible(_ value: Double) -> Double { min(max(value, thicknesses.lowerBound), thicknesses.upperBound) }

    public init(pieces: [Part: TrimPiece], thickness: Double = pageThickness) {
        self.pieces = pieces
        self.thickness = Self.sensible(thickness)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(pieces: try container.decode([Part: TrimPiece].self, forKey: .pieces), thickness: try container.decode(Double.self, forKey: .thickness))
    }

    /// What the border goes around.
    public func inside(_ frame: CGRect) -> CGRect {
        let unit = min(frame.width, frame.height) * thickness
        return frame.insetBy(dx: unit, dy: unit)
    }

    func cells(in frame: CGRect) -> [TrimCell] {
        let inside = inside(frame), unit = inside.minX - frame.minX
        guard unit > 0 else { return [] }
        var cells: [TrimCell] = []
        if let corner = pieces[.corner] {
            for isRight in [false, true] {
                for isBottom in [false, true] {
                    cells.append(TrimCell(piece: corner, frame: CGRect(x: isRight ? inside.maxX : frame.minX, y: isBottom ? inside.maxY : frame.minY,
                                                                       width: unit, height: unit),
                                          isFlippedAcross: isRight && corner.isMirrored, isFlippedDown: isBottom && corner.isMirrored))
                }
            }
        }
        for step in run(inside.width / unit, .top, .nextTop, .endTop, .middleTop) {
            for isBottom in [false, true] {
                cells.append(TrimCell(piece: step.piece, frame: CGRect(x: inside.minX + step.start * unit, y: isBottom ? inside.maxY : frame.minY,
                                                                       width: step.length * unit, height: unit),
                                      isFlippedAcross: step.isEnd && step.piece.isMirrored, isFlippedDown: isBottom && step.piece.isMirrored))
            }
        }
        for step in run(inside.height / unit, .side, .nextSide, .endSide, .middleSide) {
            for isRight in [false, true] {
                cells.append(TrimCell(piece: step.piece, frame: CGRect(x: isRight ? inside.maxX : frame.minX, y: inside.minY + step.start * unit,
                                                                       width: unit, height: step.length * unit),
                                      isFlippedAcross: isRight && step.piece.isMirrored, isFlippedDown: step.isEnd && step.piece.isMirrored))
            }
        }
        return cells
    }

    /// The pieces between two corners, measured in pieces. Repeated ones are squeezed or stretched a little to come out even: an even number of
    /// them, or an odd one if something is in the middle, so that both halves are alike.
    private func run(_ length: Double, _ main: Part, _ next: Part, _ end: Part, _ middle: Part)
        -> [(piece: TrimPiece, start: Double, length: Double, isEnd: Bool)] {
        // Some borders are one drawing all around.
        guard let first = pieces[main] ?? pieces[.corner], length > 0 else { return [] }
        let second = pieces[next], end = pieces[end], middle = pieces[middle]
        let isOdd = second != nil || middle != nil
        var parts: [(piece: TrimPiece, length: Double)]
        let fixed = (end == nil ? 0.0 : 2) + (middle == nil ? 0 : 1)
        if first.isStretched, length > fixed {
            let long = (first, length - fixed)
            parts = middle.map { [(first, long.1 / 2), ($0, 1), (first, long.1 / 2)] } ?? [long]
            if let end { parts = [(end, 1)] + parts + [(end, 1)] }
        } else {
            let half = Int(((isOdd ? length - 1 : length) / 2).rounded()), count = isOdd ? max(half, 0) * 2 + 1 : max(half, 1) * 2
            parts = (0..<count).map { index in
                if let middle, index == count / 2 { return (middle, 1) }
                if let end, index == 0 || index == count - 1 { return (end, 1) }
                return (index % 2 == 1 ? second ?? first : first, 1)
            }
        }
        let scale = length / parts.reduce(0) { $0 + $1.length }
        var start = 0.0
        return parts.enumerated().map { index, part in
            defer { start += part.length * scale }
            return (part.piece, start, part.length * scale, end != nil && index > 0 && index == parts.count - 1)
        }
    }
}

/// A line of repeated drawings with an end on either side. As thick as its frame is tall.
public struct TrimLine: Codable, Equatable, Sendable {
    /// Twice as wide as it is tall.
    public var left: TrimPiece
    /// The left one again if there is none.
    public var right: TrimPiece?
    public var middle: TrimPiece

    public init(left: TrimPiece, right: TrimPiece? = nil, middle: TrimPiece) {
        self.left = left
        self.right = right
        self.middle = middle
    }

    func cells(in frame: CGRect) -> [TrimCell] {
        let unit = frame.height, end = min(unit * 2, frame.width / 2), rest = frame.width - end * 2
        guard end > 0 else { return [] }
        var cells = [TrimCell(piece: left, frame: CGRect(x: frame.minX, y: frame.minY, width: end, height: unit))]
        let count = rest > 0.01 ? max(Int((rest / unit).rounded()), 1) : 0
        for index in 0..<count {
            cells.append(TrimCell(piece: middle, frame: CGRect(x: frame.minX + end + rest * Double(index) / Double(count), y: frame.minY,
                                                               width: rest / Double(count), height: unit)))
        }
        cells.append(TrimCell(piece: right ?? left, frame: CGRect(x: frame.maxX - end, y: frame.minY, width: end, height: unit),
                              isFlippedAcross: right == nil && left.isMirrored))
        return cells
    }
}

/// A border or line on its way to a page, with its drawings.
public struct Decoration: Sendable {
    public let content: PageObject.Content
    public let media: [String: Data]
}

extension ProjectPackage {
    /// How far from the page's edges a new border is: printers can't reach the edges themselves.
    static let borderInset = 18.0

    /// Puts a border around the page, or a line across it. One like it that is chosen gets the new look instead.
    public mutating func add(_ decoration: Decoration, on panel: Panel = .front, replacing old: UUID? = nil) -> UUID {
        media.merge(decoration.media) { mine, _ in mine }
        if let old, var object = self[old] {
            switch (object.content, decoration.content) {
            case (.border(let before), .border(var border)):
                border.thickness = before.thickness
                object.content = .border(border)
                self[old] = object
                return old
            case (.line, .line):
                object.content = decoration.content
                self[old] = object
                return old
            default: break
            }
        }
        let page = CGRect(origin: .zero, size: project.size(of: panel)), room = project.room(on: panel)
        var frame = page.insetBy(dx: Self.borderInset, dy: Self.borderInset)
        if case .line = decoration.content {
            let width = room * 0.75
            frame = CGRect(center: project.middle(of: panel), size: CGSize(width: width, height: min(27, width / 6)))
        }
        let object = PageObject(panel: panel, frame: frame, content: decoration.content)
        project.objects.append(object)
        return object.id
    }
}
