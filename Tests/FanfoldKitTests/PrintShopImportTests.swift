import AppKit
import Testing
@testable import FanfoldKit

/// Writes made-up Print Shop files, record by record, as `PrintShopFile.swift` describes them.
private struct Old {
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

    static func file(wide: Bool = false, margin: Double = 0, preview: Data? = nil, _ objects: [Old]) -> Data {
        let (width, height) = wide ? (792.0, 612.0) : (612.0, 792.0)
        let sheet = [width, height, margin, margin, width - margin, height - margin].map { Int($0 * 20) }
        let page = Data(count: 471) + sheet.reduce(Data()) { $0 + long($1) } + Data(count: 86)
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

@Test func clipArtComesFromThePreviewWithoutTheLinesAroundIt() throws {
    let art = CGRect(x: 100, y: 300, width: 150, height: 150)
    let month = CGRect(x: 20, y: 90, width: 560, height: 600)
    let days = CalendarLayout({ var c = MonthCalendar(year: 2008, month: 10); (c.showsTitle, c.alwaysSixWeeks) = (false, true); return c }(), in: month)
    // A quarter of the page's size: the calendar's column lines, and a green square in the middle of the art's place.
    let preview = try picture(width: 153, height: 198, .png) { context in
        context.translateBy(x: 0, y: 198)
        context.scaleBy(x: 0.25, y: -0.25)
        context.setFillColor(.black)
        for day in days.days { context.fill(CGRect(x: day.frame.minX - 2, y: 130, width: 4, height: 560)) }
        context.setFillColor(CGColor(red: 0, green: 0.7, blue: 0, alpha: 1))
        context.fill(CGRect(x: 140, y: 340, width: 70, height: 70))
    }
    let old = try imported(Old.file(preview: preview, [Old.calendar(month, []),
                                                       Old.object("SquareGraphic", art, [Old(name: PrintShopRecord.art, data: Data([1, 2, 3, 4]))])]))
    #expect(old.notes.contains { $0.contains("clip art") })
    let object = try #require(old.package.project.objects.last)
    guard case .picture(let picture) = object.content else { throw CancellationError() }
    #expect(close(object.frame, art, within: 5))
    let media = try #require(old.package.media[picture.media])
    let image = try #require(NSBitmapImageRep(data: media))
    func alpha(_ x: Double, _ y: Double) -> Double {
        let point = CGPoint(x: (x - object.frame.minX) / 4, y: (y - object.frame.minY) / 4)
        return Double(image.colorAt(x: Int(point.x), y: Int(point.y))?.alphaComponent ?? -1)
    }
    #expect(alpha(165, 370) == 1)
    #expect(alpha(180, 430) == 0)
    // On the line between two days, above the square.
    #expect(alpha(180, 310) == 0)
}

@Test func headlinesFillTheirPlace() throws {
    var data = Old.long(14) + Old.padded("Lucida Grande", 14) + Data(count: 212) + Old.long(13) + Old.padded("December 2006", 22)
    data[18 + 2] = 1
    data.replaceSubrange((18 + 68)..<(18 + 74), with: [0xff, 0xff, 0, 0, 0x0e, 0x0e])
    let frame = CGRect(x: 100, y: 10, width: 400, height: 80)
    let old = try imported(Old.file([Old.object("Headline", frame, [Old(name: "Head", data: data)])]))
    guard case .text(let box) = old.package.project.objects.first?.content else { throw CancellationError() }
    #expect(box.text == "December 2006" && box.style.bold && box.style.color == RGBA(red: 255, green: 0, blue: 14))
    let size = TextLayout.size(box.styled, width: 392)
    #expect(size.height <= 72 && size.width <= 392 && (size.height > 60 || size.width > 370))
    #expect(old.notes.contains { $0.contains("December 2006") })
}

@Test func bannersAreShrunkToTheSheet() throws {
    let fonts = Old.fonts([("Lucida Grande", 100, 0, [0, 0, 0])])
    let old = try imported(Old.file(wide: true, [
        Old.text(CGRect(x: 0, y: 0, width: 2376, height: 594), ["In Like a Lion"], centered: true, tags: [], fonts: fonts),
    ]))
    let object = try #require(old.package.project.objects.first)
    #expect(close(object.frame, CGRect(x: 36, y: 216, width: 720, height: 180)))
    guard case .text(let box) = object.content else { throw CancellationError() }
    #expect(abs(box.style.size - 75 * 720 / 2376) < 0.1)
    #expect(old.notes.contains { $0.contains("shrunk") })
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
