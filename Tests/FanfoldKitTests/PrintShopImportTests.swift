import AppKit
import Testing
@testable import FanfoldKit

/// Writes made-up Print Shop files, record by record, as `PrintShopFile.swift` describes them.
struct Old {
    var name: String
    var data = Data()
    var children: [Old] = []

    static func big(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).bigEndian) { Data($0) } }
    static func long(_ values: Int...) -> Data { Data(values.flatMap { withUnsafeBytes(of: UInt32($0).littleEndian) { Array($0) } }) }
    static func floats(_ values: [Double]) -> Data {
        Data(values.flatMap { withUnsafeBytes(of: Float($0).bitPattern.littleEndian) { Array($0) } })
    }
    static func padded(_ text: String, _ length: Int) -> Data { Data(text.utf8) + Data(count: length - text.utf8.count) }

    func bytes() -> Data {
        var payload = Data(), directory = Data()
        for child in children {
            let bytes = child.bytes()
            directory += Data(child.name.unicodeScalars.map { UInt8($0.value) }) + Self.big(0) + Data([2, 0, 0, 0])
            directory += Self.big(payload.count) + Self.big(bytes.count) + Data("MMMM".utf8) + Data(count: 8)
            payload += bytes
        }
        let offset = payload.count
        payload += data
        var header = Data([0, 0, 0xa6, 0x79]) + Data("MMMM".utf8) + Data(count: 4) + Data("PSD5RDOC".utf8) + Data(count: 4)
        for value in [children.count, payload.count, 0, data.isEmpty ? 0xffff_ffff : offset, data.count] { header += Self.big(value) }
        header += Data(count: 12)
        return header + payload + (children.isEmpty ? Data(count: 32) : directory)
    }

    /// Sizes and places are in points here and in twentieths in the file.
    static func object(_ kind: String, _ frame: CGRect, scale: (Double, Double) = (1, 1), turned degrees: Double = 0, outline: Int = 0,
                       fill: Data = Data(count: 4), _ children: [Old]) -> Old {
        let (sine, cosine) = (sin(degrees * .pi / 180), cos(degrees * .pi / 180))
        let view = floats([frame.width * 20, frame.height * 20, cosine * scale.0, sine * scale.0, -sine * scale.1, cosine * scale.1,
                           frame.minX * 20, frame.minY * 20]) + long(outline) + Data(count: 24)
        return Old(name: "COMP", data: long(kind.utf8.count + 1) + padded(kind, kind.utf8.count + 1),
                   children: [Old(name: "VIEW", data: view, children: [Old(name: "CBKD", data: fill)])] + children)
    }

    static func fonts(_ fonts: [(family: String, size: Double, traits: Int, color: [UInt8])]) -> Data {
        var table = long(fonts.count)
        for font in fonts {
            table += long(font.traits, Int(font.size * 20), 0, 0) + padded(font.family, 256) + long(1)
            table += Data(font.color.flatMap { [$0, $0] })
        }
        return table
    }

    /// `sizes` are those of a card's front and inside, in points.
    static func file(wide: Bool = false, margin: Double = 0, preview: Data? = nil, format: String = "", sizes: [CGSize] = [], _ objects: [Old]) -> Data {
        let (width, height) = wide ? (792.0, 612.0) : (612.0, 792.0)
        let sheet = [width, height, margin, margin, width - margin, height - margin].map { Int($0 * 20) }
        var start = Data(count: 471)
        if !format.isEmpty {
            start.replaceSubrange(0xf4..<(0xf8 + format.utf8.count), with: long(format.utf8.count + 1) + Data(format.utf8))
            let numbers = floats(sizes.flatMap { [$0.width / 72, $0.height / 72] }), at = 0xf8 + format.utf8.count + 1 + 0x38
            start.replaceSubrange(at..<(at + numbers.count), with: numbers)
        }
        let page = start + sheet.reduce(Data()) { $0 + long($1) } + Data(count: 86)
        let thumbnail = preview.map { [Old(name: "TMBN", data: long($0.count) + $0)] } ?? []
        return Old(name: "", children: thumbnail + [Old(name: "PSD5", data: page, children: objects)]).bytes()
    }

    static func day(_ index: Int, _ rtf: String) -> Old {
        rtf.isEmpty ? Old(name: "CeLL", data: long(index, 0, 0) + Data(count: 5), children: [Old(name: "ASTR", data: long(0))])
            : Old(name: "CeLL", data: long(index, 0x10000, rtf.utf8.count) + Data(rtf.utf8), children: [Old(name: "ASTR", data: long(0))])
    }

    static func calendar(_ frame: CGRect, scale: (Double, Double) = (1, 1), neighbors: Bool = false, _ days: [Old]) -> Old {
        var settings = Data(count: 739)
        settings[0] = neighbors ? 1 : 0
        settings.replaceSubrange(0x27..<0x2b, with: floats([40]))
        settings.replaceSubrange(0x1bb..<0x1bf, with: [10, 18, 0xd8, 0x07])
        for (use, font) in [5: 0, 6: 1, 9: 2, 10: 2] { settings.replaceSubrange((0x271 + use * 10)..<(0x275 + use * 10), with: long(font)) }
        let table = fonts([("Lucida Grande", 20, 2, [0, 0, 0]), ("Lucida Grande", 20, 2, [221, 8, 6]), ("NoSuchFont", 12, 1, [0, 0, 0])])
        return object("Monthly Calendar", frame, scale: scale,
                      [Old(name: "Calb", data: settings, children: [Old(name: "FONT", data: table)])] + days)
    }

    /// One look for all, given as tags; each paragraph is centered or not.
    static func text(_ frame: CGRect, _ paragraphs: [String], centered: Bool, tags: [(String, Int)], outline: Int = 0, fill: Data = Data(count: 4),
                     fonts table: Data) -> Old {
        func style(_ base: Int, _ id: Int, _ tags: [(String, Int)]) -> Data {
            var style = long(base, 0x1000, id, 0xffff_ffff, tags.count)
            for (tag, value) in tags { style += Data(tag.utf8.reversed()) + long(0, value) }
            return style
        }
        var story = long(0xbaca_acab, 0x1000, 0x1000, 1, 0xffff_ffff, 0) + style(1, 2, tags)
        story += style(1, 3, centered ? [("paln", 0)] : []) + Data(count: 60)
        for paragraph in paragraphs {
            let units = Array(paragraph.utf16)
            story += padded("scContUnit", 32) + Data(count: 20) + long(units.count + 1)
            for (index, unit) in units.enumerated() { story += long(Int(unit) | (index == units.count - 1 ? 0x80_0000 : 0)) }
            story += long(0, 1, 2, 0, 3)
        }
        return object("Text", frame, outline: outline, fill: fill, [Old(name: "FONT", data: table), Old(name: "Ston", data: story)])
    }
}

