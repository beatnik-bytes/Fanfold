import AppKit
import PDFKit
import Testing
@testable import FanfoldKit

private let directions = Project.Orientation.allCases

@Test(arguments: directions) func bannerSheetsCoverTheBannerAndOverlap(_ orientation: Project.Orientation) throws {
    for (paper, length) in [(Project.Paper.letter, 1), (.a4, 4), (.legal, 20)] {
        let project = Project(kind: .banner, paper: paper, orientation: orientation, length: length)
        let isAcross = orientation == .wide, size = project.size(of: .front), sheet = CGRect(origin: .zero, size: project.sheetSize)
        #expect((sheet.width > sheet.height) == isAcross && project.sheets.count == length && project.seams.count == length - 1)
        // What each sheet shows, along the banner.
        let shown = try project.sheets.map { side -> (from: CGFloat, to: CGFloat) in
            let placement = try #require(side.first), clip = try #require(placement.clip)
            // The printer reaches all of it, and all of the banner's height is on the sheet.
            #expect(sheet.insetBy(dx: 18, dy: 18).contains(clip) && placement.frame.size == size)
            #expect(isAcross ? clip.minY == placement.frame.minY && clip.maxY == placement.frame.maxY
                : clip.minX == placement.frame.minX && clip.maxX == placement.frame.maxX)
            return isAcross ? (clip.minX - placement.frame.minX, clip.maxX - placement.frame.minX)
                : (clip.minY - placement.frame.minY, clip.maxY - placement.frame.minY)
        }
        #expect(shown.first?.from == 0 && abs(shown[length - 1].to - (isAcross ? size.width : size.height)) < 0.001)
        for (index, seam) in project.seams.enumerated() {
            #expect(abs(shown[index].to - shown[index + 1].from - 36) < 0.001)
            // The cut leaves half of the overlap for the tape on either side.
            #expect(abs(seam - shown[index + 1].from - 18) < 0.001 && abs(shown[index].to - seam - 18) < 0.001)
        }
    }
}

