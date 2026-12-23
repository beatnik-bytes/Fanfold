import CoreGraphics

/// What a document is: the part saved as `document.json`.
public struct Project: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case card, calendar, banner, sign
    }

    public enum Paper: String, Codable, CaseIterable, Sendable {
        case letter, legal, a4, tabloid

        /// Tall size, in points.
        public var size: CGSize {
            switch self {
            case .letter: CGSize(width: 612, height: 792)
            case .legal: CGSize(width: 612, height: 1008)
            case .a4: CGSize(width: 595, height: 842)
            case .tabloid: CGSize(width: 792, height: 1224)
            }
        }
    }

    public enum Orientation: String, Codable, CaseIterable, Sendable {
        case tall, wide
    }

    public var kind: Kind
    public var paper: Paper
    public var orientation: Orientation

    public init(kind: Kind = .sign, paper: Paper = .letter, orientation: Orientation = .tall) {
        self.kind = kind
        self.paper = paper
        self.orientation = orientation
    }

    /// One sheet as it lies in front of you, in points.
    public var sheetSize: CGSize {
        let tall = paper.size
        return orientation == .tall ? tall : CGSize(width: tall.height, height: tall.width)
    }
}
