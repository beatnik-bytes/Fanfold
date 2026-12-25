import AppKit
import ImageIO

/// An old Print Shop 2 project (.psf) as one of ours, with a list of what couldn't be brought over exactly. The old file is only read.
public struct PrintShopImport: Sendable {
    public enum Failure: LocalizedError, Equatable {
        case notPrintShop, damaged

        public var errorDescription: String? {
            switch self {
            case .notPrintShop: "This isn’t a project made with The Print Shop 2 for Mac."
            case .damaged: "This Print Shop project is damaged and can’t be read."
            }
        }
    }

    public let package: ProjectPackage
    /// Sentences for the user.
    public let notes: [String]

    /// `photos` are for projects that only name theirs.
    public init(_ file: Data, photos: PhotoFolder = PhotoFolder()) throws {
        do {
            var reader = try Reader(PrintShopRecord(file: file), photos)
            try reader.read()
            (package, notes) = (reader.package, reader.notes)
        } catch PrintShopRecord.Failure.notPrintShop {
            throw Failure.notPrintShop
        } catch PrintShopRecord.Failure.damaged(let detail) {
            Trace.importing.log("damaged: \(detail)")
            throw Failure.damaged
        }
    }
}

private struct Reader {
    /// The old app drew text at three quarters of its nominal size: 42-point text is 31.5 points on its paper and in its PDF files.
    static let textScale = 0.75

    let file: PrintShopRecord
    let pages: PrintShopRecord
    let photos: PhotoFolder
    var package = ProjectPackage()
    /// From the old page to ours.
    var toPage = CGAffineTransform.identity
    var headlines: [String] = []
    struct Drawing: Hashable {
        var data: [UInt8]
        var scale: Double
        var isUpsideDown: Bool
    }

    /// The names of drawings already read: the same one is often used several times.
    var drawings: [Drawing: String] = [:]
    var missingFonts: Set<String> = []
    var otherParts: Set<String> = []
    var isBanner = false
    /// Where objects are being put.
    var panel = Panel.front
    /// Of the object being read, and of the groups it is in.
    var opacity = 1.0

    init(_ file: PrintShopRecord, _ photos: PhotoFolder) throws {
        self.photos = photos
        self.file = file
        pages = try (file["ZPD5"].map { try $0.unpacked() } ?? file).child("PSD5")
    }

    var notes: [String] {
        var notes: [String] = []
        if !headlines.isEmpty {
            notes.append("Headlines whose shape Fanfold doesn’t have are straight: " + headlines.map { "“\($0)”" }.joined(separator: ", ") + ".")
        }
        if !missingFonts.isEmpty {
            notes.append("Not on this Mac, so Helvetica is used instead: " + missingFonts.sorted().joined(separator: ", ") + ".")
        }
        if isBanner { notes.append("It is a little smaller than it was, so that its sheets can overlap where they are taped together.") }
        if !otherParts.isEmpty { notes.append("Left out or simplified: " + otherParts.sorted().joined(separator: ", ") + ".") }
        return notes
    }

    // MARK: The page

    mutating func read() throws {
        let objects = pages.children.filter { $0.name == "COMP" }, panels = pages.children.filter { $0.name == "PANL" }
        let isCard = try readCard(panels)
        if !isCard { try readSheet(objects) }
        if panels.isEmpty { for object in objects { try readObject(object) } }
        // The old order: front, back, inside. Only cards of ours have more than one.
        for (index, record) in panels.enumerated() where index == 0 || isCard {
            if isCard {
                panel = [.front, .back, .inside][index]
                toPage = try cardPlace()
            }
            try readBackground(record)
            // Back to front.
            let order = try record.child("VWDT").data
            for place in 0..<(try order.long(4)) {
                let number = try order.long(8 + place * 4)
                guard objects.indices.contains(number) else { throw PrintShopRecord.Failure.damaged("object \(number)") }
                try readObject(objects[number])
            }
        }
        if !isCard, panels.count > 1 { otherParts.insert("all but the first side") }
        if package.project.hasCalendar { package.project.kind = .calendar }
        Trace.importing.log("\(objects.count) objects became \(package.project.objects.count); \(notes.count) notes")
    }

    // MARK: Cards

    /// What the old app calls this kind of project, such as "Greeting Card Quarter Fold Tall", and where its name ends in the page's record.
    private var format: (name: String, end: Int) {
        let start = 0xf8
        guard let length = try? pages.data.long(start - 4), (1..<200).contains(length), let name = try? pages.data.string(start, length) else { return ("", start) }
        return (name, start + length)
    }

