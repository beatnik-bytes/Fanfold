import AppKit
import Testing
@testable import FanfoldKit

private let red = RGBA(red: 255, green: 0, blue: 0), blue = RGBA(red: 0, green: 0, blue: 255)

/// The color at a page point, as red, green, blue.
private func pixel(_ package: ProjectPackage, _ x: Double, _ y: Double, on panel: Panel = .front) throws -> [Int] {
    let image = try #require(PageRenderer(package).image(panel, scale: 1))
    let color = try #require(NSBitmapImageRep(cgImage: image).colorAt(x: Int(x), y: Int(y)))
    return [color.redComponent, color.greenComponent, color.blueComponent].map { Int(($0 * 255).rounded()) }
}

private func shape(_ shape: DrawnShape, _ frame: CGRect = CGRect(x: 100, y: 100, width: 200, height: 100)) -> ProjectPackage {
    ProjectPackage(project: Project(objects: [PageObject(frame: frame, content: .shape(shape))]))
}

@Test(arguments: DrawnShape.Form.allCases) func shapesTouchTheirFrame(_ form: DrawnShape.Form) {
    let frame = CGRect(x: 10, y: 20, width: 300, height: 120)
    let bounds = DrawnShape(form).path(in: frame).boundingBoxOfPath
    guard form != .line else { return #expect(bounds == CGRect(x: 10, y: 80, width: 300, height: 0)) }
    for (a, b) in [(bounds.minX, frame.minX), (bounds.minY, frame.minY), (bounds.maxX, frame.maxX), (bounds.maxY, frame.maxY)] {
        #expect(abs(a - b) < 2.5, "\(form): \(bounds)")
    }
}

@Test func shapesAreFilledAndOutlined() throws {
    let page = shape(DrawnShape(.oval, fill: .color(red), outline: blue, outlineWidth: 6))
    #expect(try pixel(page, 200, 150) == [255, 0, 0])
    #expect(try pixel(page, 101, 150) == [0, 0, 255])
    // The frame's corner is outside an oval.
    #expect(try pixel(page, 104, 104) == [255, 255, 255])
    #expect(try pixel(shape(DrawnShape(.line, fill: .color(red), outline: blue, outlineWidth: 4)), 200, 150) == [0, 0, 255])
    #expect(try pixel(shape(DrawnShape(.line, fill: .color(red), outline: blue, outlineWidth: 4)), 200, 130) == [255, 255, 255])
}

@Test func blendsRunTheirWay() throws {
    func ends(_ angle: Double, _ first: (Double, Double), _ last: (Double, Double)) throws {
        let page = shape(DrawnShape(.rectangle, fill: .blend(Blend(red, blue, angle: angle))))
        let (a, b) = (try pixel(page, first.0, first.1), try pixel(page, last.0, last.1))
        #expect(a[0] > 235 && a[2] < 20 && b[0] < 20 && b[2] > 235, "\(angle): \(a) to \(b)")
    }
    try ends(90, (200, 101), (200, 198))
    try ends(0, (101, 150), (298, 150))
    try ends(270, (200, 198), (200, 101))
    try ends(45, (101, 101), (298, 198))
    let round = shape(DrawnShape(.rectangle, fill: .blend(Blend(red, blue, isRound: true))))
    let (middle, corner) = (try pixel(round, 200, 150), try pixel(round, 101, 101))
    #expect(middle[0] > 245 && corner[2] > 235)
}

@Test func onlyWhatIsDrawnCanBeClicked() {
    let filled = shape(DrawnShape(.triangle, fill: .color(red))), hollow = shape(DrawnShape(.rectangle, outline: red))
    #expect(filled.object(at: CGPoint(x: 200, y: 180)) != nil && filled.object(at: CGPoint(x: 105, y: 105)) == nil)
    #expect(hollow.object(at: CGPoint(x: 200, y: 150)) == nil && hollow.object(at: CGPoint(x: 102, y: 150)) != nil)
}

@Test func eachPanelHasItsOwnBackground() throws {
    var package = ProjectPackage(project: .card())
    package.project.backgrounds = [.front: .color(red), .inside: .blend(Blend(blue, blue))]
    #expect(try pixel(package, 2, 2) == [255, 0, 0])
    #expect(try pixel(package, 2, 2, on: .inside) == [0, 0, 255])
    #expect(try pixel(package, 2, 2, on: .back) == [255, 255, 255])
}

@Test func pictureFillsCoverAndAreSaved() throws {
    // Red with a blue right half, twice as wide as high: on a tall page only its middle is seen.
    let image = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                              isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    for x in 0..<40 { for y in 0..<20 { image.setColor(NSColor(deviceRed: x < 20 ? 1 : 0, green: 0, blue: x < 20 ? 0 : 1, alpha: 1), atX: x, y: y) } }
    var package = ProjectPackage()
    #expect(package.addFill(Data("no picture".utf8), type: "png") == nil)
    package.project.backgrounds[.front] = package.addFill(try #require(image.representation(using: .png, properties: [:])), type: "png")
    let (left, right) = (try pixel(package, 5, 780), try pixel(package, 606, 10))
    #expect(left[0] > 200 && left[2] < 60 && right[2] > 200 && right[0] < 60)
    let reopened = try ProjectPackage(fileWrapper: package.fileWrapper())
    #expect(reopened == package && reopened.media.count == 1)
    package.project = Project(objects: [PageObject(frame: CGRect(x: 0, y: 0, width: 50, height: 50),
                                                   content: .shape(DrawnShape(.star, fill: package.project.backgrounds[.front])))])
    #expect(try ProjectPackage(fileWrapper: package.fileWrapper()).media.count == 1)
    let id = try #require(package.project.objects.first?.id)
    #expect(package.clipping(of: [id])?.media.count == 1)
}

@Test func customShapesAreSavedAsText() throws {
    let steps = ShapeSteps([.move(CGPoint(x: 0, y: 1e-7)), .line(CGPoint(x: 1, y: -0.5)),
                            .curve(CGPoint(x: 0.1, y: 0.2), CGPoint(x: 0.3, y: 0.4), CGPoint(x: 0.5, y: 1)), .close])
    var package = shape(DrawnShape(steps, fill: .blend(Blend(red, blue)), outline: blue))
    package.project.backgrounds[.front] = .color(red)
    #expect(try ProjectPackage(fileWrapper: package.fileWrapper()) == package)
    for text in ["M0", "L1 2 3", "X1 2", "Mnan 0", "M1 x"] {
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ShapeSteps.self, from: Data("\"\(text)\"".utf8)) }
    }
    // One that doesn't start with a move must not stop the app.
    #expect(ShapeSteps([.line(.zero), .close]).path(in: CGRect(x: 0, y: 0, width: 9, height: 9)).isEmpty)
}

