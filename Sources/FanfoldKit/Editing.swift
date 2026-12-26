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

/// Objects on their way through the pasteboard, back to front, with the pictures they need.
public struct Clipping: Codable, Sendable {
    public var objects: [PageObject]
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

    /// Without what is in days that aren't shown.
    public func objects(on panel: Panel) -> [PageObject] { project.objects.filter { $0.panel == panel && isShown($0) } }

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

    /// The height a text box needs for its text, or for a line if it has none.
    private func neededHeight(_ id: UUID) -> CGFloat? {
        guard let object = self[id], case .text(var box) = object.content else { return nil }
        if box.text.isEmpty { box.text = " " }
        let area = PageRenderer.textArea(of: object.frame)
        return ceil(TextLayout.size(box.styled, width: area.width).height + object.frame.height - area.height)
    }

    private mutating func setHeight(_ height: CGFloat, of id: UUID) {
        guard let object = self[id] else { return }
        let bottom = CGPoint(x: object.frame.midX, y: object.frame.minY + height).rotated(by: object.rotation, about: object.frame.center)
        self[id] = object.resized(.bottom, to: bottom, keepingShape: false)
    }

    /// Makes a text box taller, downward, if its text needs more room.
    public mutating func growToFit(_ id: UUID) {
        guard let object = self[id], let needed = neededHeight(id), needed > object.frame.height else { return }
        setHeight(needed, of: id)
    }

    /// Changes a text box's words or looks. One that was just as tall as its text stays so, and doesn't keep empty room when the text gets
    /// smaller; one made taller on purpose only grows.
    public mutating func changeText(in id: UUID, _ change: (inout ProjectPackage) -> Void) {
        let wasSnug = self[id].flatMap { object in neededHeight(id).map { abs($0 - object.frame.height) <= 1 } } ?? false
        change(&self)
        if wasSnug, let needed = neededHeight(id), let height = self[id]?.frame.height, needed < height { setHeight(needed, of: id) } else { growToFit(id) }
    }

    /// For long words put in a box: smaller letters if they would go past the end of the page, and then further up if they still do.
    public mutating func keepOnPage(_ id: UUID) {
        guard let object = self[id], object.rotation == 0, case .text(var box) = object.content else { return }
        let page = project.size(of: object.panel)
        guard object.frame.maxY > page.height else { return }
        while let needed = neededHeight(id), needed > page.height * 0.8, box.style.size > 8 {
            box.style.size = max(box.style.size - 1, 8)
            self[id]?.content = .text(box)
        }
        guard let needed = neededHeight(id) else { return }
        setHeight(needed, of: id)
        self[id]?.frame.origin.y = min(object.frame.minY, max(0, page.height * 0.9 - needed))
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

    /// Adds a picture no wider or taller than a third of the page, half of a card's, or most of a banner's narrow side.
    /// Put on a day of a calendar, it fills the day's room. Nothing happens if the data isn't a picture.
    public mutating func addPicture(_ data: Data, type: String, at center: CGPoint? = nil, on panel: Panel = .front) -> UUID? {
        guard let size = PictureCache.size(of: data) else { return nil }
        let page = CGSize(width: project.room(on: panel), height: project.size(of: panel).height), part = project.kind == .card ? 0.5 : 1.0 / 3
        let most = project.kind == .banner ? CGSize(width: min(page.width, page.height) * 0.8, height: min(page.width, page.height) * 0.8)
            : CGSize(width: page.width * part, height: page.height * part)
        // Drawings can grow without harm, and on a banner they should.
        let limit = project.kind == .banner && type.lowercased() == "pdf" ? 10.0 : 1
        let room = center.flatMap { day(at: $0, on: panel)?.day.note }
        let scale = min(limit, (room?.width ?? most.width) / size.width, (room?.height ?? most.height) / size.height)
        let name = addMedia(data, type: type)
        let object = PageObject(panel: panel, frame: CGRect(center: room?.center ?? center ?? project.middle(of: panel),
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

    /// Nil if none of them is there.
    public func clipping(of ids: [UUID]) -> Clipping? {
        let objects = project.objects.filter { ids.contains($0.id) }, used = Set(objects.flatMap(\.content.media))
        return objects.isEmpty ? nil : Clipping(objects: objects, media: media.filter { used.contains($0.key) })
    }

    /// Adds copies a little down and to the right, so they don't hide the originals, or puts them where they are dropped.
    public mutating func paste(_ clipping: Clipping, at center: CGPoint? = nil, on panel: Panel = .front) -> [UUID] {
        var objects = clipping.objects, groups: [UUID: UUID] = [:]
        for index in objects.indices {
            objects[index].id = UUID()
            objects[index].panel = panel
            if let group = objects[index].group {
                groups[group] = groups[group] ?? UUID()
                objects[index].group = groups[group]
            }
        }
        func bounds() -> CGRect { objects.map(\.frame).reduce(.null) { $0.union($1) } }
        func move(to center: CGPoint) {
            let middle = bounds().center
            for index in objects.indices { objects[index].frame = objects[index].frame.offsetBy(dx: center.x - middle.x, dy: center.y - middle.y) }
        }
        if let center { move(to: center) }
        // They may come from a bigger page.
        let page = CGRect(origin: .zero, size: project.size(of: panel)), all = bounds()
        if !page.intersects(all.insetBy(dx: min(12, all.width / 3), dy: min(12, all.height / 3))) { move(to: project.middle(of: panel)) }
        let there = Set(self.objects(on: panel).map { [$0.frame.minX, $0.frame.minY] })
        while objects.contains(where: { there.contains([$0.frame.minX, $0.frame.minY]) }) {
            for index in objects.indices { objects[index].frame = objects[index].frame.offsetBy(dx: 12, dy: 12) }
        }
        media.merge(clipping.media) { mine, _ in mine }
        project.objects += objects
        return objects.map(\.id)
    }
}