    private mutating func readCard(_ panels: [PrintShopRecord]) throws -> Bool {
        let name = format.name
        guard name.contains("Greeting Card"), panels.count == 3 else { return false }
        let paper: Project.Paper = name.contains("A4") || name.contains("A5") ? .a4 : .letter
        package.project = Project(kind: .card, paper: paper, orientation: name.contains("Wide") ? .wide : .tall,
                                  fold: name.contains("Half Fold") || name.contains("A5") ? .half : .quarter)
        return true
    }

    /// From an old panel to ours, which it fills: its size in inches is after the project's name, and it was printed smaller by the scales in its record.
    private func cardPlace() throws -> CGAffineTransform {
        let project = package.project, start = format.end + 0x38
        var room = CGRect(origin: .zero, size: project.size(of: panel)), isSpread = false
        if panel == .inside {
            isSpread = format.name.contains("Spread")
            // Otherwise it is the half that is seen beside, or under, the front's back.
            if !isSpread { room = project.orientation == .tall ? room.divided(atDistance: room.width / 2, from: .minXEdge).remainder
                : room.divided(atDistance: room.height / 2, from: .minYEdge).remainder }
        }
        var size = CGSize(width: try pages.data.float(start + (isSpread ? 8 : 0)) * 72, height: try pages.data.float(start + (isSpread ? 12 : 4)) * 72)
        if (size.width > size.height) != (room.width > room.height) { size = CGSize(width: size.height, height: size.width) }
        let record = pages.children.filter { $0.name == "PANL" }[panel == .front ? 0 : panel == .back ? 1 : 2].data
        let scales = (try record.float(record.count - 19), try record.float(record.count - 15))
        size = CGSize(width: size.width * scales.0, height: size.height * scales.1)
        guard size.width > 36, size.height > 36 else { throw PrintShopRecord.Failure.damaged("panel \(size)") }
        let scale = min(room.width / size.width, room.height / size.height)
        return CGAffineTransform(scaleX: scale, y: scale)
            .concatenating(CGAffineTransform(translationX: room.midX - size.width * scale / 2, y: room.midY - size.height * scale / 2))
    }

    private mutating func readBackground(_ record: PrintShopRecord) throws {
        guard let data = record["CBKD"]?.data else { return }
        package.project.backgrounds[panel] = try fill(PrintShopFill.read(data).fill, data, size: package.project.size(of: panel))
    }

    private mutating func fill(_ fill: PrintShopFill, _ data: Bytes, size: CGSize) throws -> Fill? {
        switch fill {
        case .none: return nil
        case .color(let color): return .color(color)
        case .blend(let blend): return .blend(blend)
        case .texture:
            guard let image = try texture(data, size: size), let name = addMedia(image) else {
                otherParts.insert("texture")
                return nil
            }
            return .picture(Picture(media: name))
        }
    }

    /// Paper size, then where on it the area is that the old printer could reach: objects are placed in that area.
    private mutating func readSheet(_ objects: [PrintShopRecord]) throws {
        let start = pages.data.count - 110
        let numbers = try (0..<6).map { Double(try pages.data.long(start + $0 * 4)) * PrintShopPlace.twip }
        let (width, height) = (numbers[0], numbers[1])
        guard width > 0, height > 0 else { throw PrintShopRecord.Failure.damaged("no paper size") }
        package.project.orientation = width > height ? .wide : .tall
        let tall = CGSize(width: min(width, height), height: max(width, height))
        func difference(_ paper: Project.Paper) -> Double { abs(paper.size.width - tall.width) + abs(paper.size.height - tall.height) }
        package.project.paper = Project.Paper.allCases.min { difference($0) < difference($1) } ?? .letter

        toPage = CGAffineTransform(translationX: numbers[2], y: numbers[3])
        let sheet = package.project.sheetSize
        let all = try objects.filter { try !isPlaceholder($0) }.map { try PrintShopPlace($0).bounds }.reduce(CGRect.null) { $0.union($1) }
        guard !all.isNull else { return }
        // Projects that don't say what they are may be banners too, if they are much longer than their paper.
        if format.name.contains("Banner") || format.name.isEmpty && (all.width > sheet.width * 1.5 || all.height > sheet.height * 1.5) {
            isBanner = true
            let isAcross = format.name.isEmpty ? all.width / sheet.width > all.height / sheet.height : width > height, long = package.project.paper.size.height, short = package.project.paper.size.width
            package.project = Project(kind: .banner, paper: package.project.paper, orientation: isAcross ? .wide : .tall)
            // It doesn't say how long it was, but its picture shows all of it. Otherwise, it was as many sheets as its objects reach; what sticks
            // out a little doesn't count.
            let end = (isAcross ? all.maxX + numbers[2] : all.maxY + numbers[3]) / long
            let length = min(max(pictureShape(isAcross).map { $0 * short / long } ?? (end - 0.2).rounded(.up), 1), Double(Project.longest))
            package.project.length = Int((length - 0.2).rounded(.up))
            let whole = isAcross ? CGSize(width: long * length, height: short) : CGSize(width: short, height: long * length)
            let room = CGRect(origin: .zero, size: package.project.size(of: .front)), scale = min(room.width / whole.width, room.height / whole.height)
            toPage = CGAffineTransform(translationX: numbers[2] - whole.width / 2, y: numbers[3] - whole.height / 2)
                .concatenating(CGAffineTransform(scaleX: scale, y: scale)).concatenating(CGAffineTransform(translationX: room.midX, y: room.midY))
        }
    }