@Test(arguments: Project.Kind.allCases) func newShapesFitThePage(_ kind: Project.Kind) {
    for form in DrawnShape.Form.allCases {
        var package = ProjectPackage(project: Project(kind: kind))
        let id = package.addShape(form)
        #expect(package[id].map { CGRect(origin: .zero, size: package.project.size(of: .front)).contains($0.frame) } == true, "\(form)")
    }
}

// MARK: Old projects

private func shorts(_ values: Int...) -> Data { Data(values.flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] }) }
private func color(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Data { shorts(1, 0) + Data([red, red, green, green, blue, blue]) }

/// Two colors, running at an angle counted as the old app does.
private func blend(_ angle: Double) -> Data {
    shorts(2, 0, 3) + Old.long(0, 0) + Old.floats([angle, 100]) + Data(count: 58) + Old.long(2)
        + Data([255, 255, 0, 0, 0, 0]) + Old.floats([0.5, 0.05]) + Data([0, 0, 0, 0, 255, 255]) + Old.floats([0.5, 0.95])
}

private func path(_ steps: Data, _ points: [Double], fill: Data, line: Data, width: Int) -> Old {
    Old(name: "PATH", data: Old.long(5) + steps + Old.long(points.count / 2) + Old.floats(points) + Data(count: 60) + fill + line + Old.long(width, 2, 2))
}

private let rectangle = shorts(0, 2, 3, 1, 4), corners = [0.0, 400, 300, 400, 300, 0, 0, 0]

private func panel(_ objects: [Int], _ background: Data = Data(count: 4), scale: Double = 1) -> Old {
    Old(name: "PANL", data: Data(count: 24) + Old.floats([scale, scale]) + Data(count: 11), children: [
        Old(name: "VWDT", data: Old.long(0, objects.count) + objects.reduce(Data()) { $0 + Old.long($1) }), Old(name: "CBKD", data: background)])
}

@Test func oldShapesKeepTheirLook() throws {
    let none = Data(count: 4)
    let old = try PrintShopImport(Old.file([
        Old.object("Path", CGRect(x: 100, y: 100, width: 200, height: 80), [path(rectangle, corners, fill: color(255, 0, 0), line: color(0, 0, 255), width: 4)]),
        Old.object("Path", CGRect(x: 100, y: 300, width: 200, height: 4), [path(rectangle, corners, fill: color(255, 0, 0), line: none, width: 4)]),
        Old.object("Path", CGRect(x: 100, y: 400, width: 100, height: 100),
                   [path(shorts(0, 2, 2, 1, 4), [0, 0, 500, 0, 500, 500], fill: blend(-.pi / 2), line: none, width: 1)]),
        Old.object("PathLine", CGRect(x: 100, y: 600, width: 200, height: 3), [path(shorts(0, 2, 1, 4), [0, 0, 900, 0], fill: none, line: color(255, 0, 0), width: 3)]),
    ]))
    #expect(old.notes.isEmpty)
    let shapes = old.package.project.objects.compactMap { if case .shape(let shape) = $0.content { shape } else { nil } }
    #expect(shapes.count == 4)
    #expect(shapes[0] == DrawnShape(.rectangle, fill: .color(red), outline: blue, outlineWidth: 4))
    #expect(shapes[2].form == .custom && shapes[2].outline == nil)
    #expect(shapes[3] == DrawnShape(.line, outline: red, outlineWidth: 3))
    let page = old.package
    #expect(try pixel(page, 200, 140) == [255, 0, 0])
    // The thin bar is as thin as it was, though its frame is not.
    #expect(try pixel(page, 200, 301) == [255, 0, 0] && pixel(page, 200, 297) == [255, 255, 255] && pixel(page, 200, 306) == [255, 255, 255])
    // A triangle at the top right, red above and blue below.
    #expect(try pixel(page, 110, 490) == [255, 255, 255])
    let (top, bottom) = (try pixel(page, 190, 402), try pixel(page, 198, 490))
    #expect(top[0] > 220 && bottom[2] > 220)
    #expect(try pixel(page, 200, 601) == [255, 0, 0])
}

@Test func mirroredShapesStayMirrored() throws {
    // A triangle at the top right, turned over from top to bottom.
    let old = try PrintShopImport(Old.file([
        Old.object("Path", CGRect(x: 100, y: 300, width: 100, height: 100), scale: (1, -1),
                   [path(shorts(0, 2, 2, 1, 4), [0, 0, 500, 0, 500, 500], fill: color(255, 0, 0), line: Data(count: 4), width: 1)]),
    ]))
    #expect(try pixel(old.package, 190, 290) == [255, 0, 0] && pixel(old.package, 110, 210) == [255, 255, 255])
}

@Test func groupsBecomeTheirParts() throws {
    let part = Old.object("Path", CGRect(x: 10, y: 20, width: 100, height: 50), [path(rectangle, corners, fill: color(255, 0, 0), line: Data(count: 4), width: 1)])
    let old = try PrintShopImport(Old.file([Old.object("Group", CGRect(x: 100, y: 200, width: 300, height: 300), scale: (2, 2), [part])]))
    #expect(old.package.project.objects.map(\.frame) == [CGRect(x: 120, y: 240, width: 200, height: 100)])
}

@Test func anUnreadableShapeDoesNotStopTheRest() throws {
    let good = path(rectangle, corners, fill: color(255, 0, 0), line: Data(count: 4), width: 1)
    let frame = CGRect(x: 0, y: 0, width: 100, height: 100)
    let old = try PrintShopImport(Old.file([Old.object("Path", frame, [good])] + [good.data.prefix(40), Old.long(5) + shorts(2, 9, 4) + Data(count: 200)].map {
        Old.object("Path", frame, [Old(name: "PATH", data: $0)])
    }))
    #expect(old.package.project.objects.count == 1 && old.notes.count == 1)
    for index in good.data.indices {
        var broken = good
        broken.data[index] = 0x7f
        _ = try PrintShopImport(Old.file([Old.object("Path", frame, [broken])]))
    }
}

@Test func theOldOrderAndBackgroundAreKept() throws {
    func bar(_ red: UInt8, _ blue: UInt8) -> Old {
        Old.object("Path", CGRect(x: 100, y: 100, width: 100, height: 100), [path(rectangle, corners, fill: color(red, 0, blue), line: Data(count: 4), width: 1)])
    }
    let old = try PrintShopImport(Old.file([bar(255, 0), bar(0, 255), panel([1, 0], blend(.pi / 2))]))
    #expect(try pixel(old.package, 150, 150) == [255, 0, 0])
    // A quarter turn is up in the old app: the first color is at the bottom.
    #expect(try pixel(old.package, 5, 785)[0] > 230 && pixel(old.package, 5, 5)[2] > 230)
    #expect(throws: PrintShopImport.Failure.damaged) { try PrintShopImport(Old.file([bar(255, 0), panel([1])])) }
}

@Test(arguments: [("Greeting Card Quarter Fold Tall", Fold.quarter, Project.Orientation.tall), ("Greeting Card Half Fold Wide", .half, .wide),
                  ("Greeting Card Quarter Fold Wide Spread", .quarter, .wide)])
func oldCardsKeepTheirPanels(_ name: String, _ fold: Fold, _ orientation: Project.Orientation) throws {
    let front = Project(kind: .card, orientation: orientation, fold: fold).size(of: .front), isSpread = name.hasSuffix("Spread")
    let inside = Project(kind: .card, orientation: orientation, fold: fold).size(of: .inside)
    // Printed at 0.8 of its size.
    func bar(_ size: CGSize) -> Old {
        Old.object("Path", CGRect(x: 0, y: 0, width: size.width * 0.8, height: size.height * 0.4),
                   [path(rectangle, corners, fill: color(255, 0, 0), line: Data(count: 4), width: 1)])
    }
    let file = Old.file(format: name, sizes: [front, isSpread ? inside : front], [bar(front), bar(isSpread ? inside : front), panel([0], color(0, 0, 255), scale: 0.8),
                                                                                 panel([], scale: 0.8), panel([1], scale: 0.8)])
    let project = try PrintShopImport(file).package.project
    #expect(project.kind == .card && project.fold == fold && project.orientation == orientation)
    #expect(project.backgrounds == [.front: .color(blue)])
    #expect(project.objects.map(\.panel) == [.front, .inside])
    func close(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) + abs(a.minY - b.minY) + abs(a.width - b.width) + abs(a.height - b.height) < 0.5 }
    #expect(close(project.objects[0].frame, CGRect(x: 0, y: 0, width: front.width, height: front.height / 2)))
    let place = isSpread ? CGRect(x: 0, y: 0, width: inside.width, height: inside.height / 2)
        : CGRect(x: orientation == .tall ? front.width : 0, y: orientation == .tall ? 0 : front.height, width: front.width, height: front.height / 2)
    #expect(close(project.objects[1].frame, place), "\(project.objects[1].frame), not \(place)")
}