/// A drawing 100 by 100, not compressed.
func drawing(_ count: UInt8, _ commands: [UInt8]) -> Data { Data([0, 1, 100, 0, 100, 0, count, 0, 0, 0, 0, 0, 0, 0, 0, 0] + commands) }

private func imported(_ file: Data) throws -> PrintShopImport { try PrintShopImport(file) }

private func calendar(_ package: ProjectPackage) throws -> (frame: CGRect, MonthCalendar) {
    for object in package.project.objects { if case .calendar(let calendar) = object.content { return (object.frame, calendar) } }
    throw CancellationError()
}

private func close(_ a: CGRect, _ b: CGRect, within: Double = 0.1) -> Bool {
    max(abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.width - b.width), abs(a.height - b.height)) < within
}

private let note = #"{\rtf1\ansi{\fonttbl\f0 LucidaGrande;}{\colortbl;\red255\green0\blue0;}\f0\fs16 Letter C\#u{5c}"# + "\n"
    + #"\fs24\b\cf1 Pictures\#u{5c}"# + "\n" + #"\#u{5c}"# + "\n}"

@Test func calendarKeepsItsDatesTextAndPlace() throws {
    let file = Old.file(margin: 9, [Old.calendar(CGRect(x: 20, y: 90, width: 500, height: 500), scale: (1.1, 1.3), [
        Old.day(0, #"{\rtf1\ansi{\fonttbl\f0 Helvetica;}\f0\fs20 We work together.}"#), Old.day(3, note), Old.day(9, ""),
    ])])
    let old = try imported(file)
    #expect(old.package.project.kind == .calendar && old.package.project.paper == .letter && old.package.project.orientation == .tall)
    let (frame, calendar) = try calendar(old.package)
    // Places are measured from the old printer's margin.
    #expect(close(frame, CGRect(x: 29, y: 99, width: 550, height: 650)))
    #expect(calendar.year == 2008 && calendar.month == 10)
    #expect(calendar.days.keys.sorted() == ["2008-09-28", "2008-10-01"])
    // The empty lines at the end are gone, and the two looks are kept.
    let day = calendar.styled(day: "2008-10-01")
    #expect(day.text == "Letter C\nPictures")
    #expect(day.runs.map(\.style.size) == [6.6, 9.9])
    #expect(day.runs.map(\.style.bold) == [false, true])
    #expect(day.runs.last?.style.color.green ?? 255 < 60 && day.runs.last?.style.color.red ?? 0 > 200)
    #expect(calendar.numberStyle.size == 16.5 && calendar.numberStyle.italic)
    #expect(calendar.sundayColor == RGBA(red: 221, green: 8, blue: 6) && calendar.sundayNameColor == .black)
    #expect(calendar.lineWidth == 2 && !calendar.showsNeighborDays)
    #expect(calendar.weekdayStyle.family == "Helvetica" && old.notes.contains { $0.contains("NoSuchFont") })
}

@Test func textBeforeTheFirstIsDrawnInItsSquare() throws {
    let file = Old.file([Old.calendar(CGRect(x: 20, y: 90, width: 560, height: 600), [
        Old.day(0, #"{\rtf1\ansi{\fonttbl\f0 Helvetica;}\f0\fs20 Together}"#),
    ])])
    let package = try imported(file).package
    let (frame, calendar) = try calendar(package)
    let layout = CalendarLayout(calendar, in: frame)
    #expect(layout.days.count == 42)
    let square = try #require(layout.days.first)
    #expect(layout.day(at: square.frame.center)?.cell.key == "2008-09-28")
    let image = try #require(PageRenderer(package).image(scale: 1))
    let bitmap = NSBitmapImageRep(cgImage: image)
    func isMarked(_ area: CGRect) -> Bool {
        let area = area.insetBy(dx: 2, dy: 2).integral
        return (Int(area.minX)..<Int(area.maxX)).contains { x in
            (Int(area.minY)..<Int(area.maxY)).contains { (bitmap.colorAt(x: x, y: $0)?.redComponent ?? 1) < 0.6 }
        }
    }
    // Its text shows, but not its date.
    #expect(isMarked(square.note) && !isMarked(square.number))
    let first = try #require(layout.days.first { $0.cell.key == "2008-10-01" })
    #expect(isMarked(first.number))
}

@Test func textBoxesKeepTheirLook() throws {
    let fonts = Old.fonts([("Lucida Grande", 12, 0, [0, 0, 0]), ("Lucida Grande", 42, 1, [255, 128, 0])])
    let box = CGRect(x: 116, y: 270, width: 382, height: 54)
    let old = try imported(Old.file([
        Old.text(box, ["Closed – Fall Break"], centered: true, tags: [("gcol", 1), ("grnd", 1), ("gsiz", 840)], outline: 1,
                 fill: Data([1, 0, 0, 0, 0xd1, 0xd1, 0xd2, 0xd2, 0xd3, 0xd3]), fonts: fonts),
        Old.text(CGRect(x: 10, y: 10, width: 200, height: 90), ["Shape: Star", "Color: Red"], centered: false, tags: [], fonts: fonts),
    ]))
    let objects = old.package.project.objects
    #expect(objects.count == 2 && old.notes.isEmpty && old.package.project.kind == .sign)
    guard case .text(let closed) = objects.first?.content, case .text(let plain) = objects.last?.content else { throw CancellationError() }
    #expect(close(objects[0].frame, box))
    #expect(closed.text == "Closed – Fall Break")
    // 42 points in the old app are 31.5 on paper.
    #expect(closed.style == TextStyle(family: "Lucida Grande", size: 31.5, bold: true, color: RGBA(red: 255, green: 128, blue: 0),
                                      alignment: .center))
    #expect(closed.fill == RGBA(red: 0xd1, green: 0xd2, blue: 0xd3) && closed.border == .black && closed.vertical == .middle)
    #expect(plain.text == "Shape: Star\nColor: Red" && plain.style.size == 9 && plain.style.alignment == .left)
    #expect(plain.fill == nil && plain.border == nil && plain.vertical == .top)
}

