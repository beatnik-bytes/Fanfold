import CoreGraphics
import Foundation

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
    /// Of the page or the card, not always of the sheet it is printed on.
    public var orientation: Orientation
    /// Only cards have one.
    public var fold: Fold?
    /// How many sheets a banner is long. Only banners have one.
    public var length: Int?
    /// Behind everything, to the edges of the page. White where there is none.
    public var backgrounds: [Panel: Fill]
    /// For things to stick to while they are moved.
    public var guides: [Panel: Guides]
    /// Printed as dots, on the screen too.
    public var retro: Retro?
    /// Back to front, those of all panels together.
    public var objects: [PageObject]

    /// Half an inch: more than laser and inkjet printers leave blank.
    public static let margin: CGFloat = 36

    public init(kind: Kind = .sign, paper: Paper = .letter, orientation: Orientation = .tall, fold: Fold? = nil, length: Int? = nil,
                backgrounds: [Panel: Fill] = [:], guides: [Panel: Guides] = [:], retro: Retro? = nil, objects: [PageObject] = []) {
        self.kind = kind
        self.paper = paper
        self.orientation = orientation
        self.fold = fold ?? (kind == .card ? .quarter : nil)
        self.length = length ?? (kind == .banner ? 3 : nil)
        self.backgrounds = backgrounds
        self.guides = guides
        self.retro = retro
        self.objects = objects
    }

    /// Version 1 had no objects, versions before 4 no fold or length, and versions before 6 no backgrounds,
    /// versions before 8 no guides, and versions before 12 no retro look.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(Kind.self, forKey: .kind)
        paper = try container.decode(Paper.self, forKey: .paper)
        orientation = try container.decode(Orientation.self, forKey: .orientation)
        fold = try container.decodeIfPresent(Fold.self, forKey: .fold) ?? (kind == .card ? .quarter : nil)
        length = try container.decodeIfPresent(Int.self, forKey: .length).map { min(max($0, 1), Self.longest) } ?? (kind == .banner ? 3 : nil)
        backgrounds = try container.decodeIfPresent([Panel: Fill].self, forKey: .backgrounds) ?? [:]
        guides = try container.decodeIfPresent([Panel: Guides].self, forKey: .guides) ?? [:]
        retro = try container.decodeIfPresent(Retro.self, forKey: .retro)
        objects = try container.decodeIfPresent([PageObject].self, forKey: .objects) ?? []
    }

    /// A month filling the page inside the margins.
    public static func calendar(year: Int, month: Int, firstWeekday: Int = 1) -> Project {
        calendar(CalendarGrid(year: year, month: month, firstWeekday: firstWeekday))
    }

    public static func calendar(_ calendar: CalendarGrid, orientation: Orientation = .tall) -> Project {
        var project = Project(kind: .calendar, orientation: orientation)
        project.addCalendar(calendar)
        return project
    }

    public mutating func addCalendar(_ calendar: CalendarGrid) {
        let frame = CGRect(origin: .zero, size: size(of: .front)).insetBy(dx: Self.margin, dy: Self.margin)
        // Behind what is there already, which it would otherwise cover.
        objects.insert(PageObject(frame: frame, content: .calendar(calendar)), at: 0)
    }

    public var hasCalendar: Bool {
        objects.contains { if case .calendar = $0.content { true } else { false } }
    }

    /// Changes the sheet and keeps the layout: calendars, borders, and a banner's headlines, stretch with the page; other objects keep their size and shape
    /// (smaller only if they would not fit) and their place on it.
    public mutating func setSheet(paper: Paper? = nil, orientation: Orientation? = nil, fold: Fold? = nil, length: Int? = nil) {
        let before = self
        self.paper = paper ?? self.paper
        self.orientation = orientation ?? self.orientation
        if kind == .card { self.fold = fold ?? self.fold }
        if kind == .banner, let length { self.length = min(max(length, 1), Self.longest) }
        for (panel, lines) in guides {
            let old = before.size(of: panel), new = size(of: panel)
            guides[panel] = Guides(vertical: lines.vertical.map { $0 * new.width / old.width }, horizontal: lines.horizontal.map { $0 * new.height / old.height })
        }
        // A group stays together: it moves, and shrinks if it must, as one.
        var groups: [UUID: CGRect] = [:]
        for object in before.objects { if let group = object.group { groups[group] = (groups[group] ?? .null).union(object.bounds) } }
        for index in objects.indices {
            let old = before.size(of: objects[index].panel), new = size(of: objects[index].panel)
            guard new != old else { continue }
            let (x, y) = (new.width / old.width, new.height / old.height)
            let frame = objects[index].frame
            if let bounds = objects[index].group.flatMap({ groups[$0] }) {
                let scale = min(1, new.width / bounds.width, new.height / bounds.height)
                let center = CGPoint(x: bounds.midX * x + (frame.midX - bounds.midX) * scale, y: bounds.midY * y + (frame.midY - bounds.midY) * scale)
                objects[index].frame = CGRect(center: center, size: CGSize(width: frame.width * scale, height: frame.height * scale))
                continue
            }
            let stretches = switch objects[index].content {
            case .calendar, .border: true
            // Not when the banner is turned, which would squeeze the words flat.
            case .headline: kind == .banner && before.orientation == self.orientation
            default: false
            }
            if stretches {
                objects[index].frame = CGRect(x: frame.minX * x, y: frame.minY * y, width: frame.width * x, height: frame.height * y)
            } else {
                let scale = min(1, new.width / frame.width, new.height / frame.height)
                objects[index].frame = CGRect(center: CGPoint(x: frame.midX * x, y: frame.midY * y),
                                              size: CGSize(width: frame.width * scale, height: frame.height * scale))
            }
        }
    }
}
