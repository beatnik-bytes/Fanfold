import CoreGraphics
import CryptoKit
import Foundation

/// A piece of text that can be typed into: a text box or headline, or a day of a calendar.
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

    public func objects(on panel: Panel) -> [PageObject] { project.objects.filter { $0.panel == panel } }

    /// The frontmost object at a point.
    public func object(at point: CGPoint, on panel: Panel = .front) -> PageObject? { objects(on: panel).last { $0.contains(point) } }

    public func text(of target: TextTarget) -> String? {
        switch (target, self[target.object]?.content) {
        case (.box, .text(let box)): box.text
        case (.box, .headline(let headline)): headline.text
        case (.day(_, let key), .calendar(let calendar)): calendar[day: key].text
        default: nil
        }
    }

    public func style(of target: TextTarget) -> TextStyle? {
        switch (target, self[target.object]?.content) {
        case (.box, .text(let box)): box.style
        case (.box, .headline): styled(target)?.style
        case (.day(_, let key), .calendar(let calendar)): calendar[day: key].style ?? calendar.noteStyle
        default: nil
        }
    }

    public func styled(_ target: TextTarget) -> StyledText? {
        switch (target, self[target.object]?.content) {
        case (.box(let id), .headline(let headline)): headline.typing(in: self[id]?.frame.size ?? .zero)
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
        case (.box(let id), .headline(var headline)):
            headline.text = styled.text
            self[id]?.content = .headline(headline)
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

    public mutating func addText(at center: CGPoint? = nil, on panel: Panel = .front) -> UUID {
        // A banner is read from across the room.
        let scale = project.kind == .banner ? 3.0 : 1
        let object = PageObject(panel: panel, frame: CGRect(center: center ?? project.middle(of: panel),
                                                            size: CGSize(width: min(240 * scale, project.room(on: panel) * 0.8), height: 44 * scale)),
                                content: .text(TextBox(style: TextStyle(size: 24 * scale, alignment: .center), vertical: .middle)))
        project.objects.append(object)
        return object.id
    }

    public mutating func addHeadline(_ headline: Headline = Headline(), at center: CGPoint? = nil, on panel: Panel = .front) -> UUID {
        let page = project.size(of: panel), middle = project.middle(of: panel)
        let width = min(project.room(on: panel) * 0.75, page.height * 0.8 / 0.23)
        let object = PageObject(panel: panel, frame: CGRect(center: center ?? CGPoint(x: middle.x, y: project.kind == .banner ? middle.y : page.height / 4),
                                                            size: CGSize(width: width, height: width * 0.23)),
                                content: .headline(headline))
        project.objects.append(object)
        return object.id
    }

    /// A third of the page wide, or half of a card.
    public mutating func addShape(_ form: DrawnShape.Form, on panel: Panel = .front) -> UUID {
        let page = CGSize(width: project.room(on: panel), height: project.size(of: panel).height)
        let side = min(page.width, page.height) * (project.kind == .card || project.kind == .banner ? 0.5 : 1.0 / 3)
        let height = switch form {
        case .line: PageObject.minimumSide
        case .arrow: side / 2
        default: side
        }
        let object = PageObject(panel: panel, frame: CGRect(center: project.middle(of: panel), size: CGSize(width: side, height: height)),
                                content: .shape(.new(form)))
        project.objects.append(object)
        return object.id
    }

    /// A picture's name to use in a background or a shape, or nil if the data isn't a picture.
    public mutating func addFill(_ data: Data, type: String) -> Fill? {
        PictureCache.size(of: data) == nil ? nil : .picture(Picture(media: addMedia(data, type: type)))
    }

    /// Adds a picture no wider or taller than a third of the page, half of a card's, or most of a banner's narrow side. Nothing happens if the data isn't a picture.
    public mutating func addPicture(_ data: Data, type: String, at center: CGPoint? = nil, on panel: Panel = .front) -> UUID? {
        guard let size = PictureCache.size(of: data) else { return nil }
        let page = CGSize(width: project.room(on: panel), height: project.size(of: panel).height), part = project.kind == .card ? 0.5 : 1.0 / 3
        let most = project.kind == .banner ? CGSize(width: min(page.width, page.height) * 0.8, height: min(page.width, page.height) * 0.8)
            : CGSize(width: page.width * part, height: page.height * part)
        // Drawings can grow without harm, and on a banner they should.
        let limit = project.kind == .banner && type.lowercased() == "pdf" ? 10.0 : 1
        let scale = min(limit, most.width / size.width, most.height / size.height)
        let name = addMedia(data, type: type)
        let object = PageObject(panel: panel, frame: CGRect(center: center ?? project.middle(of: panel),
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
        let used = object.content.media
        return Clipping(object: object, media: media.filter { used.contains($0.key) })
    }

    /// Adds a copy a little down and to the right, so it doesn't hide the original, or puts it where it is dropped.
    public mutating func paste(_ clipping: Clipping, at center: CGPoint? = nil, on panel: Panel = .front) -> UUID {
        var object = clipping.object
        object.id = UUID()
        object.panel = panel
        if let center { object.frame = CGRect(center: center, size: object.frame.size) }
        // It may come from a bigger page.
        let page = CGRect(origin: .zero, size: project.size(of: panel))
        if !page.intersects(object.frame.insetBy(dx: min(12, object.frame.width / 3), dy: min(12, object.frame.height / 3))) {
            object.frame = CGRect(center: project.middle(of: panel), size: object.frame.size)
        }
        while objects(on: panel).contains(where: { $0.frame.origin == object.frame.origin }) {
            object.frame = object.frame.offsetBy(dx: 12, dy: 12)
        }
        media.merge(clipping.media) { mine, _ in mine }
        project.objects.append(object)
        return object.id
    }

    /// Among the objects of its own panel.
    public mutating func arrange(_ id: UUID, _ arrangement: Arrangement) {
        guard let panel = self[id]?.panel else { return }
        let places = project.objects.indices.filter { project.objects[$0].panel == panel }
        var objects = objects(on: panel)
        guard let index = objects.firstIndex(where: { $0.id == id }) else { return }
        let object = objects.remove(at: index)
        let new = switch arrangement {
        case .front: objects.count
        case .forward: min(index + 1, objects.count)
        case .backward: max(index - 1, 0)
        case .back: 0
        }
        objects.insert(object, at: new)
        for (place, object) in zip(places, objects) { project.objects[place] = object }
    }
}