    /// How many times as long as wide the old app's own small picture is.
    private func pictureShape(_ isAcross: Bool) -> Double? {
        guard let picture = file["TMBN"]?.data, let start = try? picture.long(0), start > 0, let jpeg = try? picture.slice(4, start),
              let source = CGImageSourceCreateWithData(Data(jpeg.bytes) as CFData, nil),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Double, let height = facts[kCGImagePropertyPixelHeight] as? Double,
              width > 0, height > 0, (width > height) == isAcross else { return nil }
        return isAcross ? width / height : height / width
    }

    /// The headline that a new banner of the old app came with, never filled in. Its designs hide it, or cover it with others.
    private func isPlaceholder(_ object: PrintShopRecord) throws -> Bool {
        guard try object.data.string(4, object.data.count - 4).contains("SpecialHeadline"), let headline = object["Head"] else { return false }
        return try Self.words(of: headline.data).text == "Headline"
    }

    private func place(_ object: PrintShopRecord, within: CGAffineTransform = .identity) throws -> PrintShopPlace {
        var place = try PrintShopPlace(object)
        place.transform = place.transform.concatenating(within).concatenating(toPage)
        return place
    }

    private mutating func add(_ place: PrintShopPlace, _ content: PageObject.Content) {
        var frame = place.frame
        frame.size.width = max(frame.width, PageObject.minimumSide)
        frame.size.height = max(frame.height, PageObject.minimumSide)
        let rotation = abs(place.rotation) < 0.05 ? 0 : place.rotation
        package.project.objects.append(PageObject(panel: panel, frame: frame, rotation: rotation, opacity: opacity, content: content))
    }

    private mutating func readObject(_ object: PrintShopRecord, within: CGAffineTransform = .identity, depth: Int = 0) throws {
        guard try !isPlaceholder(object) else { return }
        let kind = try object.data.string(4, object.data.count - 4)
        let place = try place(object, within: within), outside = opacity
        defer { opacity = outside }
        if let settings = object["CDOC"]?.data, settings.count >= 27 { opacity *= min(Double(try settings.long(23)) / 100, 1) }
        if let part = object["CDOC"]?["ACAT"]?.data, part.count >= 4 { opacity *= min(max(try part.float(0), 0), 1) }
        // Its first byte says whether the effect is on.
        if object["VIEW"]?["VWDT"]?["SFTV"]?.data.bytes.first == 1 { otherParts.insert("soft edges") }
        // Designs hide what they don't need this way.
        guard opacity > 0 else { return }
        Trace.importing.log("\(kind) at \(place.frame.integral), turned \(place.rotation)")
        if kind == "Monthly Calendar", object["Calb"] != nil {
            try readCalendar(object, place)
        } else if let story = object["Ston"] {
            try readText(object, story.data, place)
        } else if let headline = object["Head"] {
            try readHeadline(headline.data, place)
        } else if object[PrintShopRecord.photo] != nil {
            try readPhoto(object, place)
        } else if let art = object[PrintShopRecord.art] ?? object[PrintShopRecord.backdrop] ?? object[PrintShopRecord.plainBackdrop] {
            readArt(art.data, place)
        } else if let border = object[PrintShopRecord.border] {
            readBorder(border.data, place, isLine: false, thickness: kind == "Border" ? Border.pageThickness : Border.smallThickness)
        } else if let line = object[PrintShopRecord.line] {
            readBorder(line.data, place, isLine: true)
        } else if let path = object["PATH"] {
            readShape(path.data, place, isLine: kind == "PathLine")
        } else if object["COMP"] != nil, depth < 10 {
            // A group, or what the old app made of several things: a logo, a seal, a signature.
            let own = try PrintShopPlace(object).transform.concatenating(within)
            let start = package.project.objects.count
            for part in object.children where part.name == "COMP" { try readObject(part, within: own, depth: depth + 1) }
            if depth == 0 { package.group(package.project.objects[start...].map(\.id)) }
        } else {
            otherParts.insert(kind)
        }
    }

