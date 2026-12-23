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

    public var text: String
    public var style: TextStyle
    public var vertical: Vertical
    public var fill: RGBA?
    public var border: RGBA?

    public init(text: String = "", style: TextStyle = TextStyle(), vertical: Vertical = .top,
                fill: RGBA? = nil, border: RGBA? = nil) {
        self.text = text
        self.style = style
        self.vertical = vertical
        self.fill = fill
        self.border = border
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
        case picture(Picture)
        case calendar(MonthCalendar)
    }

    public var id: UUID
    /// Before rotation; in points from the page's top left corner.
    public var frame: CGRect
    /// Degrees clockwise, about the middle.
    public var rotation: Double
    public var opacity: Double
    public var content: Content

    public init(id: UUID = UUID(), frame: CGRect, rotation: Double = 0, opacity: Double = 1, content: Content) {
        self.id = id
        self.frame = frame
        self.rotation = rotation
        self.opacity = opacity
        self.content = content
    }
}

/// Saved with the kind of content as the key: `{"text": {…}}`.
extension PageObject.Content: Codable {
    private enum Key: String, CodingKey { case text, picture, calendar }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        switch container.allKeys.first {
        case .text: self = .text(try container.decode(TextBox.self, forKey: .text))
        case .picture: self = .picture(try container.decode(Picture.self, forKey: .picture))
        case .calendar: self = .calendar(try container.decode(MonthCalendar.self, forKey: .calendar))
        case nil: throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unknown object"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        switch self {
        case .text(let box): try container.encode(box, forKey: .text)
        case .picture(let picture): try container.encode(picture, forKey: .picture)
        case .calendar(let calendar): try container.encode(calendar, forKey: .calendar)
        }
    }
}
