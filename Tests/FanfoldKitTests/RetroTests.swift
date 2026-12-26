import AppKit
import PDFKit
import Testing
@testable import FanfoldKit

/// The page's pixels, by row.
private func dots(_ package: ProjectPackage, _ panel: Panel = .front, scale: Double) throws -> [[RGBA]] {
    try rows(#require(PageRenderer(package).image(panel, scale: scale)))
}

private func rows(_ image: CGImage) throws -> [[RGBA]] {
    let bytes = try #require(image.dataProvider?.data as Data?)
    return (0..<image.height).map { y in
        (0..<image.width).map { x in
            let at = y * image.bytesPerRow + x * 4
            return RGBA(red: bytes[at], green: bytes[at + 1], blue: bytes[at + 2])
        }
    }
}

private func shade(_ color: RGBA, _ retro: Retro?, paper: Project.Paper = .letter) -> ProjectPackage {
    ProjectPackage(project: Project(paper: paper, backgrounds: [.front: .color(color)], retro: retro))
}

private func share(of color: RGBA, in dots: [[RGBA]]) -> Double {
    Double(dots.joined().count { $0 == color }) / Double(dots.joined().count)
}

@Test(arguments: Retro.Ribbon.allCases) func aRetroPageHasOnlyTheRibbonsInks(ribbon: Retro.Ribbon) throws {
    var package = shade(RGBA(red: 200, green: 120, blue: 60), Retro(ribbon: ribbon))
    package.project.objects = [
        PageObject(frame: CGRect(x: 50, y: 50, width: 400, height: 100), content: .headline(Headline(text: "Party", bottomColor: .red))),
        PageObject(frame: CGRect(x: 50, y: 200, width: 400, height: 100), rotation: 20, opacity: 0.5, content: .text(TextBox(text: "at noon", fill: .gray))),
        PageObject(frame: CGRect(x: 36, y: 350, width: 540, height: 400), content: .calendar(CalendarGrid(year: 2026, month: 10)))]
    let used = Set(try dots(package, scale: 1).joined())
    #expect(used.isSubset(of: Set(ribbon.inks)) && used.count > 1)
    // Whole pixels for each dot need no blending.
    #expect(Set(try dots(package, scale: 2).joined()) == used)
    package.project.retro = nil
    #expect(Set(try dots(package, scale: 1).joined()).count > 20)
}

@Test func shadesBecomeAsManyDots() throws {
    for (level, expected) in [(255, 0.0), (250, 0), (191, 0.25), (128, 0.5), (64, 0.75), (4, 1), (0, 1)] {
        let gray = RGBA(red: UInt8(level), green: UInt8(level), blue: UInt8(level))
        #expect(abs(share(of: .black, in: try dots(shade(gray, Retro()), scale: 1)) - expected) < 0.01, "\(level)")
        #expect(share(of: .black, in: try dots(shade(gray, Retro(hasPatterns: false)), scale: 1)) == (level < 128 ? 1 : 0), "\(level)")
    }
}

@Test func dotsAreSquaresOfTheirSize() throws {
    let page = try dots(shade(.gray, Retro(dots: .large)), scale: 4)
    #expect(page.count == 792 * 4)
    // A dot of 2 points is 8 pixels wide.
    for y in stride(from: 0, to: 64, by: 8) {
        for x in stride(from: 0, to: 64, by: 8) {
            #expect(Set((0..<64).map { page[y + $0 / 8][x + $0 % 8] }).count == 1, "\(x), \(y)")
        }
    }
    #expect(Set(page[0][0..<64]).count == 2)
}

@Test func wordsAndLinesAreSolidInk() throws {
    let color = Retro(ribbon: .color), black = Retro()
    #expect(color.solid(.red) == RGBA(red: 255, green: 0, blue: 0))
    #expect(color.solid(.gray) == .black && black.solid(.gray) == .black)
    #expect(color.solid(.white) == .white && black.solid(.white) == .white)
    #expect(black.solid(RGBA(red: 0, green: 0, blue: 0, alpha: 90)).alpha == 90)

    // Red words are nothing but the ribbon's red.
    let red = ProjectPackage(project: Project(retro: color, objects: [
        PageObject(frame: CGRect(x: 100, y: 100, width: 300, height: 90), content: .headline(Headline(text: "Red", style: TextStyle(color: .red)))),
        PageObject(frame: CGRect(x: 100, y: 200, width: 300, height: 90), content: .text(TextBox(text: "Red", style: TextStyle(color: .red))))]))
    #expect(Set(try dots(red, scale: 1).joined()) == [.white, color.ribbon.inks[6]])

    // A thin gray line keeps all its dots.
    var line = DrawnShape(.line, fill: nil, outline: .gray)
    line.outlineWidth = 0.25
    let package = ProjectPackage(project: Project(retro: black, objects: [PageObject(frame: CGRect(x: 100, y: 100, width: 200, height: 20), content: .shape(line))]))
    let page = try dots(package, scale: 1)
    #expect((110..<290).allSatisfy { x in (95..<125).contains { page[$0][x] == .black } })
}

private let orange = RGBA(red: 255, green: 160, blue: 0)

/// Orange words on black were black on black with a black ribbon.
@Test(arguments: [0, 1, 2]) func lightWordsOnADarkColorAreLeftOutOfIt(place: Int) throws {
    let frame = CGRect(x: 100, y: 100, width: 200, height: 60)
    var project = Project(retro: Retro(), objects: [
        PageObject(frame: frame, content: .text(TextBox(text: "Fall Party", style: TextStyle(bold: true, color: orange), fill: place == 0 ? .black : nil)))])
    if place == 1 { project.objects.insert(PageObject(frame: frame, content: .shape(DrawnShape(.rectangle, fill: .color(.black)))), at: 0) }
    if place == 2 { project.backgrounds[.front] = .color(.black) }
    let page = try dots(ProjectPackage(project: project), scale: 1)
    let words = page[110..<150].map { Array($0[105..<295]) }
    let paper = share(of: .white, in: words)
    #expect(paper > 0.05 && paper < 0.5)
}

@Test func lightNotesOnADarkDayAreLeftOutOfIt() throws {
    var calendar = CalendarGrid(year: 2026, month: 10)
    calendar.noteStyle.color = orange
    calendar[day: "2026-10-14"].text = "dark"
    calendar[day: "2026-10-14"].fill = .black
    calendar[day: "2026-10-15"].text = "light"
    guard case .calendar(let inked) = Retro().inked(ProjectPackage(project: .calendar(calendar))).project.objects[0].content else { throw CancellationError() }
    #expect(inked.styled(day: "2026-10-14").style.color == .white && inked.styled(day: "2026-10-15").style.color == .black)
}

@Test func aHeadlinesLettersStayApartFromTheirShadow() throws {
    func inked(_ headline: Headline) throws -> Headline {
        let package = ProjectPackage(project: Project(objects: [PageObject(frame: CGRect(x: 0, y: 0, width: 300, height: 90), content: .headline(headline))]))
        guard case .headline(let result) = Retro().inked(package).project.objects[0].content else { throw CancellationError() }
        return result
    }
    let shadowed = try inked(Headline(text: "Boo", style: TextStyle(color: orange), shadow: .black))
    #expect(shadowed.style.color == .white && shadowed.outline == .black && shadowed.shadow == .black)
    let outlined = try inked(Headline(text: "Boo", style: TextStyle(color: orange), outline: .black))
    #expect(outlined.style.color == .white && outlined.outline == .black)
    // Black letters with a gray shadow are ink on a pattern.
    let dark = try inked(Headline(text: "Boo", shadow: .gray))
    #expect(dark.style.color == .black && dark.outline == nil && dark.shadow == .gray)
}

@Test func aCalendarStartsWithSmallDots() {
    #expect(Retro.suggested(for: .calendar).dots == .small && Retro.suggested(for: .card).dots == .medium)
}

/// Notes with looks of their own keep them, apart from the colors.
@Test func onlyTheColorsOfWordsChange() throws {
    let pale = TextStyle(size: 9, italic: true, color: RGBA(red: 90, green: 90, blue: 200)), loud = TextStyle(size: 20, bold: true, color: .red)
    let words = StyledText(pieces: [("quiet ", pale), ("LOUD", loud)])
    var calendar = CalendarGrid(year: 2026, month: 10)
    calendar[day: "2026-10-31"] = CalendarGrid.Day(words)
    calendar[day: "2026-10-31"].fill = .paleGray
    let package = ProjectPackage(project: Project(objects: [
        PageObject(frame: CGRect(x: 0, y: 0, width: 300, height: 100), content: .text(TextBox(words, vertical: .bottom, fill: .paleGray))),
        PageObject(frame: CGRect(x: 0, y: 100, width: 300, height: 300), content: .calendar(calendar))]))
    let inked = Retro().inked(package).project.objects
    guard case .text(let box) = inked[0].content, case .calendar(let month) = inked[1].content else { throw CancellationError() }
    for text in [box.styled, month.styled(day: "2026-10-31")] {
        #expect(text.text == "quiet LOUD" && text.runs.map(\.length) == [6, 4])
        #expect(text.runs.map(\.style.size) == [9, 20] && text.runs.allSatisfy { $0.style.color == .black })
    }
    #expect(box.vertical == .bottom && box.fill == .paleGray && month[day: "2026-10-31"].fill == .paleGray)
}

/// The screen and a banner's sheets ask for parts of a page. Those must have the dots of the whole.
@Test(arguments: Retro.Dots.allCases) func aPartOfAPageHasTheSameDots(dots size: Retro.Dots) throws {
    var package = shade(.gray, Retro(dots: size))
    package.project.objects = [PageObject(frame: CGRect(x: 60, y: 60, width: 300, height: 80), rotation: 5, content: .headline(Headline(text: "Part", bottomColor: .red)))]
    let whole = try dots(package, scale: 2), part = CGRect(x: 103, y: 67, width: 90, height: 50)
    let context = try #require(CGContext(data: nil, width: 1224, height: 1584, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.translateBy(x: 0, y: 1584)
    context.scaleBy(x: 2, y: -2)
    context.clip(to: part)
    PageRenderer(package).draw(in: context)
    let drawn = try rows(#require(context.makeImage()))
    let columns = Int(part.minX * 2)..<Int(part.maxX * 2)
    let differing = (Int(part.minY * 2)..<Int(part.maxY * 2)).reduce(0) { count, y in count + columns.count { drawn[y][$0] != whole[y][$0] } }
    // Of 18,000 pixels: a dot on the edge of a letter may be rounded the other way.
    #expect(differing <= 20)
}

/// The pattern goes on from one sheet of a banner to the next.
@Test func aBannersPatternMeetsAtTheSeams() throws {
    var package = ProjectPackage(project: Project(kind: .banner, orientation: .wide, length: 2, retro: Retro(dots: .large)))
    package.project.backgrounds[.front] = .color(.gray)
    let whole = try dots(package, scale: 1)
    let sheet = try rows(#require(PageRenderer(package).sheetImage(1, scale: 1))), placement = try #require(package.project.sheets[1].first)
    let clip = try #require(placement.clip)
    // Inside the second sheet, away from the marks.
    for y in stride(from: Int(clip.minY) + 40, to: Int(clip.minY) + 80, by: 2) {
        for x in stride(from: Int(clip.minX) + 100, to: Int(clip.minX) + 140, by: 2) {
            #expect(sheet[y][x] == whole[y - Int(placement.frame.minY)][x - Int(placement.frame.minX)], "\(x), \(y)")
        }
    }
}

@Test func theRetroLookIsPrintedAndSaved() throws {
    let package = shade(.gray, Retro(dots: .small, ribbon: .purple, hasPatterns: false))
    #expect(try ProjectPackage(fileWrapper: package.fileWrapper()) == package)

    var words = ProjectPackage(project: Project(retro: Retro(), objects: [
        PageObject(frame: CGRect(x: 100, y: 100, width: 300, height: 60), content: .text(TextBox(text: "Dots")))]))
    // In dots there are no letters left to find.
    #expect(PDFDocument(data: PageRenderer(words).pdf())?.string?.contains("Dots") != true)
    words.project.retro = nil
    #expect(PDFDocument(data: PageRenderer(words).pdf())?.string?.contains("Dots") == true)
}
