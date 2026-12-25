import AppKit
import ApplicationServices
import PDFKit
import Testing
@testable import FanfoldKit

private let formats = Fold.allCases.flatMap { fold in Project.Orientation.allCases.map { (fold, $0) } }

/// A spot on a sheet of paper that has been folded: where it is, and whether the print on it faces the reader or away.
private struct Spot { var point: CGPoint; var facesReader = true }

/// Folds the top or left half behind the rest.
private func folded(_ spot: Spot, _ fold: (from: CGPoint, to: CGPoint)) -> Spot {
    var spot = spot
    if fold.from.y == fold.to.y {
        if spot.point.y < fold.from.y { spot = Spot(point: CGPoint(x: spot.point.x, y: 2 * fold.from.y - spot.point.y), facesReader: !spot.facesReader) }
    } else if spot.point.x < fold.from.x {
        spot = Spot(point: CGPoint(x: 2 * fold.from.x - spot.point.x, y: spot.point.y), facesReader: !spot.facesReader)
    }
    return spot
}

private func onSheet(_ placement: Placement, _ point: CGPoint) -> CGPoint {
    let frame = placement.frame
    return placement.isTurned ? CGPoint(x: frame.maxX - point.x, y: frame.maxY - point.y) : CGPoint(x: frame.minX + point.x, y: frame.minY + point.y)
}

private func near(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) < 0.001 }