private func picture(width: Int, height: Int, _ type: NSBitmapImageRep.FileType, draw: (CGContext) -> Void) throws -> Data {
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(.white)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    draw(context)
    let image = try #require(context.makeImage())
    return try #require(NSBitmapImageRep(cgImage: image).representation(using: type, properties: [:]))
}

@Test func photosKeepTheirPlaceAndTurn() throws {
    let jpeg = try picture(width: 40, height: 20, .jpeg) { _ in }
    func photo(_ part: [Double]) -> [Old] {
        [Old(name: PrintShopRecord.photo, data: Data(count: 2) + Old.long(100) + Old.floats(part) + Old.long(jpeg.count) + jpeg)]
    }
    let frame = CGRect(x: 200, y: 200, width: 100, height: 50)
    let package = try imported(Old.file([Old.object("PSD Photo", frame, scale: (2, 2), turned: 30, photo([0, 0, 1, 1])),
                                         Old.object("PSD Photo", frame, photo([0.5, 0, 0.5, 1]))])).package
    let turned = try #require(package.project.objects.first)
    #expect(abs(turned.rotation - 30) < 0.01 && abs(turned.frame.width - 200) < 0.01 && abs(turned.frame.height - 100) < 0.01)
    let corner = turned.position(of: .topLeft)
    #expect(hypot(corner.x - 200, corner.y - 200) < 0.01)
    let media = try package.project.objects.map { object -> Data in
        guard case .picture(let picture) = object.content else { throw CancellationError() }
        return try #require(package.media[picture.media])
    }
    #expect(media.first == jpeg)
    #expect(NSBitmapImageRep(data: media[1])?.pixelsWide == 20)
}