    // MARK: Text

    private mutating func family(_ name: String) -> String {
        if name.isEmpty { return "Helvetica" }
        if TextLayout.hasFamily(name) { return name }
        missingFonts.insert(name)
        return "Helvetica"
    }

    private mutating func style(_ font: PrintShopFont, scale: Double) -> TextStyle {
        TextStyle(family: family(font.family), size: rounded(font.size * scale), bold: font.bold, italic: font.italic, color: font.color)
    }

    private func rounded(_ size: Double) -> Double { max((size * 10).rounded() / 10, 1) }

    private mutating func readText(_ object: PrintShopRecord, _ story: Bytes, _ place: PrintShopPlace) throws {
        let fonts = try PrintShopFont.table(object.child("FONT").data)
        guard let base = fonts.first else { throw PrintShopRecord.Failure.damaged("text without fonts") }
        func font(_ tag: String, _ tags: [String: Int]) -> PrintShopFont {
            guard let index = tags[tag], fonts.indices.contains(index) else { return base }
            return fonts[index]
        }
        let scale = Self.textScale * place.down
        let paragraphs = try PrintShopStory(story).paragraphs
        var pieces: [(text: String, style: TextStyle)] = []
        for (index, paragraph) in paragraphs.enumerated() {
            var look = font("grnd", paragraph.tags)
            look.color = font("gcol", paragraph.tags).color
            look.family = font("gfon", paragraph.tags).family
            look.size = paragraph.tags["gsiz"].map { Double($0) / 20 } ?? base.size
            var style = style(look, scale: scale)
            style.alignment = paragraph.isCentered ? .center : .left
            pieces.append((paragraph.text + (index < paragraphs.count - 1 ? "\n" : ""), style))
        }
        let styled = StyledText(pieces: pieces)

        // The old app starts its text lower in the box the larger it is. Ours is at the top or in the middle: whichever is nearer.
        let inside = PageRenderer.textArea(of: place.frame)
        let middle = TextLayout.top(of: TextLayout.size(styled, width: inside.width).height, in: inside, .middle)
        let old = place.frame.minY + styled.style.size * 0.37
        let vertical = abs(middle - old) < abs(inside.minY - old) ? TextBox.Vertical.middle : .top

        let fill = try readFill(object, place)
        add(place, .text(TextBox(styled, vertical: vertical, fill: fill, border: place.outline > 0 ? .black : nil,
                                 borderWidth: max(place.outline / 2, 0.5))))
        // The old app let text run out of its box.
        if let id = package.project.objects.last?.id { package.growToFit(id) }
    }

    /// A box's color. A texture becomes a picture behind the box.
    private mutating func readFill(_ object: PrintShopRecord, _ place: PrintShopPlace) throws -> RGBA? {
        guard let data = object["VIEW"]?["CBKD"]?.data, data.count >= 10 else { return nil }
        let fill = try fill(PrintShopFill.read(data).fill, data, size: place.frame.size)
        if case .color(let color) = fill { return color }
        // Text boxes of ours have only colors: a shape behind it has the rest.
        if let fill { add(place, .shape(DrawnShape(.rectangle, fill: fill))) }
        return nil
    }