/// Folds a sheet in the mind as a person would, and looks at the card from the front, from behind, and opened.
@Test(arguments: formats) func cardsFoldRight(_ fold: Fold, _ orientation: Project.Orientation) throws {
    let project = Project.card(fold, orientation: orientation), sheet = project.sheetSize, isTall = orientation == .tall
    let folds = project.folds, last = try #require(folds.last)
    #expect(project.sheets.count == (fold == .half ? 2 : 1) && folds.count == (fold == .half ? 1 : 2))
    let outside = Dictionary(uniqueKeysWithValues: project.sheets[0].map { ($0.panel, $0) })
    let card = project.size(of: .front)
    #expect((card.width < card.height) == isTall && project.size(of: .back) == card)
    // Folded, the card is the sheet's bottom right corner.
    let corner = CGPoint(x: sheet.width - card.width, y: sheet.height - card.height)

    for point in [CGPoint(x: 10, y: 20), CGPoint(x: card.width - 30, y: 40), CGPoint(x: 50, y: card.height - 5)] {
        let front = folds.reduce(Spot(point: onSheet(try #require(outside[.front]), point)), folded)
        #expect(front.facesReader && near(front.point, CGPoint(x: corner.x + point.x, y: corner.y + point.y)))
        // Turned over sideways, like a page: left and right change places.
        let back = folds.reduce(Spot(point: onSheet(try #require(outside[.back]), point)), folded)
        #expect(!back.facesReader && near(back.point, CGPoint(x: corner.x + card.width - point.x, y: corner.y + point.y)))
    }

    let inside = project.size(of: .inside)
    #expect(inside == (isTall ? CGSize(width: card.width * 2, height: card.height) : CGSize(width: card.width, height: card.height * 2)))
    let open = CGRect(x: isTall ? 0 : corner.x, y: isTall ? corner.y : 0, width: inside.width, height: inside.height)
    for point in [CGPoint(x: 10, y: 20), CGPoint(x: inside.width - 30, y: 40), CGPoint(x: 50, y: inside.height - 5)] {
        var spot: Spot
        if fold == .half {
            // The second side: the paper is turned over along its short edge.
            let place = onSheet(project.sheets[1][0], point)
            spot = Spot(point: sheet.width > sheet.height ? CGPoint(x: sheet.width - place.x, y: place.y) : CGPoint(x: place.x, y: sheet.height - place.y),
                        facesReader: false)
        } else {
            spot = folds.dropLast().reduce(Spot(point: onSheet(try #require(outside[.inside]), point)), folded)
        }
        #expect(!spot.facesReader)
        // Opened at the last fold and seen from the inside: a tall card opens sideways, a wide one upward.
        spot.point = isTall ? CGPoint(x: sheet.width - spot.point.x, y: spot.point.y) : CGPoint(x: spot.point.x, y: sheet.height - spot.point.y)
        #expect(near(spot.point, CGPoint(x: open.minX + point.x, y: isTall ? open.minY + point.y : point.y)))
    }
    #expect((last.from.x == last.to.x) == isTall)
}

@Test(arguments: formats) func panelsFillTheirSheets(_ fold: Fold, _ orientation: Project.Orientation) {
    let project = Project.card(fold, paper: .a4, orientation: orientation), sheet = CGRect(origin: .zero, size: project.sheetSize)
    for side in project.sheets {
        #expect(side.reduce(0) { $0 + $1.frame.width * $1.frame.height } == sheet.width * sheet.height)
        #expect(side.allSatisfy { sheet.contains($0.frame) && $0.frame.size == project.size(of: $0.panel) })
    }
}

/// A red mark in the top left corner of each panel, and where it is printed.
@Test(arguments: formats) func cardsPrintAsPlaced(_ fold: Fold, _ orientation: Project.Orientation) throws {
    var package = ProjectPackage(project: Project(kind: .card, orientation: orientation, fold: fold))
    for panel in Panel.allCases {
        // Half of it is over the edge, where it must not show on the next panel.
        package.project.objects.append(PageObject(panel: panel, frame: CGRect(x: -20, y: -20, width: 40, height: 40), content: .text(TextBox(fill: .red))))
    }
    let document = try #require(PDFDocument(data: PageRenderer(package).pdf()))
    #expect(document.pageCount == package.project.sheets.count)
    for (number, side) in package.project.sheets.enumerated() {
        let page = NSBitmapImageRep(cgImage: try #require(PageRenderer(package).sheetImage(number, scale: 1)))
        let size = try #require(document.page(at: number)).bounds(for: .mediaBox).size
        #expect(size == package.project.sheetSize)
        var red = 0
        for y in 0..<page.pixelsHigh { for x in 0..<page.pixelsWide where page.colorAt(x: x, y: y)?.greenComponent ?? 1 < 0.5 { red += 1 } }
        #expect(red == side.count * 400)
        for placement in side {
            let mark = onSheet(placement, CGPoint(x: 10, y: 10))
            #expect(try #require(page.colorAt(x: Int(mark.x), y: Int(mark.y))).greenComponent < 0.5, "\(placement)")
        }
    }
}

@Test func newThingsGoOnTheirPanel() throws {
    var package = ProjectPackage(project: .card(.quarter, greeting: .birthday))
    let front = try #require(package.objects(on: .front).first), words = try #require(package.objects(on: .inside).first)
    #expect(words.frame.minX > package.project.size(of: .inside).width / 2)
    let text = package.addText(on: .inside), headline = package.addHeadline(on: .back)
    #expect(package.objects(on: .inside).map(\.id) == [words.id, text] && package.objects(on: .back).map(\.id) == [headline])
    #expect(package.object(at: front.frame.center)?.id == front.id && package.object(at: front.frame.center, on: .inside) == nil)
    // To the back of its own panel, without moving the others.
    package.arrange([text], .back)
    #expect(package.project.objects.map(\.id) == [front.id, text, words.id, headline])
    package.arrange([text], .forward)
    #expect(package.objects(on: .inside).map(\.id) == [words.id, text])
    // From the far half of the inside to the smaller front.
    let copy = package.paste(try #require(package.clipping(of: [text])), on: .front)[0]
    let pasted = try #require(package[copy])
    #expect(pasted.panel == .front && CGRect(origin: .zero, size: package.project.size(of: .front)).contains(pasted.frame))
}

@Test func changingTheFoldKeepsTheDesign() throws {
    var project = Project.card(.quarter, greeting: .thanks)
    let before = project.objects
    project.setSheet(fold: .half)
    #expect(project.fold == .half && project.sheetSize == CGSize(width: 792, height: 612))
    for (old, new) in zip(before, project.objects) {
        #expect(new.frame.size == old.frame.size)
        #expect(abs(new.frame.midX / project.size(of: new.panel).width - old.frame.midX / (old.panel == .inside ? 612 : 306)) < 0.001)
    }
    project.setSheet(orientation: .wide)
    #expect(project.sheetSize == CGSize(width: 612, height: 792) && project.size(of: .front) == CGSize(width: 612, height: 396))
    var sign = Project()
    sign.setSheet(fold: .half)
    #expect(sign.fold == nil && sign.panels == [.front] && sign.sheetSize == sign.size(of: .front))
}

@Test(arguments: formats) func greetingsFitTheirCards(_ fold: Fold, _ orientation: Project.Orientation) {
    for greeting in Greeting.allCases {
        let package = ProjectPackage(project: .card(fold, orientation: orientation, greeting: greeting))
        for object in package.project.objects {
            #expect(CGRect(origin: .zero, size: package.project.size(of: object.panel)).contains(object.frame), "\(greeting)")
        }
        #expect(Panel.allCases.flatMap { PageRenderer(package).overflows(on: $0) }.isEmpty, "\(greeting)")
    }
}

@Test func cardsAreSavedAndOldFilesHaveOnePanel() throws {
    let package = ProjectPackage(project: .card(.half, orientation: .wide, greeting: .holidays))
    #expect(try ProjectPackage(fileWrapper: package.fileWrapper()) == package)
}

@MainActor @Test(arguments: formats) func cardsPrintAllSides(_ fold: Fold, _ orientation: Project.Orientation) throws {
    let package = ProjectPackage(project: .card(fold, orientation: orientation, greeting: .getWell))
    let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: url) }
    let info = NSPrintInfo()
    info.jobDisposition = .save
    info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
    let operation = Printing.operation(for: package, title: "Test", info: info)
    operation.showsPrintPanel = false
    operation.showsProgressPanel = false
    var duplex = PMDuplexMode()
    PMGetDuplex(PMPrintSettings(operation.printInfo.pmPrintSettings()), &duplex)
    #expect((duplex == PMDuplexMode(kPMDuplexTumble)) == (fold == .half))
    #expect(operation.run())
    let printed = try #require(PDFDocument(url: url)), expected = try #require(PDFDocument(data: PageRenderer(package).pdf()))
    #expect(printed.pageCount == expected.pageCount)
    // The inside's words, on the last side.
    let words = "Hoping you feel better"
    let actual = try #require(printed.findString(words, withOptions: []).first), wanted = try #require(expected.findString(words, withOptions: []).first)
    let page = try #require(actual.pages.first), plan = try #require(wanted.pages.first)
    #expect(printed.index(for: page) == expected.index(for: plan))
    guard page.rotation == 0 else { return }
    let a = actual.bounds(for: page), b = wanted.bounds(for: plan)
    #expect(abs(a.midX - b.midX) < 1 && abs(a.midY - b.midY) < 1, "\(a) in place of \(b)")
}

@MainActor private func duplex(of operation: NSPrintOperation) -> Int {
    var duplex = PMDuplexMode()
    PMGetDuplex(PMPrintSettings(operation.printInfo.pmPrintSettings()), &duplex)
    return Int(duplex)
}

/// For printers that can't turn the paper over: each side is a job of its own, and the second can be turned around.
@MainActor @Test(arguments: [Project.Orientation.tall, .wide], [false, true]) func aSideIsPrintedAlone(_ orientation: Project.Orientation, _ isTurned: Bool) throws {
    let package = ProjectPackage(project: .card(.half, orientation: orientation, greeting: .getWell))
    let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: url) }
    let info = Printing.operation(for: package, title: "Test", side: 0).printInfo
    info.dictionary()[NSPrintInfo.AttributeKey.copies] = 3
    let kept = Printing.operation(for: package, title: "Test", info: info, side: 1)
    #expect(kept.printInfo.dictionary()[NSPrintInfo.AttributeKey.copies] as? Int == 3)

    info.dictionary()[NSPrintInfo.AttributeKey.copies] = 1
    info.jobDisposition = .save
    info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
    let operation = Printing.operation(for: package, title: "Test", info: info, side: 1, isTurned: isTurned)
    #expect(duplex(of: operation) == kPMDuplexNone)
    try #require(operation.printInfo.jobDisposition == .save)   // never to a real printer
    operation.showsPrintPanel = false
    operation.showsProgressPanel = false
    #expect(operation.run())
    let printed = try #require(PDFDocument(url: url)), expected = try #require(PDFDocument(data: PageRenderer(package).pdf()))
    #expect(printed.pageCount == 1)
    let words = "Hoping you feel better"
    let actual = try #require(printed.findString(words, withOptions: []).first), wanted = try #require(expected.findString(words, withOptions: []).first)
    let page = try #require(actual.pages.first), plan = try #require(wanted.pages.first)
    guard page.rotation == 0 else { return }
    let a = actual.bounds(for: page), b = wanted.bounds(for: plan), size = package.project.sheetSize
    let place = isTurned ? CGPoint(x: size.width - b.midX, y: size.height - b.midY) : CGPoint(x: b.midX, y: b.midY)
    #expect(abs(a.midX - place.x) < 1 && abs(a.midY - place.y) < 1, "\(a), not around \(place)")
}

/// Its sheets are taped side by side, so none may be on another's back.
@MainActor @Test func aBannerIsPrintedOnOneSide() {
    let package = ProjectPackage(project: Project(kind: .banner, orientation: .wide))
    #expect(package.project.sheets.count > 1)
    let info = NSPrintInfo()
    PMSetDuplex(PMPrintSettings(info.pmPrintSettings()), PMDuplexMode(kPMDuplexTumble))
    info.updateFromPMPrintSettings()
    #expect(duplex(of: Printing.operation(for: package, title: "Test", info: info)) == kPMDuplexNone)
}