/// Cuts and tapes the printed sheets and compares them with the banner.
@Test(arguments: directions) func tapedSheetsMakeTheBanner(_ orientation: Project.Orientation) throws {
    let package = ProjectPackage(project: .banner("Go Team", orientation: orientation, length: 3)), project = package.project
    let isAcross = orientation == .wide, size = project.size(of: .front)
    func canvas(_ size: CGSize) throws -> CGContext {
        let context = try #require(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        return context
    }
    let taped = try canvas(size), whole = try canvas(size)
    PageRenderer(package).draw(in: whole)
    for (number, side) in project.sheets.enumerated() {
        let placement = try #require(side.first), cut = number == 0 ? 0 : project.seams[number - 1]
        taped.saveGState()
        // Over the one before, up to its own printed edge.
        let end = isAcross ? project.sheetSize.width - 18 - placement.frame.minX : project.sheetSize.height - 18 - placement.frame.minY
        taped.clip(to: isAcross ? CGRect(x: cut, y: 0, width: end - cut, height: size.height) : CGRect(x: 0, y: cut, width: size.width, height: end - cut))
        taped.translateBy(x: -placement.frame.minX, y: -placement.frame.minY)
        PageRenderer(package).drawSheet(number, in: taped)
        taped.restoreGState()
    }
    let a = NSBitmapImageRep(cgImage: try #require(taped.makeImage())), b = NSBitmapImageRep(cgImage: try #require(whole.makeImage()))
    var different = 0, red = 0
    for y in stride(from: 0, to: a.pixelsHigh, by: 3) {
        for x in stride(from: 0, to: a.pixelsWide, by: 3) {
            // The marks are at the very edge, on the cuts.
            let across = isAcross ? y : x, along = isAcross ? x : y
            if across < 12 || across > Int(isAcross ? size.height : size.width) - 12 || project.seams.contains(where: { abs($0 - CGFloat(along)) < 2 }) { continue }
            guard let one = a.colorAt(x: x, y: y), let two = b.colorAt(x: x, y: y) else { continue }
            if abs(one.greenComponent - two.greenComponent) > 0.4 { different += 1 }
            if two.greenComponent < 0.5 { red += 1 }
        }
    }
    #expect(different == 0 && red > 5000)
    let words = try #require(PDFDocument(data: PageRenderer(package).pdf()))
    #expect(words.pageCount == 3 && words.page(at: 0)?.string?.contains("cut") != true)
    #expect(words.page(at: 1)?.string?.contains("Sheet 2: cut at the marks and tape over sheet 1") == true)
}

@Test func bannersAreAsLongAsTheirWords() throws {
    let short = Project.banner("HI"), long = Project.banner("WELCOME HOME"), down = Project.banner("HI MOM", orientation: .tall)
    #expect(short.length == 1 && (7...10).contains(long.length ?? 0))
    #expect(Project.banner(String(repeating: "WELCOME ", count: 20)).length == Project.longest)
    #expect(Project.banner(" ").objects.isEmpty)
    guard case .headline(let headline) = down.objects.first?.content else { throw CancellationError() }
    #expect(headline.text == "H\nI\n\nM\nO\nM" && down.size(of: .front).height > down.size(of: .front).width)
    // Six letters of about a sheet's width each, and a gap half as high.
    #expect((5...7).contains(down.length ?? 0))
    #expect(Headline(text: "H\n\nH").naturalShape > Headline(text: "H\nH\nH").naturalShape * 1.1)
    // Letters are not squeezed or stretched by more than rounding to whole sheets makes necessary.
    guard case .headline(let words) = long.objects.first?.content else { throw CancellationError() }
    let frame = try #require(long.objects.first).frame
    #expect(abs(words.naturalShape / (frame.width / frame.height) - 1) < 0.12)
}

/// Nothing is printed where printers can't, which would be cut off at a different place on each.
@Test(arguments: directions) func bannerSheetsKeepTheirEdgesBlank(_ orientation: Project.Orientation) throws {
    var package = ProjectPackage(project: Project(kind: .banner, orientation: orientation, length: 3))
    let size = package.project.size(of: .front)
    package.project.objects = [PageObject(frame: CGRect(origin: .zero, size: size).insetBy(dx: -50, dy: -50), content: .text(TextBox(fill: .red)))]
    let page = NSBitmapImageRep(cgImage: try #require(PageRenderer(package).sheetImage(1, scale: 1)))
    let middle = (x: page.pixelsWide / 2, y: page.pixelsHigh / 2)
    for (x, y, isRed) in [(9, middle.y, false), (page.pixelsWide - 9, middle.y, false), (middle.x, 9, false), (middle.x, page.pixelsHigh - 9, false),
                          (middle.x, middle.y, true), (page.pixelsWide - 22, 60, true)] {
        // White paper or nothing at all.
        let color = try #require(page.colorAt(x: x, y: y))
        #expect((color.alphaComponent > 0.5 && color.greenComponent < 0.5) == isRed, "\(x) \(y)")
    }
}

@Test func aBannersLengthStretchesItsWords() throws {
    var package = ProjectPackage(project: .banner("Welcome", length: 4))
    let picture = package.addText()
    let before = package.project
    package.project.setSheet(length: 8)
    let ratio = package.project.size(of: .front).width / before.size(of: .front).width
    let words = try #require(package.project.objects.first).frame
    #expect(package.project.length == 8 && abs(words.width - before.objects[0].frame.width * ratio) < 0.01)
    #expect(package[picture]?.frame.size == before.objects[1].frame.size)
    package.project.setSheet(length: 99)
    #expect(package.project.length == Project.longest)
    #expect(try ProjectPackage(fileWrapper: package.fileWrapper()) == package)
    var sign = Project()
    sign.setSheet(length: 3)
    #expect(sign.length == nil && sign.sheets.count == 1)
}