    private mutating func readShape(_ data: Bytes, _ place: PrintShopPlace, isLine: Bool) {
        do {
            let old = try PrintShopShape(data)
            var place = place
            if isLine {
                // Its frame is as high as the line is thick, or more to be taken hold of.
                let shape = DrawnShape(.line, outline: old.outline ?? .black, outlineWidth: max(old.width * place.down, 0.25))
                place.grow(PageObject.minimumSide)
                return add(place, .shape(shape))
            }
            let texture = try data.slice(old.fillStart, data.count - old.fillStart)
            let fill = try fill(old.fill, texture, size: place.frame.size)
            let size = place.frame.size
            place.grow(PageObject.minimumSide)
            let new = place.frame.size
            // Thin bars stay thin in the middle of a frame that can be taken hold of.
            let steps = old.steps.mapped { point in
                let y = place.isMirrored ? 1 - point.y : point.y
                return CGPoint(x: 0.5 + (point.x - 0.5) * size.width / new.width, y: 0.5 + (y - 0.5) * size.height / new.height)
            }
            let (outline, width) = (old.width > 0 ? old.outline : nil, max(old.width, 0.25))
            if let form = steps.form {
                add(place, .shape(DrawnShape(form, fill: fill, outline: outline, outlineWidth: width)))
            } else {
                add(place, .shape(DrawnShape(steps, fill: fill, outline: outline, outlineWidth: width)))
            }
        } catch {
            Trace.importing.log("\(error)")
            otherParts.insert("drawn shape that can’t be read")
        }
    }

