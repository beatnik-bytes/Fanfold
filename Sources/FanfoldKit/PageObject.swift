import CoreGraphics
import Foundation

public struct TextStyle: Codable, Equatable, Sendable {
    public enum Alignment: String, Codable, CaseIterable, Sendable { case left, center, right }

    /// A font family, such as "Helvetica Neue".
    public var family: String
    public var size: Double
    public var bold: Bool
    public var italic: Bool
    public var color: RGBA
    public var alignment: Alignment

    public init(family: String = "Helvetica Neue", size: Double = 24, bold: Bool = false, italic: Bool = false,
                color: RGBA = .black, alignment: Alignment = .left) {
        self.family = family
        self.size = size
        self.bold = bold
        self.italic = italic
        self.color = color
        self.alignment = alignment
    }
}

public struct TextBox: Codable, Equatable, Sendable {
    public enum Vertical: String, Codable, CaseIterable, Sendable { case top, middle, bottom }

    /// Editing it, or its style, keeps the parts that look different.
    public var text: String { didSet { runs = StyledText.runs(runs, from: oldValue, to: text) } }
    public var style: TextStyle { didSet { runs = StyledText.runs(runs, restyledFrom: oldValue, to: style) } }
    /// Only if parts of the text look different.
    public private(set) var runs: [StyleRun]
    public var vertical: Vertical
    public var fill: RGBA?
    public var border: RGBA?
    public var borderWidth: Double

    public init(text: String = "", style: TextStyle = TextStyle(), vertical: Vertical = .top,
                fill: RGBA? = nil, border: RGBA? = nil) {
        self.init(StyledText(text, style), vertical: vertical, fill: fill, border: border)
    }

    public init(_ styled: StyledText, vertical: Vertical = .top, fill: RGBA? = nil, border: RGBA? = nil, borderWidth: Double = 1) {
        text = styled.text
        style = styled.style
        runs = styled.runs
        self.vertical = vertical
        self.fill = fill
        self.border = border
        self.borderWidth = borderWidth
    }

    /// Versions 1 and 2 had no runs or border width.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let styled = StyledText(try container.decode(String.self, forKey: .text), try container.decode(TextStyle.self, forKey: .style),
                                runs: try container.decodeIfPresent([StyleRun].self, forKey: .runs) ?? [])
        self.init(styled, vertical: try container.decode(Vertical.self, forKey: .vertical),
                  fill: try container.decodeIfPresent(RGBA.self, forKey: .fill),
                  border: try container.decodeIfPresent(RGBA.self, forKey: .border),
                  borderWidth: try container.decodeIfPresent(Double.self, forKey: .borderWidth) ?? 1)
    }

    public var styled: StyledText { StyledText(text, style, runs: runs) }

    mutating func write(_ styled: StyledText) {
        text = styled.text
        runs = styled.runs
    }
}

public struct Picture: Codable, Equatable, Sendable {
    /// Its file's name in the package's `media` folder.
    public var media: String

    public init(media: String) { self.media = media }
}

/// Something placed on the page. Objects are drawn in the order the project lists them: the last is in front.
public struct PageObject: Codable, Equatable, Identifiable, Sendable {
    public enum Content: Equatable, Sendable {
        case text(TextBox)
        case headline(Headline)
        case picture(Picture)
        case calendar(CalendarGrid)
        case border(Border)
        case line(TrimLine)
        case shape(DrawnShape)

        /// The names of the files it needs.
        var media: [String] {
            switch self {
            case .text, .headline, .calendar: []
            case .picture(let picture): [picture.media]
            case .shape(let shape): shape.fill?.media ?? []
            case .border(let border): border.pieces.values.map(\.media)
            case .line(let line): [line.left.media, line.middle.media] + (line.right.map { [$0.media] } ?? [])
            }
        }
    }

    public var id: UUID
    public var panel: Panel
    /// Objects with the same one are chosen and moved together.
    public var group: UUID?
    /// Before rotation; in points from the panel's top left corner.
    public var frame: CGRect
    /// Degrees clockwise, about the middle.
    public var rotation: Double
    public var opacity: Double
    public var content: Content
    /// The day of a calendar it goes with.
    var place: DayPlace?

    public init(id: UUID = UUID(), panel: Panel = .front, group: UUID? = nil, frame: CGRect, rotation: Double = 0, opacity: Double = 1,
                content: Content) {
        self.id = id
        self.panel = panel
        self.group = group
        self.frame = frame
        self.rotation = rotation
        self.opacity = opacity
        self.content = content
    }

    /// Versions before 4 had no panels, before 8 no groups, and before 11 no places in days.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try container.decode(UUID.self, forKey: .id), panel: try container.decodeIfPresent(Panel.self, forKey: .panel) ?? .front,
                  group: try container.decodeIfPresent(UUID.self, forKey: .group), frame: try container.decode(CGRect.self, forKey: .frame), rotation: try container.decode(Double.self, forKey: .rotation),
                  opacity: try container.decode(Double.self, forKey: .opacity), content: try container.decode(Content.self, forKey: .content))
        place = try container.decodeIfPresent(DayPlace.self, forKey: .place)
    }
}

/// Saved with the kind of content as the key: `{"text": {…}}`.
extension PageObject.Content: Codable {
    private enum Key: String, CodingKey { case text, headline, picture, calendar, border, line, shape }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        switch container.allKeys.first {
        case .text: self = .text(try container.decode(TextBox.self, forKey: .text))
        case .headline: self = .headline(try container.decode(Headline.self, forKey: .headline))
        case .picture: self = .picture(try container.decode(Picture.self, forKey: .picture))
        case .calendar: self = .calendar(try container.decode(CalendarGrid.self, forKey: .calendar))
        case .border: self = .border(try container.decode(Border.self, forKey: .border))
        case .line: self = .line(try container.decode(TrimLine.self, forKey: .line))
        case .shape: self = .shape(try container.decode(DrawnShape.self, forKey: .shape))
        case nil: throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unknown object"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        switch self {
        case .text(let box): try container.encode(box, forKey: .text)
        case .headline(let headline): try container.encode(headline, forKey: .headline)
        case .picture(let picture): try container.encode(picture, forKey: .picture)
        case .calendar(let calendar): try container.encode(calendar, forKey: .calendar)
        case .border(let border): try container.encode(border, forKey: .border)
        case .line(let line): try container.encode(line, forKey: .line)
        case .shape(let shape): try container.encode(shape, forKey: .shape)
        }
    }
}