@Test func oldOpacityCountsInGroupsToo() throws {
    func faint(_ object: Old, _ percent: Int) -> Old {
        var object = object
        object.children.insert(Old(name: "CDOC", data: Data(count: 23) + Old.long(percent, 0)), at: 0)
        return object
    }
    let bar = path(rectangle, corners, fill: color(255, 0, 0), line: Data(count: 4), width: 1), frame = CGRect(x: 0, y: 0, width: 100, height: 100)
    let old = try PrintShopImport(Old.file([
        faint(Old.object("Path", frame, [bar]), 10),
        faint(Old.object("Group", frame, [faint(Old.object("Path", frame, [bar]), 50)]), 50),
        Old.object("Path", frame, [bar]),
    ]))
    #expect(old.package.project.objects.map(\.opacity) == [0.1, 0.25, 1])

    // Or as a fraction, in a record of its own.
    func fraction(_ part: Double) -> Old {
        Old.object("Path", frame, [Old(name: "CDOC", data: Data(count: 23) + Old.long(100, 0), children: [Old(name: "ACAT", data: Old.floats([part]))]), bar])
    }
    let shown = try PrintShopImport(Old.file([fraction(0.25), fraction(0), fraction(1)])).package.project.objects
    #expect(shown.map(\.opacity) == [0.25, 1])
}