@Test func clipArtKeepsItsPlaceAndIsSavedOnce() throws {
    // Green in its top left quarter.
    let art = Data(count: 14) + drawing(2, [0x0e, 0, 200, 0, 0x02, 1, 0, 0, 50, 0, 50, 0, 100, 0])
    let child = [Old(name: PrintShopRecord.art, data: art)]
    let old = try imported(Old.file([
        Old.object("SquareGraphic", CGRect(x: 100, y: 100, width: 100, height: 100), child),
        Old.object("SquareGraphic", CGRect(x: 100, y: 300, width: 100, height: 100), child),
        // Mirrored: from its right edge toward the left.
        Old.object("SquareGraphic", CGRect(x: 500, y: 100, width: 100, height: 100), scale: (-1, 1), child),
        Old.object("SquareGraphic", CGRect(x: 100, y: 500, width: 100, height: 100), [Old(name: PrintShopRecord.art, data: art.prefix(40))]),
    ]))
    #expect(old.package.project.objects.count == 3 && old.package.media.count == 2)
    #expect(old.notes.count == 1 && old.notes.first?.contains("clip art that can’t be read") == true)
    let image = try #require(PageRenderer(old.package).image(scale: 1))
    let page = NSBitmapImageRep(cgImage: image)
    func isGreen(_ x: Int, _ y: Int) -> Bool { (page.colorAt(x: x, y: y)?.redComponent ?? 1) < 0.5 }
    #expect(isGreen(125, 125) && !isGreen(175, 125) && !isGreen(125, 175) && !isGreen(175, 175))
    #expect(isGreen(125, 325))
    #expect(isGreen(475, 125) && !isGreen(425, 125) && !isGreen(475, 175) && !isGreen(425, 175))
}