    /// A small bitmap of 16 or 24 bits, repeated to cover an area. It may be partly transparent.
    private func texture(_ data: Bytes, size: CGSize) throws -> CGImage? {
        let scale = try data.float(22)
        let (width, height, bits) = (try data.long(54), try data.long(58), try data.short(64))
        guard (1...4000).contains(width), (1...4000).contains(height), bits == 16 || bits == 24, scale > 0.01, scale < 10 else { return nil }
        let row = (width * bits / 8 + 3) / 4 * 4
        let source = try data.slice(90, row * height)
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                if bits == 24 {
                    for channel in 0..<3 { pixels[(y * width + x) * 4 + channel] = source.bytes[y * row + x * 3 + 2 - channel] }
                    continue
                }
                // Five bits a color.
                let value = try source.short(y * row + x * 2)
                for (channel, shift) in [10, 5, 0].enumerated() { pixels[(y * width + x) * 4 + channel] = UInt8((value >> shift & 31) * 255 / 31) }
            }
        }
        guard let tile = Self.image(pixels, width: width, height: height) else { return nil }
        let detail = 2.0
        guard let context = Self.canvas(width: Int(size.width * detail), height: Int(size.height * detail)) else { return nil }
        context.setAlpha(min(Double(try data.short(20)) / 100, 1))
        let step = CGSize(width: Double(width) * scale * detail, height: Double(height) * scale * detail)
        var y = Double(context.height)
        while y > 0 {
            y -= step.height
            for x in stride(from: 0, to: Double(context.width), by: step.width) {
                context.draw(tile, in: CGRect(origin: CGPoint(x: x, y: y), size: step))
            }
        }
        return context.makeImage()
    }

    /// By the old app's numbers. Some that are rarely used are only nearly the same as ours.
    private static let headlineShapes: [Int: Headline.Shape] = [
        1: .straight, 4: .bow, 5: .sag, 6: .hoop, 7: .cradle, 23: .halfCircle, 24: .halfCircleDown, 25: .ripple, 26: .rippleBack,
        32: .shrink, 33: .grow, 36: .funnel, 37: .tower, 38: .pinch, 39: .rise, 42: .bulge, 43: .fall, 48: .shrink, 64: .arch, 67: .bridge, 68: .valley,
        70: .wave, 71: .wave, 73: .wave, 74: .waveBack, 75: .waveBack,
    ]

    /// After the font: a flag for bold at 2, the kind of shadow at 10, the shape at 40, and at 64 the letters' fill. Then the kind of outline, its
    /// width and color, and three more fills: the shadow's, one not understood, and what is behind the headline. The text is last.
    /// A headline's text, and where the outline of its letters and the fill behind them are. The fill shows if the number after it isn't 0.
    private static func words(of data: Bytes) throws -> (text: String, outline: Int, behind: Int) {
        let start = 4 + (try data.long(0)), outline = start + 64 + (try PrintShopFill.read(data, at: start + 64).length)
        let third = outline + 36 + (try PrintShopFill.read(data, at: outline + 36).length) + 24
        let behind = third + (try PrintShopFill.read(data, at: third).length) + 28
        let end = behind + (try PrintShopFill.read(data, at: behind).length) + 26
        var text = try data.string(end + 4, try data.long(end))
        text = text.replacing("\r\n", with: "\n").replacing("\r", with: "\n")
        while text.last?.isNewline == true { text.removeLast() }
        return (text, outline, behind)
    }

    private mutating func readHeadline(_ data: Bytes, _ place: PrintShopPlace) throws {
        let start = 4 + (try data.long(0))
        var (text, outline, behind) = try Self.words(of: data)
        let letters = try PrintShopFill.read(data, at: start + 64), shadow = try PrintShopFill.read(data, at: outline + 36), back = try PrintShopFill.read(data, at: behind)
        guard !text.isEmpty else { return }
        var headline = Headline(style: TextStyle(family: family(try data.string(4, start - 4)), bold: try data.short(start + 2) & 1 != 0, alignment: .center))
        // 2 is a line; 4 and 7 are two, of which this is the inner one. The others are soft or carved edges.
        let edge = try data.short(outline)
        var isHidden = false
        if [2, 4, 7].contains(edge) {
            headline.outline = try data.color(outline + 4)
            headline.outlineWidth = min(max(Double(try data.short(outline + 2)), 0.5), 10)
        }
        switch letters.fill {
        case .color(let color): headline.style.color = color
        case .blend(let blend):
            headline.style.color = blend.stops.first?.color ?? .black
            // Ours goes down only.
            if (45..<135).contains(blend.angle) { headline.bottomColor = blend.stops.last?.color }
            if (225..<315).contains(blend.angle) { (headline.style.color, headline.bottomColor) = (blend.stops.last?.color ?? .black, blend.stops.first?.color) }
        case .texture: otherParts.insert("texture of a headline")
        // Only its outline showed, if it had one.
        case .none: if edge == 1 { isHidden = true } else { headline.style.color = try data.color(outline + 4) }
        }
        if (1...2).contains(try data.short(start + 10)) {
            if case .color(let color) = shadow.fill { headline.shadow = color } else { headline.shadow = .black }
        }
        let shape = Self.headlineShapes[try data.short(start + 40)]
        if try data.short(start) == 4 {
            // Written downward, a letter below the other.
            text = text.filter { !$0.isWhitespace }.map(String.init).joined(separator: "\n")
        } else if let shape {
            headline.shape = shape
        } else {
            headlines.append(text)
        }
        headline.text = text
        if try data.short(behind + back.length) != 0, let fill = try fill(back.fill, data.slice(behind, back.length), size: place.frame.size) { add(place, .shape(DrawnShape(.rectangle, fill: fill))) }
        guard !isHidden || headline.shadow != nil else { return }
        // Unless it was to be stretched, its letters are as wide as their font has them, in the middle of its frame.
        var place = place
        if try data.short(start + 54) == 0, place.size.width > 0, place.size.height > 0, place.across > 0 {
            let width = place.size.height * place.down * headline.naturalShape / place.across
            let new = width < place.size.width ? CGSize(width: width, height: place.size.height)
                : CGSize(width: place.size.width, height: place.size.width * place.across / headline.naturalShape / place.down)
            place.transform = CGAffineTransform(translationX: (place.size.width - new.width) / 2, y: (place.size.height - new.height) / 2).concatenating(place.transform)
            place.size = new
        }
        add(place, .headline(headline))
    }

    // MARK: Calendars

    private mutating func readCalendar(_ object: PrintShopRecord, _ place: PrintShopPlace) throws {
        let settings = try object.child("Calb")
        let month = try settings.data.slice(0x1bb, 1).bytes[0], year = try settings.data.short(0x1bd)
        guard (1...12).contains(month), (1...9999).contains(year) else { throw PrintShopRecord.Failure.damaged("month \(month) of \(year)") }
        let fonts = try PrintShopFont.table(settings.child("FONT").data)
        /// Twelve uses of a font. 5 and 6 are dates and Sunday's dates; 9 and 10 the weekdays' names and Sunday's.
        func font(_ use: Int) throws -> PrintShopFont {
            let index = try settings.data.long(0x26b + use * 10 + 6)
            guard fonts.indices.contains(index), fonts[index].size > 0 else { throw PrintShopRecord.Failure.damaged("calendar font \(use)") }
            return fonts[index]
        }
        let scale = Self.textScale * place.across

        var calendar = MonthCalendar(year: year, month: Int(month))
        calendar.showsTitle = false
        calendar.framesWeekdays = true
        calendar.alwaysSixWeeks = true
        calendar.writesInNeighborDays = true
        calendar.showsNeighborDays = try settings.data.slice(0, 1).bytes[0] != 0
        calendar.numberStyle = style(try font(5), scale: scale)
        calendar.sundayColor = try font(6).color
        calendar.weekdayStyle = style(try font(9), scale: scale)
        calendar.weekdayStyle.alignment = .center
        let sundayName = try font(10).color
        calendar.sundayNameColor = sundayName == calendar.sundayColor ? nil : sundayName
        calendar.lineWidth = max(try settings.data.float(0x27) * PrintShopPlace.twip, 0.5)
        calendar.noteStyle = TextStyle(family: family("Lucida Grande"), size: rounded(10 * scale))

        let cells = calendar.cells
        var pictures: [PrintShopRecord] = []
        for cell in object.children where cell.name == "CeLL" {
            let index = try cell.data.long(0)
            guard cells.indices.contains(index) else { throw PrintShopRecord.Failure.damaged("day \(index)") }
            if cell["VIEW"] != nil { pictures.append(cell) }
            // A day whose text was deleted, or that has only a picture, has no text here.
            guard cell["VIEW"] == nil, try cell.data.long(8) > 0 else { continue }
            let rtf = try cell.data.slice(12, try cell.data.long(8))
            guard let text = TextLayout.withFonts({ NSAttributedString(rtf: Data(rtf.bytes), documentAttributes: nil) }) else {
                throw PrintShopRecord.Failure.damaged("text of day \(index)")
            }
            let styled = styled(text, scale: scale)
            if !styled.text.isEmpty { calendar[day: cells[index].key] = MonthCalendar.Day(styled) }
        }
        add(place, .calendar(calendar))
        let within = try PrintShopPlace(object).transform
        for cell in pictures {
            let place = try self.place(cell, within: within)
            try readPhoto(cell, place)
            if let art = cell[PrintShopRecord.art] { readArt(art.data, place) }
        }
    }

    /// Without the empty lines at the end, which can't be seen but would make the text shrink to fit.
    private mutating func styled(_ text: NSAttributedString, scale: Double) -> StyledText {
        let end = (text.string as NSString).rangeOfCharacter(from: .whitespacesAndNewlines.inverted, options: .backwards)
        guard end.location != NSNotFound else { return StyledText("", TextStyle()) }
        var pieces: [(text: String, style: TextStyle)] = []
        text.enumerateAttributes(in: NSRange(location: 0, length: NSMaxRange(end))) { attributes, range, _ in
            let font = attributes[.font] as? NSFont
            let traits = font?.fontDescriptor.symbolicTraits ?? []
            let alignment = (attributes[.paragraphStyle] as? NSParagraphStyle)?.alignment
            let style = TextStyle(family: family(font?.familyName ?? ""), size: rounded((font?.pointSize ?? 12) * scale),
                                  bold: traits.contains(.bold), italic: traits.contains(.italic),
                                  color: (attributes[.foregroundColor] as? NSColor).flatMap { RGBA(cgColor: $0.cgColor) } ?? .black,
                                  alignment: alignment == .center ? .center : alignment == .right ? .right : .left)
            pieces.append(((text.string as NSString).substring(with: range), style))
        }
        return StyledText(pieces: pieces)
    }

    // MARK: Pictures

    /// The part of a photo that shows (left, top, width and height, from 0 to 1), the length of its file, and the file: mostly a JPEG or TIFF.
    /// Without one, another record has the photo's path on the art CD. An outline it is cut out along makes it a shape filled with the photo.
    private mutating func readPhoto(_ object: PrintShopRecord, _ place: PrintShopPlace) throws {
        guard let data = object[PrintShopRecord.photo]?.data else { return }
        let part = try (0..<4).map { try data.float(6 + $0 * 4) }
        var file = Data(try data.slice(26, try data.long(22)).bytes)
        if file.isEmpty {
            guard let path = object[PrintShopRecord.photoPath]?.data, path.count > 5 else {
                otherParts.insert("photo that has no file")
                return
            }
            guard let found = photos.file(try path.string(4, path.count - 4)), let data = try? Data(contentsOf: found) else {
                otherParts.insert("photo that is on the art CD (copy its art into Fanfold first)")
                return
            }
            file = data
        }
        guard let image = Self.image(file) else {
            otherParts.insert("photo that can’t be read")
            return
        }
        let outline = readOutline(object, isMirrored: place.isMirrored)
        let isJPEG = file.starts(with: [0xff, 0xd8, 0xff])
        if part == [0, 0, 1, 1], outline == nil, !place.isMirrored, isJPEG {
            return add(place, .picture(Picture(media: package.addMedia(file, type: "jpg"))))
        }
        let (width, height) = (Double(image.width), Double(image.height)), size = place.frame.size
        let area = CGRect(x: part[0] * width, y: part[1] * height, width: part[2] * width, height: part[3] * height)
        guard let shown = image.cropping(to: area), size.width > 0, size.height > 0 else { return }
        var room = CGSize(width: shown.width, height: shown.height)
        if outline != nil {
            // As wide for its height as its frame, because a shape's fill isn't stretched.
            room.width = max(room.width, room.height * size.width / size.height)
            room.height = room.width * size.height / size.width
            let scale = min(1, 6000 / max(room.width, room.height))
            room = CGSize(width: (room.width * scale).rounded(), height: (room.height * scale).rounded())
        }
        guard let context = Self.canvas(width: Int(room.width), height: Int(room.height)) else { return }
        if place.isMirrored { context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: Double(context.height))) }
        context.interpolationQuality = .high
        context.draw(shown, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
        let isOpaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        guard let made = context.makeImage(), let name = isOpaque ? addJPEG(made) : addMedia(made) else { return }
        guard let outline else { return add(place, .picture(Picture(media: name))) }
        if let form = outline.form {
            add(place, .shape(DrawnShape(form, fill: .picture(Picture(media: name)), outline: nil)))
        } else {
            add(place, .shape(DrawnShape(outline, fill: .picture(Picture(media: name)), outline: nil)))
        }
    }

    /// Nil if the whole rectangle shows. The points are in pixels, upward from the bottom left corner; the size they are measured on follows them.
    private func readOutline(_ object: PrintShopRecord, isMirrored: Bool) -> ShapeSteps? {
        guard let data = object[PrintShopRecord.photoOutline]?.data else { return nil }
        do {
            let (steps, end) = try PrintShopShape.steps(data)
            let (width, height) = (Double(try data.long(end)), Double(try data.long(end + 4)))
            guard (1...100_000).contains(width), (1...100_000).contains(height) else { return nil }
            let outline = steps.mapped { CGPoint(x: $0.x / width, y: isMirrored ? $0.y / height : 1 - $0.y / height) }
            return outline.isWholeRectangle ? nil : outline
        } catch {
            Trace.importing.log("outline of a photo: \(error)")
            return nil
        }
    }

    private static func image(_ file: Data) -> CGImage? {
        if let source = CGImageSourceCreateWithData(file as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) { return image }
        return NSImage(data: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    private mutating func addJPEG(_ image: CGImage) -> String? {
        NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.92]).map { package.addMedia($0, type: "jpg") }
    }

    /// A drawing becomes a PDF picture, so it prints sharp at any size. One that can't be read doesn't stop the rest.
    private mutating func readArt(_ data: Bytes, _ place: PrintShopPlace) {
        do {
            var art = try PrintShopArt(data.slice(14, data.count - 14))
            // A drawing in one color can be given another, which comes after it.
            if data.bytes[5] == 1, let end = try? data.long(0), case .color(let tint) = try? PrintShopFill.read(data, at: 6 + end).fill, tint != .black {
                art = art.tinted(tint)
            }
            let size = place.frame.size
            let scale = (size.width * size.height / (art.size.width * art.size.height)).squareRoot()
            guard scale > 0.001, scale < 1000 else { return }
            let key = Drawing(data: data.bytes, scale: (scale * 1000).rounded() / 1000, isUpsideDown: place.isMirrored)
            let name = drawings[key] ?? package.addMedia(art.pdf(scale: scale, upsideDown: place.isMirrored), type: "pdf")
            drawings[key] = name
            add(place, .picture(Picture(media: name)))
        } catch {
            Trace.importing.log("\(error)")
            otherParts.insert("clip art that can’t be read")
        }
    }

    private mutating func readBorder(_ data: Bytes, _ place: PrintShopPlace, isLine: Bool, thickness: Double = Border.pageThickness) {
        do {
            let decoration = try PrintShopBorder(data, at: PrintShopBorder.inProject).decoration(isLine: isLine, thickness: thickness)
            package.media.merge(decoration.media) { mine, _ in mine }
            add(place, decoration.content)
        } catch {
            Trace.importing.log("\(error)")
            otherParts.insert(isLine ? "decorative line" : "border that can’t be read")
        }
    }

    private static func canvas(width: Int, height: Int) -> CGContext? {
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private static func image(_ pixels: [UInt8], width: Int, height: Int, alpha: CGImageAlphaInfo = .noneSkipLast) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue), provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }

    private mutating func addMedia(_ image: CGImage) -> String? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]).map { package.addMedia($0, type: "png") }
    }
}
