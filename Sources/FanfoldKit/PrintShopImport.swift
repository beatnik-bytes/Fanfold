import AppKit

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

    public init(_ file: Data) throws {
        do {
            var reader = try Reader(PrintShopRecord(file: file))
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
    var package = ProjectPackage()
    /// From the old page to ours.
    var toPage = CGAffineTransform.identity
    var preview: CGImage?
    /// The part of the sheet that the preview shows.
    var previewArea = CGRect.null
    var previewArt = 0
    var headlines: [String] = []
    /// Where clip art goes, by the object that stands for it until everything else is on the page.
    var artPlaces: [(id: UUID, area: CGRect)] = []
    var missingFonts: Set<String> = []
    var otherParts: Set<String> = []
    var isShrunk = false

    init(_ file: PrintShopRecord) throws {
        self.file = file
        pages = try file.child("PSD5")
        if let data = file["TMBN"]?.data, data.count > 4 {
            preview = NSImage(data: Data(data.bytes[4...]))?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
    }

    var notes: [String] {
        var notes: [String] = []
        if previewArt > 0 {
            notes.append("\(previewArt == 1 ? "One piece" : "\(previewArt) pieces") of clip art came from the file’s small preview and "
                + "will print blurry. Fanfold can’t read the original drawings yet.")
        }
        if !headlines.isEmpty {
            notes.append("Headlines are plain text now, not curved or stretched: " + headlines.map { "“\($0)”" }.joined(separator: ", ") + ".")
        }
        if !missingFonts.isEmpty {
            notes.append("Not on this Mac, so Helvetica is used instead: " + missingFonts.sorted().joined(separator: ", ") + ".")
        }
        if isShrunk { notes.append("It was made for several sheets and was shrunk to fit one. Fanfold can’t print banners yet.") }
        if !otherParts.isEmpty { notes.append("Left out or simplified: " + otherParts.sorted().joined(separator: ", ") + ".") }
        return notes
    }

    // MARK: The page

    mutating func read() throws {
        let objects = pages.children.filter { $0.name == "COMP" }
        try readSheet(objects)
        for object in objects { try readObject(object) }
        try drawArt()
        if package.project.hasCalendar { package.project.kind = .calendar }
        Trace.importing.log("\(objects.count) objects became \(package.project.objects.count); \(notes.count) notes")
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
        previewArea = CGRect(x: numbers[2], y: numbers[3], width: numbers[4] - numbers[2], height: numbers[5] - numbers[3])
        let sheet = package.project.sheetSize
        let all = try objects.map { try PrintShopPlace($0).bounds }.reduce(CGRect.null) { $0.union($1) }
        if !all.isNull, all.width > sheet.width * 1.5 || all.height > sheet.height * 1.5 {
            isShrunk = true
            let room = CGRect(origin: .zero, size: sheet).insetBy(dx: Project.margin, dy: Project.margin)
            let scale = min(room.width / all.width, room.height / all.height)
            toPage = CGAffineTransform(translationX: -all.midX, y: -all.midY).concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: sheet.width / 2, y: sheet.height / 2))
        }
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
        package.project.objects.append(PageObject(frame: frame, rotation: rotation, content: content))
    }

    private mutating func readObject(_ object: PrintShopRecord) throws {
        let kind = try object.data.string(4, object.data.count - 4)
        let place = try place(object)
        Trace.importing.log("\(kind) at \(place.frame.integral), turned \(place.rotation)")
        if kind == "Monthly Calendar", object["Calb"] != nil {
            try readCalendar(object, place)
        } else if let story = object["Ston"] {
            try readText(object, story.data, place)
        } else if let headline = object["Head"] {
            try readHeadline(headline.data, place)
        } else if let photo = object[PrintShopRecord.photo] {
            try readPhoto(photo.data, place)
        } else if object[PrintShopRecord.art] != nil {
            readArt(place)
        } else if kind.hasSuffix("Border") {
            otherParts.insert("fancy border (now a plain line)")
            add(place, .text(TextBox(border: .black)))
        } else {
            otherParts.insert(kind == "Path" ? "drawn shape" : kind)
        }
    }

    // MARK: Text

    private mutating func family(_ name: String) -> String {
        if name.isEmpty { return "Helvetica" }
        if NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: name]), size: 12)?.familyName == name { return name }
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
        if try data.short(0) == 1 { return try data.color(4) }
        guard try data.slice(0, 2).bytes == Array("GT".utf8), let texture = try texture(data, size: place.frame.size),
              let name = addMedia(texture) else {
            otherParts.insert("background of a text box")
            return nil
        }
        add(place, .picture(Picture(media: name)))
        package.project.objects[package.project.objects.count - 1].opacity = min(Double(try data.short(20)) / 100, 1)
        return nil
    }

    /// A small 16-bit bitmap, repeated to cover the box.
    private func texture(_ data: Bytes, size: CGSize) throws -> CGImage? {
        let scale = try data.float(22)
        let (width, height, bits) = (try data.long(54), try data.long(58), try data.short(64))
        guard (1...4000).contains(width), (1...4000).contains(height), bits == 16, scale > 0.01, scale < 10 else { return nil }
        let row = (width * 2 + 3) / 4 * 4
        let source = try data.slice(90, row * height)
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                // Five bits a color.
                let value = try source.short(y * row + x * 2)
                for (channel, shift) in [10, 5, 0].enumerated() { pixels[(y * width + x) * 4 + channel] = UInt8((value >> shift & 31) * 255 / 31) }
            }
        }
        guard let tile = Self.image(pixels, width: width, height: height) else { return nil }
        let detail = 2.0
        guard let context = Self.canvas(width: Int(size.width * detail), height: Int(size.height * detail)) else { return nil }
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

    /// The old app stretched a headline to fill its frame, often along a curve. Ours is as large as fits.
    private mutating func readHeadline(_ data: Bytes, _ place: PrintShopPlace) throws {
        let start = 4 + (try data.long(0))
        let text = try data.string(start + 216, try data.long(start + 212))
        guard !text.isEmpty else { return }
        headlines.append(text)
        var style = TextStyle(family: family(try data.string(4, start - 4)), size: 100, bold: try data.short(start + 2) & 1 != 0,
                              color: try data.color(start + 68), alignment: .center)
        let natural = TextLayout.size(text, style, width: .greatestFiniteMagnitude)
        let room = PageRenderer.textArea(of: place.frame)
        guard natural.width > 0, natural.height > 0 else { return }
        style.size = max(floor(min(room.width / (natural.width + 2), room.height / natural.height) * 1000) / 10, 1)
        add(place, .text(TextBox(text: text, style: style, vertical: .middle)))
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
            guard let text = NSAttributedString(rtf: Data(rtf.bytes), documentAttributes: nil) else {
                throw PrintShopRecord.Failure.damaged("text of day \(index)")
            }
            let styled = styled(text, scale: scale)
            if !styled.text.isEmpty { calendar[day: cells[index].key] = MonthCalendar.Day(styled) }
        }
        add(place, .calendar(calendar))
        let within = try PrintShopPlace(object).transform
        for cell in pictures {
            let place = try self.place(cell, within: within)
            if let photo = cell[PrintShopRecord.photo] { try readPhoto(photo.data, place) } else { readArt(place) }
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

    /// A JPEG file, with the part of it that shows: left, top, width and height, from 0 to 1.
    private mutating func readPhoto(_ data: Bytes, _ place: PrintShopPlace) throws {
        let jpeg = Data(try data.slice(26, try data.long(22)).bytes)
        let part = try (0..<4).map { try data.float(6 + $0 * 4) }
        guard let image = NSImage(data: jpeg)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            otherParts.insert("photo that can’t be read")
            return
        }
        var name: String?
        if part == [0, 0, 1, 1] {
            name = package.addMedia(jpeg, type: "jpg")
        } else {
            let (width, height) = (Double(image.width), Double(image.height))
            let area = CGRect(x: part[0] * width, y: part[1] * height, width: part[2] * width, height: part[3] * height)
            name = image.cropping(to: area).flatMap { addMedia($0) }
        }
        guard let name else { return }
        add(place, .picture(Picture(media: name)))
    }

    /// Clip art is a vector drawing we can't read yet. It gets its place among the other objects now, and its picture in `drawArt`.
    private mutating func readArt(_ place: PrintShopPlace) {
        let object = PageObject(frame: place.bounds, content: .picture(Picture(media: "")))
        artPlaces.append((object.id, place.bounds))
        package.project.objects.append(object)
    }

    /// Cuts the clip art out of the file's preview, a picture of the whole page about 200 pixels wide. What the page without the art shows
    /// there too (lines, boxes, white paper) is left out, or it would be there twice.
    private mutating func drawArt() throws {
        guard !artPlaces.isEmpty else { return }
        previewArt = artPlaces.count
        let ids = Set(artPlaces.map(\.id))
        var bare = package
        bare.project.objects.removeAll { ids.contains($0.id) }
        defer { package.project.objects.removeAll { ids.contains($0.id) && package.media[$0.mediaName ?? ""] == nil } }
        let place = previewArea
        guard place.width > 0, place.height > 0, let preview, let old = Self.pixels(preview),
              let new = PageRenderer(bare).image(scale: 1)?.cropping(to: place)
                .flatMap({ Self.pixels($0, width: preview.width, height: preview.height) }) else { return }
        let (width, height) = (preview.width, preview.height)
        let (x, y) = (Double(width) / place.width, Double(height) / place.height)
        for (id, bounds) in artPlaces {
            let area = CGRect(x: (bounds.minX - place.minX) * x, y: (bounds.minY - place.minY) * y, width: bounds.width * x,
                              height: bounds.height * y).integral
                .intersection(CGRect(x: 0, y: 0, width: width, height: height))
            guard !area.isEmpty else { continue }
            let (columns, rows) = (Int(area.width), Int(area.height))
            var cut = [UInt8](repeating: 0, count: columns * rows * 4)
            for row in 0..<rows {
                for column in 0..<columns {
                    let at = CGPoint(x: Int(area.minX) + column, y: Int(area.minY) + row)
                    guard !Self.isExplained(old, by: new, at: at, width: width, height: height) else { continue }
                    let from = (Int(at.y) * width + Int(at.x)) * 4, to = (row * columns + column) * 4
                    cut[to..<(to + 4)] = old[from..<(from + 4)]
                }
            }
            guard let image = Self.image(cut, width: columns, height: rows, alpha: .last), let name = addMedia(image) else { continue }
            package[id]?.content = .picture(Picture(media: name))
            package[id]?.frame = CGRect(x: place.minX + area.minX / x, y: place.minY + area.minY / y, width: area.width / x,
                                        height: area.height / y)
        }
    }

    /// Whether a pixel of the preview could come from the page without its art: its brightness is within what is there and next to it, and it is
    /// not more colorful.
    private static func isExplained(_ old: [UInt8], by new: [UInt8], at point: CGPoint, width: Int, height: Int) -> Bool {
        func look(_ pixels: [UInt8], _ x: Int, _ y: Int) -> (light: Int, color: Int) {
            let at = (y * width + x) * 4
            let (red, green, blue) = (Int(pixels[at]), Int(pixels[at + 1]), Int(pixels[at + 2]))
            return ((red + green + blue) / 3, max(red, green, blue) - min(red, green, blue))
        }
        let (x, y) = (Int(point.x), Int(point.y))
        let near = (max(y - 2, 0)...min(y + 2, height - 1)).flatMap { y in (max(x - 2, 0)...min(x + 2, width - 1)).map { look(new, $0, y) } }
        let pixel = look(old, x, y)
        let light = near.map(\.light), color = near.map(\.color)
        // Thin lines are paler in our small picture than in the old one.
        let darkest = light.min() ?? 0, slack = darkest < 248 ? 255 : 24
        return pixel.color <= (color.max() ?? 0) + 24 && pixel.light >= darkest - slack && pixel.light <= (light.max() ?? 255) + 24
    }

    /// Red, green, blue and one more byte for each pixel, from the top left.
    private static func pixels(_ image: CGImage, width: Int? = nil, height: Int? = nil) -> [UInt8]? {
        guard let context = canvas(width: width ?? image.width, height: height ?? image.height) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
        guard let base = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        return (0..<context.height).flatMap { Array(UnsafeBufferPointer(start: base + $0 * context.bytesPerRow, count: context.width * 4)) }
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

private extension PageObject {
    var mediaName: String? { if case .picture(let picture) = content { picture.media } else { nil } }
}