@Test(arguments: [1, 0] as [UInt8]) func oneColorDrawingsTakeTheirNewColor(_ canChange: UInt8) throws {
    // A black square, and in its middle a white one.
    let art = drawing(4, [0x0e, 0, 0, 0, 0x02, 1, 0, 0, 0, 0, 100, 0, 100, 0, 0x0e, 255, 255, 255, 0x02, 1, 40, 0, 40, 0, 60, 0, 60, 0])
    let data = Old.long(art.count + 8) + Data([0, canChange]) + Data(count: 8) + art + Data(count: 2)
    var record = data
    record.replaceSubrange((6 + art.count + 8)..., with: color(255, 0, 0))
    let old = try PrintShopImport(Old.file([Old.object("SquareGraphic", CGRect(x: 100, y: 100, width: 100, height: 100),
                                                       [Old(name: PrintShopRecord.art, data: record)])]))
    let edge = try pixel(old.package, 110, 110)
    #expect(edge == (canChange == 1 ? [255, 0, 0] : [0, 0, 0]))
    #expect(try pixel(old.package, 150, 150) == [255, 255, 255])
    for name in [PrintShopRecord.backdrop, PrintShopRecord.plainBackdrop] {
        let behind = try PrintShopImport(Old.file([Old.object("Backdrop", CGRect(x: 0, y: 0, width: 612, height: 792), [Old(name: name, data: record)])]))
        #expect(behind.package.project.objects.count == 1)
    }
}

