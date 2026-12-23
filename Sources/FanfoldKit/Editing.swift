import CoreGraphics
import CryptoKit
import Foundation

/// A piece of text that can be typed into: a text box, or a day of a calendar.
public enum TextTarget: Hashable, Sendable {
    case box(UUID)
    case day(UUID, String)

    public var object: UUID {
        switch self {
        case .box(let id), .day(let id, _): id
        }
    }
}

public enum Arrangement: Sendable { case front, forward, backward, back }

/// An object on its way through the pasteboard, with the picture it needs.
public struct Clipping: Codable, Sendable {
    public var object: PageObject
    public var media: [String: Data]
}

extension ProjectPackage {
    public subscript(id: UUID) -> PageObject? {
        get { project.objects.first { $0.id == id } }
        set {
            guard let index = project.objects.firstIndex(where: { $0.id == id }) else { return }
            if let newValue { project.objects[index] = newValue } else { project.objects.remove(at: index) }
        }
    }

    /// The frontmost object at a point.
    public func object(at point: CGPoint) -> PageObject? { project.objects.last { $0.contains(point) } }

    public func text(of target: TextTarget) -> String? {
        switch (target, self[target.object]?.content) {
        case (.box, .text(let box)): box.text
        case (.day(_, let key), .calendar(let calendar)): calendar[day: key].text
        default: nil
        }
    }

    public func style(of target: TextTarget) -> TextStyle? {
        switch (target, self[target.object]?.content) {
        case (.box, .text(let box)): box.style
        case (.day(_, let key), .calendar(let calendar)): calendar[day: key].style ?? calendar.noteStyle
        default: nil
        }
    }

    public func styled(_ target: TextTarget) -> StyledText? {
        switch (target, self[target.object]?.content) {
        case (.box, .text(let box)): box.styled
        case (.day(_, let key), .calendar(let calendar)): calendar.styled(day: key)
        default: nil
        }
    }

    public mutating func setText(_ text: String, of target: TextTarget) {
        guard let styled = styled(target) else { return }
        write(styled.edited(to: text), in: target)
    }

    /// Replaces the text and the looks of its parts.
    public mutating func write(_ styled: StyledText, in target: TextTarget) {
        switch (target, self[target.object]?.content) {
        case (.box(let id), .text(var box)):
            box.write(styled)
            self[id]?.content = .text(box)
        case (.day(let id, let key), .calendar(var calendar)):
            calendar[day: key].write(styled)
            self[id]?.content = .calendar(calendar)
        default: break
        }
    }

    /// Makes a text box taller, downward, if its text needs more room.
    public mutating func growToFit(_ id: UUID) {
        guard let object = self[id], case .text(let box) = object.content else { return }
        let inset = object.frame.height - PageRenderer.textArea(of: object.frame).height
        let needed = ceil(TextLayout.size(box.styled, width: PageRenderer.textArea(of: object.frame).width).height + inset)
        guard needed > object.frame.height else { return }
        let bottom = CGPoint(x: object.frame.midX, y: object.frame.minY + needed)
            .rotated(by: object.rotation, about: object.frame.center)
        self[id] = object.resized(.bottom, to: bottom, keepingShape: false)
    }

    public mutating func addText(at center: CGPoint? = nil) -> UUID {
        let page = project.sheetSize
        let object = PageObject(frame: CGRect(center: center ?? CGPoint(x: page.width / 2, y: page.height / 2),
                                              size: CGSize(width: 240, height: 44)),
                                content: .text(TextBox(style: TextStyle(size: 24, alignment: .center), vertical: .middle)))
        project.objects.append(object)
        return object.id
    }

    /// Adds a picture no wider or taller than a third of the page. Nothing happens if the data isn't a picture.
    public mutating func addPicture(_ data: Data, type: String, at center: CGPoint? = nil) -> UUID? {
        guard let size = PictureCache.size(of: data) else { return nil }
        let page = project.sheetSize
        let scale = min(1, page.width / 3 / size.width, page.height / 3 / size.height)
        let name = addMedia(data, type: type)
        let object = PageObject(frame: CGRect(center: center ?? CGPoint(x: page.width / 2, y: page.height / 2),
                                              size: CGSize(width: size.width * scale, height: size.height * scale)),
                                content: .picture(Picture(media: name)))
        project.objects.append(object)
        return object.id
    }

    /// Named by its contents, so the same picture used twice is saved once.
    mutating func addMedia(_ data: Data, type: String) -> String {
        let digest = SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
        let name = "\(digest).\(type.lowercased())"
        media[name] = data
        return name
    }

    public func clipping(of id: UUID) -> Clipping? {
        guard let object = self[id] else { return nil }
        guard case .picture(let picture) = object.content else { return Clipping(object: object, media: [:]) }
        return Clipping(object: object, media: media.filter { $0.key == picture.media })
    }

    /// Adds a copy a little down and to the right, so it doesn't hide the original.
    public mutating func paste(_ clipping: Clipping) -> UUID {
        var object = clipping.object
        object.id = UUID()
        while project.objects.contains(where: { $0.frame.origin == object.frame.origin }) {
            object.frame = object.frame.offsetBy(dx: 12, dy: 12)
        }
        media.merge(clipping.media) { mine, _ in mine }
        project.objects.append(object)
        return object.id
    }

    public mutating func arrange(_ id: UUID, _ arrangement: Arrangement) {
        guard let index = project.objects.firstIndex(where: { $0.id == id }) else { return }
        let object = project.objects.remove(at: index)
        let end = project.objects.count
        let new = switch arrangement {
        case .front: end
        case .forward: min(index + 1, end)
        case .backward: max(index - 1, 0)
        case .back: 0
        }
        project.objects.insert(object, at: new)
    }
}
