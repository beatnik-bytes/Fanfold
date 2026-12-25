import AppKit
import Testing
@testable import FanfoldKit

private func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, rotation: Double = 0) -> PageObject {
    PageObject(frame: CGRect(x: x, y: y, width: width, height: height), rotation: rotation, content: .text(TextBox()))
}

private func near(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) < 0.001 }

@Test(arguments: [0.0, 30, 90, 200])
func resizingKeepsTheOppositeCornerStill(rotation: Double) {
    let object = box(100, 100, 80, 40, rotation: rotation)
    let start = object.position(of: .bottomRight)
    let target = CGPoint(x: start.x + 13, y: start.y + 9)
    let resized = object.resized(.bottomRight, to: target, keepingShape: false)
    #expect(near(resized.position(of: .topLeft), object.position(of: .topLeft)))
    if rotation < 90 { #expect(near(resized.position(of: .bottomRight), target)) }
    let shaped = object.resized(.topLeft, to: CGPoint(x: 60, y: 90), keepingShape: true)
    #expect(abs(shaped.frame.width / shaped.frame.height - 2) < 0.001)
    #expect(near(shaped.position(of: .bottomRight), object.position(of: .bottomRight)))
}

@Test func resizingStopsBeforeTurningInsideOut() {
    let resized = box(100, 100, 80, 40).resized(.right, to: CGPoint(x: 20, y: 0), keepingShape: false)
    #expect(resized.frame == CGRect(x: 100, y: 100, width: PageObject.minimumSide, height: 40))
}

@Test func clicksFollowTheRotation() {
    let object = box(100, 100, 100, 10, rotation: 90)
    #expect(object.contains(CGPoint(x: 150, y: 70)))
    #expect(!object.contains(CGPoint(x: 110, y: 105)))
}

@Test func draggedFramesStickToNearbyLines() {
    let snapping = Snapping(page: CGSize(width: 612, height: 792), margin: 36, others: [CGRect(x: 200, y: 300, width: 50, height: 50)])
    let result = snapping.snap(CGRect(x: 33, y: 500, width: 100, height: 20), within: 5)
    #expect(result == .init(frame: CGRect(x: 36, y: 500, width: 100, height: 20), vertical: 36, horizontal: nil))
    #expect(snapping.snap(CGRect(x: 252, y: 500, width: 31, height: 20), within: 5).vertical == 250)
}

@Test func theFrontmostObjectIsClickedAndCanBeSentBack() {
    var package = ProjectPackage(project: Project(objects: [box(0, 0, 50, 50), box(0, 0, 50, 50), box(0, 0, 50, 50)]))
    let ids = package.project.objects.map(\.id)
    #expect(package.object(at: CGPoint(x: 10, y: 10))?.id == ids[2])
    package.arrange([ids[2]], .back)
    #expect(package.project.objects.map(\.id) == [ids[2], ids[0], ids[1]])
    package.arrange([ids[2]], .forward)
    #expect(package.project.objects.map(\.id) == [ids[0], ids[2], ids[1]])
    package.arrange([ids[1]], .forward)
    #expect(package.project.objects.map(\.id) == [ids[0], ids[2], ids[1]])
}

@Test func textGoesWhereItIsTyped() throws {
    var package = ProjectPackage(project: .calendar(year: 2026, month: 10))
    let calendar = try #require(package.project.objects.first).id
    let label = package.addText()
    package.setText("Birthdays:", of: .box(label))
    package.setText("Field trip", of: .day(calendar, "2026-10-14"))
    package.setText("lost", of: .box(calendar))
    #expect(package.text(of: .box(label)) == "Birthdays:")
    #expect(package.text(of: .day(calendar, "2026-10-14")) == "Field trip")
    #expect(package.text(of: .day(calendar, "2026-10-15"))?.isEmpty == true)
    #expect(package.text(of: .box(calendar)) == nil)
}

@Test(arguments: [0.0, 90])
func boxesGrowDownwardForTheirText(rotation: Double) throws {
    var object = box(100, 100, 120, 30, rotation: rotation)
    object.content = .text(TextBox(text: "one\ntwo\nthree\nfour"))
    var package = ProjectPackage(project: Project(objects: [object]))
    #expect(PageRenderer(package).overflows().count == 1)
    package.growToFit(object.id)
    let grown = try #require(package[object.id])
    #expect(PageRenderer(package).overflows().isEmpty)
    #expect(near(grown.position(of: .top), object.position(of: .top)) && grown.frame.width == 120)
    package.growToFit(object.id)
    #expect(package[object.id] == grown)
}

@Test func boxesStayAsTallAsTheirText() throws {
    var package = ProjectPackage()
    let id = package.addText()
    package.changeText(in: id) { $0.setText(String(repeating: "Many words. ", count: 30), of: .box(id)) }
    let grown = try #require(package[id]).frame
    func resize(_ size: Double) {
        package.changeText(in: id) { package in
            guard case .text(var box) = package[id]?.content else { return }
            box.style.size = size
            package[id]?.content = .text(box)
        }
    }
    // No empty room when the letters get smaller, so that the words don't move down.
    resize(12)
    let smaller = try #require(package[id]).frame
    #expect(smaller.height < grown.height / 2 && smaller.minY == grown.minY)
    #expect(PageRenderer(package).overflows().isEmpty)
    // One that was made taller stays as it is.
    package[id]?.frame.size.height = 500
    resize(10)
    #expect(package[id]?.frame.height == 500)
}

@Test func longWordsStayOnThePage() throws {
    var package = ProjectPackage()
    let id = package.addText(at: CGPoint(x: 300, y: 600))
    package.changeText(in: id) { $0.setText(String(repeating: "Many words. ", count: 120), of: .box(id)) }
    #expect(try #require(package[id]).frame.maxY > 792)
    package.keepOnPage(id)
    let frame = try #require(package[id]).frame
    #expect(frame.minY >= 0 && frame.maxY <= 792 && PageRenderer(package).overflows().isEmpty)
    guard case .text(let box) = package[id]?.content else { throw CancellationError() }
    #expect((8..<24).contains(box.style.size))
}

@Test func samePictureIsStoredOnceAndPastedElsewhere() throws {
    var package = ProjectPackage()
    let data = try pictureData(width: 1000, height: 500)
    let added = package.addPicture(data, type: "PNG")
    let first = try #require(added)
    _ = package.addPicture(data, type: "png")
    #expect(package.media.count == 1)
    let frame = try #require(package[first]).frame
    #expect(abs(frame.width - 204) < 0.01 && abs(frame.height - 102) < 0.01)
    let refused = package.addPicture(Data("not a picture".utf8), type: "png")
    #expect(refused == nil)

    var other = ProjectPackage()
    let clipping = try #require(package.clipping(of: [first]))
    let one = other.paste(clipping)[0], two = other.paste(clipping)[0]
    #expect(other.media == package.media)
    #expect(one != two && other[one]?.frame.origin != other[two]?.frame.origin)
}

@Test func changingThePaperKeepsTheLayout() {
    var project = Project.calendar(year: 2026, month: 10)
    project.objects.append(PageObject(frame: CGRect(x: 256, y: 376, width: 100, height: 40), content: .picture(Picture(media: "a"))))
    let before = project
    project.setSheet(paper: .letter, orientation: .wide)
    let calendar = project.objects[0].frame
    #expect(calendar.minX >= 0 && calendar.maxX <= 792 && calendar.maxY <= 612 && calendar.width > 650)
    #expect(project.objects[1].frame == CGRect(x: 346, y: 286, width: 100, height: 40))
    project.setSheet(paper: .letter, orientation: .tall)
    #expect(project == before)
}

func pictureData(width: Int, height: Int, orientation: Int = 1) throws -> Data {
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    // The top half (as stored) is green.
    context.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: height / 2, width: width, height: height - height / 2))
    let data = NSMutableData()
    let type = (orientation == 1 ? "public.png" : "public.jpeg") as CFString
    let destination = try #require(CGImageDestinationCreateWithData(data, type, 1, nil))
    CGImageDestinationAddImage(destination, try #require(context.makeImage()), [kCGImagePropertyOrientation: orientation] as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}
