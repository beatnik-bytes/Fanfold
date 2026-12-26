import AppKit
import PDFKit
import Testing
@testable import FanfoldKit

private let english = Locale(identifier: "en_US")

/// The color at a page point, as red, green, blue.
private func pixel(_ package: ProjectPackage, _ point: CGPoint) throws -> [Int] {
    let image = try #require(PageRenderer(package, locale: english).image(scale: 1))
    let color = try #require(NSBitmapImageRep(cgImage: image).colorAt(x: Int(point.x), y: Int(point.y)))
    return [color.redComponent, color.greenComponent, color.blueComponent].map { Int(($0 * 255).rounded()) }
}

/// Where the words are, from the page's top left corner.
private func place(of words: String, in data: Data) throws -> CGRect {
    let document = try #require(PDFDocument(data: data))
    let found = try #require(document.findString(words, withOptions: []).first, "\(words) is not in the PDF")
    let page = try #require(found.pages.first)
    let bounds = found.bounds(for: page)
    return CGRect(x: bounds.minX, y: page.bounds(for: .mediaBox).height - bounds.maxY, width: bounds.width, height: bounds.height)
}

private func october(_ note: String = "Field trip") throws -> (package: ProjectPackage, day: CalendarLayout.Placed) {
    var package = ProjectPackage(project: .calendar(year: 2026, month: 10))
    let object = try #require(package.project.objects.first)
    package.setText(note, of: .day(object.id, "2026-10-14"))
    guard case .calendar(let calendar) = object.content else { throw CancellationError() }
    let day = try #require(CalendarLayout(calendar, in: object.frame).days.first { $0.cell.key == "2026-10-14" })
    return (package, day)
}

@Test func calendarTextLandsInItsDay() throws {
    let (package, day) = try october()
    let data = PageRenderer(package, locale: english).pdf()
    #expect(day.frame.contains(try place(of: "Field trip", in: data)))
    #expect(try place(of: "October 2026", in: data).maxY < day.frame.minY)
    #expect(PDFDocument(data: data)?.pageCount == 1)
}

@Test(arguments: [Project.Orientation.tall, .wide]) func weeksAndYearsAreDrawn(orientation: Project.Orientation) throws {
    var calendar = CalendarGrid(.week, year: 2026, month: 10, day: 14)
    calendar[day: "2026-10-14"].text = "Field trip"
    var package = ProjectPackage(project: .calendar(calendar, orientation: orientation))
    let object = try #require(package.project.objects.first)
    let day = try #require(CalendarLayout(calendar, in: object.frame).days.first { $0.cell.key == "2026-10-14" })
    let week = PageRenderer(package, locale: english).pdf()
    #expect(day.note.insetBy(dx: -1, dy: -1).contains(try place(of: "Field trip", in: week)))
    #expect(day.frame.minX - 1 <= (try place(of: "Wednesday", in: week)).minX)

    calendar.span = .day
    calendar[day: "2026-10-14T15"].text = "Dentist"
    package[object.id]?.content = .calendar(calendar)
    let day3 = try #require(CalendarLayout(calendar, in: object.frame).days.first { $0.cell.hour == 15 })
    let hours = PageRenderer(package, locale: english).pdf()
    #expect(day3.note.insetBy(dx: -1, dy: -1).contains(try place(of: "Dentist", in: hours)))
    #expect(day3.number.insetBy(dx: -1, dy: -1).contains(try place(of: "3 PM", in: hours)))

    calendar.span = .year
    package[object.id]?.content = .calendar(calendar)
    let year = PageRenderer(package, locale: english).pdf(), text = PDFDocument(data: year)?.string ?? ""
    #expect(["2026", "January", "June", "December"].allSatisfy(text.contains) && !text.contains("Field trip"))
    #expect(PageRenderer(package).overflows().isEmpty)
}

@Test func textBeingTypedIsLeftOut() throws {
    let (package, _) = try october()
    let id = try #require(package.project.objects.first).id
    let context = try #require(CGContext(data: nil, width: 612, height: 792, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    func drawn(_ hidden: TextTarget?) throws -> Data {
        PageRenderer(package, locale: english).draw(in: context, hidden: hidden)
        return Data(bytes: try #require(context.data), count: context.bytesPerRow * context.height)
    }
    let all = try drawn(nil)
    #expect(try drawn(nil) == all)
    #expect(try drawn(.day(id, "2026-10-14")) != all)
    #expect(try drawn(.day(id, "2026-10-15")) == all)
}

@Test func longNotesShrinkAndThenAreReported() throws {
    let short = try october("Field trip")
    #expect(PageRenderer(short.package).overflows().isEmpty)
    let longer = try october("Thanksgiving-lunch and a costume parade for all classes, families welcome")
    #expect(PageRenderer(longer.package).overflows().isEmpty)
    let tooLong = try october(String(repeating: "Bring a coat and boots. ", count: 60))
    #expect(PageRenderer(tooLong.package).overflows().map(\.frame) == [tooLong.day.frame])

    var package = ProjectPackage()
    let label = package.addText()
    package.setText("one\ntwo\nthree\nfour", of: .box(label))
    #expect(PageRenderer(package).overflows().map(\.target) == [.box(label)])
}