/// Red on the left and blue on the right, 40 by 20.
private func twoColors() throws -> Data {
    let context = try #require(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
    context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
    context.fill(CGRect(x: 20, y: 0, width: 20, height: 20))
    return try #require(NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 1]))
}

private func isNear(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) < 30 } }

@Test func namedPhotosComeFromTheArtCDCutOutAndMirrored() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder.appending(path: "Photos/Animals"), withIntermediateDirectories: true)
    try twoColors().write(to: folder.appending(path: "Photos/Animals/CAT.JPG"))
    let name = Data("Animals\\cat.jpg".utf8) + [0]
    let parts = [Old(name: PrintShopRecord.photo, data: Data(count: 2) + Old.long(100) + Old.floats([0, 0, 1, 1]) + Old.long(0)),
                 Old(name: PrintShopRecord.photoPath, data: Old.long(name.count) + name)]
    // Upward from the bottom left corner: the half of it above the line from the top right to the bottom left.
    var triangle = Old.long(4) + Data([0, 0, 2, 0, 2, 0, 1, 0, 4, 0])
    triangle += Old.long(3) + Old.floats([0, 20, 40, 20, 0, 0])
    triangle += Old.long(40, 20) + Data(count: 41)
    let outline = Old(name: PrintShopRecord.photoOutline, data: triangle)
    let file = Old.file([Old.object("PSD Photo", CGRect(x: 100, y: 100, width: 200, height: 100), parts),
                         Old.object("PSD Photo", CGRect(x: 100, y: 300, width: 200, height: 100), parts + [outline]),
                         Old.object("PSD Photo", CGRect(x: 300, y: 500, width: 200, height: 100), scale: (-1, 1), parts)])
    let package = try PrintShopImport(file, photos: PhotoFolder(in: folder)).package
    let (red, blue) = ([255, 0, 0], [0, 0, 255])
    #expect(try isNear(pixel(package, 120, 190), red))
    #expect(try isNear(pixel(package, 280, 190), blue))
    #expect(try isNear(pixel(package, 120, 310), red))
    #expect(try isNear(pixel(package, 250, 310), blue))
    #expect(try pixel(package, 280, 390) == [255, 255, 255])
    #expect(try isNear(pixel(package, 120, 550), blue))
    #expect(try isNear(pixel(package, 280, 550), red))

    let without = try PrintShopImport(file)
    #expect(without.package.project.objects.isEmpty && without.notes.joined().contains("art CD"))
}

@Test func picturesKeepTheHolesOfTheirOutline() throws {
    // A square with a smaller one in it, which goes around the same way.
    func square(_ a: Double, _ b: Double) -> [ShapeSteps.Step] {
        [.move(CGPoint(x: a, y: a)), .line(CGPoint(x: b, y: a)), .line(CGPoint(x: b, y: b)), .line(CGPoint(x: a, y: b)), .close]
    }
    var package = ProjectPackage()
    let added = package.addFill(try twoColors(), type: "jpg"), fill = try #require(added)
    package.project.objects = [PageObject(frame: CGRect(x: 100, y: 100, width: 200, height: 100), content: .shape(DrawnShape(ShapeSteps(square(0, 1) + square(0.25, 0.75)), fill: fill)))]
    #expect(isNear(try pixel(package, 110, 150), [255, 0, 0]))
    #expect(try pixel(package, 200, 150) == [255, 255, 255])
}

@Test func oldGroupsStayGroups() throws {
    let bar = path(rectangle, corners, fill: color(255, 0, 0), line: Data(count: 4), width: 1), frame = CGRect(x: 0, y: 0, width: 100, height: 100)
    let part = Old.object("Path", frame, [bar])
    let objects = try PrintShopImport(Old.file([Old.object("Group", frame, [part, Old.object("Group", frame, [part, part])]), part])).package.project.objects
    #expect(objects.count == 4 && Set(objects[..<3].map(\.group)).count == 1 && objects[0].group != nil && objects[3].group == nil)
}