@Test(arguments: [(1, Headline.Shape.straight), (64, .arch), (71, .wave), (9, nil)])
func headlinesKeepTheirPlaceAndShape(_ number: Int, _ shape: Headline.Shape?) throws {
    var data = Old.long(14) + Old.padded("Lucida Grande", 14) + Data(count: 212) + Old.long(13) + Old.padded("December 2006", 22)
    data[18 + 2] = 1
    data[18 + 40] = UInt8(number)
    data.replaceSubrange((18 + 68)..<(18 + 74), with: [0xff, 0xff, 0, 0, 0x0e, 0x0e])
    let frame = CGRect(x: 100, y: 10, width: 400, height: 80)
    let old = try imported(Old.file([Old.object("Headline", frame, [Old(name: "Head", data: data)])]))
    guard let object = old.package.project.objects.first, case .headline(let headline) = object.content else { throw CancellationError() }
    #expect(object.frame.size == frame.size)
    #expect(headline.text == "December 2006" && headline.style.bold && headline.style.color == RGBA(red: 255, green: 0, blue: 14))
    #expect(headline.shape == shape ?? .straight)
    #expect(old.notes.contains { $0.contains("December 2006") } == (shape == nil))
}

@Test func bannersKeepTheirSheets() throws {
    let fonts = Old.fonts([("Lucida Grande", 100, 0, [0, 0, 0])])
    let old = try imported(Old.file(wide: true, [
        Old.text(CGRect(x: 0, y: 0, width: 2376, height: 594), ["In Like a Lion"], centered: true, tags: [], fonts: fonts),
    ]))
    let object = try #require(old.package.project.objects.first)
    // Three sheets, as before, less what overlaps.
    let project = old.package.project, scale = 2196.0 / 2376
    #expect(project.kind == .banner && project.length == 3 && project.orientation == .wide && project.size(of: .front) == CGSize(width: 2196, height: 576))
    #expect(close(object.frame, CGRect(x: 0, y: 288 - 297 * scale, width: 2196, height: 594 * scale)))
    guard case .text(let box) = object.content else { throw CancellationError() }
    #expect(abs(box.style.size - 75 * scale) < 0.1)
    #expect(old.notes.contains { $0.contains("overlap") })
}

@Test func whatIsLeftOutIsReported() throws {
    let old = try imported(Old.file([Old.object("Hologram", CGRect(x: 0, y: 0, width: 50, height: 50), [])]))
    #expect(old.package.project.objects.isEmpty)
    #expect(old.notes.contains { $0.contains("Hologram") })
}

@Test func otherFilesAndDamageAreRefused() throws {
    #expect(throws: PrintShopImport.Failure.notPrintShop) { try PrintShopImport(Data("Hello".utf8)) }
    #expect(throws: PrintShopImport.Failure.notPrintShop) { try PrintShopImport(Data()) }
    let whole = Old.file([Old.calendar(CGRect(x: 20, y: 90, width: 500, height: 500), [Old.day(3, note)])])
    _ = try PrintShopImport(whole)
    #expect(throws: PrintShopImport.Failure.damaged) { try PrintShopImport(whole.prefix(whole.count / 2)) }
    // Any wrong byte may spoil the project, but must never crash.
    for index in stride(from: 8, to: whole.count, by: 7) {
        for value in [0xff, 0x7f] as [UInt8] {
            var broken = whole
            broken[index] = value
            _ = try? PrintShopImport(broken)
        }
    }
}

/// The real projects aren't in the repository: they are a school's and a family's.
private let realFolder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../TWPM").standardizedFileURL
private let realFiles = ((try? FileManager.default.contentsOfDirectory(at: realFolder, includingPropertiesForKeys: nil)) ?? [])
    .filter { $0.pathExtension == "psf" }