@Test func rotationIsClockwiseAndFrontCoversBack() throws {
    let bar = PageObject(frame: CGRect(x: 100, y: 195, width: 200, height: 10), rotation: 90, content: .text(TextBox(fill: .red)))
    let cover = PageObject(frame: CGRect(x: 180, y: 270, width: 40, height: 20), content: .text(TextBox(fill: .black)))
    let package = ProjectPackage(project: Project(objects: [bar, cover]))
    #expect(try pixel(package, CGPoint(x: 200, y: 110)) == [220, 40, 30])
    #expect(try pixel(package, CGPoint(x: 110, y: 200)) == [255, 255, 255])
    #expect(try pixel(package, CGPoint(x: 200, y: 280)) == [0, 0, 0])

    let words = PageObject(frame: CGRect(x: 100, y: 180, width: 200, height: 40), rotation: 45,
                           content: .text(TextBox(text: "XXXXXXXXXXXXXXX", style: TextStyle(size: 30, bold: true))))
    let image = try #require(PageRenderer(ProjectPackage(project: Project(objects: [words]))).image(scale: 1))
    let bitmap = NSBitmapImageRep(cgImage: image)
    func ink(_ x: Range<Int>, _ y: Range<Int>) -> Bool {
        x.contains { x in y.contains { y in (bitmap.colorAt(x: x, y: y)?.redComponent ?? 1) < 0.5 } }
    }
    // Clockwise: it starts upper left and runs to the lower right.
    #expect(ink(130..<165, 130..<165))
    #expect(!ink(235..<270, 130..<165))
}

@Test func picturesAreUprightAndFollowTheCamerasOrientation() throws {
    var package = ProjectPackage()
    let added = package.addPicture(try pictureData(width: 90, height: 60), type: "png", at: CGPoint(x: 200, y: 200))
    let id = try #require(added)
    #expect(try pixel(package, CGPoint(x: 200, y: 180)) == [0, 255, 0])
    #expect(try pixel(package, CGPoint(x: 200, y: 220)) == [0, 0, 255])
    package[id] = nil
    // Taken with the camera turned: 6 means the stored top is the right side.
    let second = package.addPicture(try pictureData(width: 90, height: 60, orientation: 6), type: "jpg", at: CGPoint(x: 200, y: 200))
    let turned = try #require(second)
    let frame = try #require(package[turned]).frame
    #expect(frame.height > frame.width)
    #expect(try pixel(package, CGPoint(x: frame.maxX - 8, y: 200))[1] > 200)
    #expect(try pixel(package, CGPoint(x: frame.minX + 8, y: 200))[2] > 200)
}

@Test func missingPicturesShow() throws {
    let object = PageObject(frame: CGRect(x: 100, y: 100, width: 100, height: 100), content: .picture(Picture(media: "gone.png")))
    let color = try pixel(ProjectPackage(project: Project(objects: [object])), CGPoint(x: 150, y: 150))
    #expect(color[0] > color[1] + 50)
}

@Test func fontsHaveTheirStyles() {
    let font = TextLayout.font(TextStyle(family: "Helvetica Neue", size: 20, bold: true, italic: true))
    #expect(font.familyName == "Helvetica Neue" && font.pointSize == 20)
    #expect(font.fontDescriptor.symbolicTraits.isSuperset(of: [.bold, .italic]))
    #expect(TextLayout.font(TextStyle(family: "No Such Family", size: 20)).pointSize == 20)
}

/// Through the real print system, saving to a file in place of paper.
@MainActor @Test(arguments: [(Project.Paper.letter, Project.Orientation.tall), (.letter, .wide), (.a4, .wide), (.tabloid, .tall)])
func printsAtRealSizeInPlace(paper: Project.Paper, orientation: Project.Orientation) throws {
    var (package, _) = try october()
    package.project.setSheet(paper: paper, orientation: orientation)
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: url) }
    let info = NSPrintInfo()
    info.jobDisposition = .save
    info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
    let operation = Printing.operation(for: package, title: "Test", info: info)
    operation.showsPrintPanel = false
    operation.showsProgressPanel = false
    #expect(operation.run())
    let printed = try Data(contentsOf: url)
    let page = try #require(PDFDocument(data: printed)?.page(at: 0))
    #expect(PDFDocument(data: printed)?.pageCount == 1)
    var size = page.bounds(for: .mediaBox).size
    if page.rotation % 180 != 0 { size = CGSize(width: size.height, height: size.width) }
    #expect(abs(size.width - package.project.sheetSize.width) < 1 && abs(size.height - package.project.sheetSize.height) < 1)
    if page.rotation == 0 {
        let expected = try place(of: "Field trip", in: PageRenderer(package).pdf())
        let actual = try place(of: "Field trip", in: printed)
        #expect(abs(actual.minX - expected.minX) < 1 && abs(actual.minY - expected.minY) < 1 && abs(actual.width - expected.width) < 1,
                "\(actual) in place of \(expected)")
    }
}
