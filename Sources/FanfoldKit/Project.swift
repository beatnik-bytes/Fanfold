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
    /// Back to front.
    public var objects: [PageObject]

    /// Half an inch: more than laser and inkjet printers leave blank.
    public static let margin: CGFloat = 36

    public init(kind: Kind = .sign, paper: Paper = .letter, orientation: Orientation = .tall, objects: [PageObject] = []) {
        self.kind = kind
        self.paper = paper
        self.orientation = orientation
        self.objects = objects
    }

    /// Version 1 had no objects.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(Kind.self, forKey: .kind)
        paper = try container.decode(Paper.self, forKey: .paper)
        orientation = try container.decode(Orientation.self, forKey: .orientation)
        objects = try container.decodeIfPresent([PageObject].self, forKey: .objects) ?? []
    }

    /// A month filling the page inside the margins.
    public static func calendar(year: Int, month: Int, firstWeekday: Int = 1) -> Project {
        var project = Project(kind: .calendar)
        project.addCalendar(MonthCalendar(year: year, month: month, firstWeekday: firstWeekday))
        return project
    }

    public mutating func addCalendar(_ calendar: MonthCalendar) {
        let frame = CGRect(origin: .zero, size: sheetSize).insetBy(dx: Self.margin, dy: Self.margin)
        // Behind what is there already, which it would otherwise cover.
        objects.insert(PageObject(frame: frame, content: .calendar(calendar)), at: 0)
    }

    public var hasCalendar: Bool {
        objects.contains { if case .calendar = $0.content { true } else { false } }
    }

    /// Changes the sheet and keeps the layout: calendars stretch with the page, other objects keep their size and shape
    /// (smaller only if they would not fit) and their place on it.
    public mutating func setSheet(paper: Paper, orientation: Orientation) {
        let old = sheetSize
        self.paper = paper
        self.orientation = orientation
        let new = sheetSize
        guard new != old else { return }
        let (x, y) = (new.width / old.width, new.height / old.height)
        for index in objects.indices {
            let frame = objects[index].frame
            if case .calendar = objects[index].content {
                objects[index].frame = CGRect(x: frame.minX * x, y: frame.minY * y, width: frame.width * x, height: frame.height * y)
            } else {
                let scale = min(1, new.width / frame.width, new.height / frame.height)
                objects[index].frame = CGRect(center: CGPoint(x: frame.midX * x, y: frame.midY * y),
                                              size: CGSize(width: frame.width * scale, height: frame.height * scale))
            }
        }
    }

    /// One sheet as it lies in front of you, in points.
    public var sheetSize: CGSize {
        let tall = paper.size
        return orientation == .tall ? tall : CGSize(width: tall.height, height: tall.width)
    }
}