@Test(.enabled(if: !realFiles.isEmpty)) func everyRealProjectOpens() throws {
    #expect(realFiles.count == 45)
    for file in realFiles {
        let old = try PrintShopImport(Data(contentsOf: file))
        #expect(!old.package.project.objects.isEmpty, "\(file.lastPathComponent)")
        guard file.lastPathComponent.contains("Calendar"), let (_, calendar) = try? calendar(old.package) else { continue }
        #expect(file.lastPathComponent.contains("\(calendar.title(locale: Locale(identifier: "en_US")))"), "\(file.lastPathComponent)")
        #expect(PageRenderer(old.package).overflows().isEmpty, "\(file.lastPathComponent)")
    }
}

@Test func bordersAndLinesOfOldProjectsAreKept() throws {
    let pieces = Data(count: 6) + oldPieces(count: 11, mask: 0x49, mirrored: 0x49, size: (95, 95))
    let ends = Data(count: 6) + oldPieces(count: 3, mask: 0x5, mirrored: 0, size: (54, 54))
    let old = try imported(Old.file([
        Old.object("Border", CGRect(x: 0, y: 0, width: 612, height: 792), [Old(name: PrintShopRecord.border, data: pieces)]),
        Old.object("MiniBorder", CGRect(x: 100, y: 200, width: 300, height: 200), [Old(name: PrintShopRecord.border, data: pieces)]),
        Old.object("HorizontalLine", CGRect(x: 50, y: 500, width: 400, height: 20), [Old(name: PrintShopRecord.line, data: ends)]),
        Old.object("Border", CGRect(x: 0, y: 0, width: 612, height: 792), [Old(name: PrintShopRecord.border, data: Data(pieces.prefix(90)))]),
    ]))
    let objects = old.package.project.objects
    guard objects.count == 3, case .border(let page) = objects[0].content, case .border(let small) = objects[1].content,
          case .line(let line) = objects[2].content else { throw CancellationError() }
    #expect(page.thickness == Border.pageThickness && small.thickness == Border.smallThickness)
    #expect(page.pieces.count == 3 && page.pieces.values.allSatisfy { old.package.media[$0.media] != nil })
    #expect(line.right == nil && !line.left.isMirrored && close(objects[2].frame, CGRect(x: 50, y: 500, width: 400, height: 20)))
    #expect(old.notes.count == 1 && old.notes[0].contains("border that can’t be read"))
}

/// The projects that came with the old app hold the same, packed.
@Test func packedProjectsOpen() throws {
    let whole = Old.file([Old.object("MiniBorder", CGRect(x: 100, y: 200, width: 300, height: 200),
                                     [Old(name: PrintShopRecord.border, data: Data(count: 6) + oldPieces(count: 11, mask: 1, mirrored: 0, size: (95, 95)))])])
    let packed = Data([0x78, 0xda]) + (try (whole as NSData).compressed(using: .zlib) as Data)
    func project(_ size: Int, _ packed: Data) -> Old { Old(name: "PROJ", data: Old(name: "", children: [
        Old(name: "TMBN", data: Old.long(3) + Data([1, 2, 3, 4, 5])), Old(name: "ZPD5", data: Old.long(size, packed.count) + packed),
    ]).bytes()) }
    #expect(try imported(project(whole.count, packed).data).package.project.objects.count == 1)
    for (size, data) in [(whole.count + 1, packed), (whole.count, packed.prefix(packed.count / 2)), (whole.count, Data(count: 40)), (1 << 30, packed), (0, Data())] {
        #expect(throws: PrintShopImport.Failure.damaged) { try imported(project(size, data).data) }
    }

    let good = project(whole.count, packed)
    let collection = Old(name: "", children: [Old(name: "CONT", children: [
        Old(name: "RMHD", data: Old.long(2, 0), children: [Old(name: "RMPF", data: Old.long(6, 7, 1, 10, 0, 0), children: [good]),
                                                           Old(name: "RMPF", data: Old.long(0, 8, 1, 10, 0, 0), children: [good])]),
        Old(name: "NAMS", data: Data("First\0Second\0".utf8)),
    ])]).bytes()
    let designs = try PrintShopDesigns(collection).designs
    #expect(designs.map(\.name) == ["Second", "First"])
    for design in designs { #expect(collection[design.start..<(design.start + design.length)] == good.data) }
    #expect(PrintShopDesigns.preview(good.data) == Data([1, 2, 3, 4, 5]))
}
