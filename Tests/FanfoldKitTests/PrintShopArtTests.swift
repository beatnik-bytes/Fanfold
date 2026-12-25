import AppKit
import Testing
@testable import FanfoldKit

private func art(_ count: UInt8, _ commands: [UInt8]) throws -> PrintShopArt { try PrintShopArt(Bytes(Array(drawing(count, commands)))) }

private func points(_ path: CGPath) -> [CGPoint] {
    var points: [CGPoint] = []
    path.applyWithBlock { element in
        let count = [.moveToPoint: 1, .addLineToPoint: 1, .addCurveToPoint: 3][element.pointee.type] ?? 0
        points += (0..<count).map { element.pointee.points[$0] }
    }
    return points
}

@Test func stepsAreSubtractedInAllThreePackings() throws {
    let corners = [CGPoint(x: 50, y: 60), CGPoint(x: 47, y: 64), CGPoint(x: 67, y: 64)]
    let half = try art(1, [0x08, 9, 3, 0, 0xf0, 50, 0, 60, 0, 0xa3, 0xff, 0xec, 0])
    let whole = try art(1, [0x08, 1, 3, 0, 0x80, 50, 0, 60, 0, 3, 0xfc, 0xec, 0])
    let places = try art(1, [0x08, 5, 3, 0, 50, 0, 60, 0, 47, 0, 64, 0, 67, 0, 64, 0])
    for art in [half, whole, places] { #expect(art.shapes.map { points($0.path) } == [corners]) }
}

@Test func shapesStartFromTheEndOfTheOneBefore() throws {
    let art = try art(3, [0x02, 1, 10, 0, 90, 0, 30, 0, 70, 0, 0x01, 0, 2, 0, 0xff, 0, 0, 5, 0x10, 0])
    #expect(art.shapes.count == 2)
    #expect(points(art.shapes[1].path) == [CGPoint(x: 31, y: 70), CGPoint(x: 31, y: 65)])
    #expect(art.shapes[1].fill == nil && art.shapes[1].stroke == .black)
}

@Test func pathsHaveLinesCurvesAndHoles() throws {
    let square: [UInt8] = [0x80, 10, 0, 10, 0, 0xb0, 0, 0, 0xb0, 80, 0]
    let hole: [UInt8] = [0x80, 40, 0, 40, 0, 0xf0, 0, 0, 0xf0, 16, 0]
    let letters: [UInt8] = [0x4d, 0x4c, 3, 0x43, 0x4d, 0x4c, 3, 0x43, 0]
    let art = try art(4, [0x0e, 255, 0, 0, 0x0f, 0, 0, 255, 0x0b, 3, 9, 0, 8, 0] + letters + square + hole
        + [0x0b, 2, 4, 0, 4, 0, 0x4d, 0x42, 1, 0] + [0x80, 0, 0, 0, 0, 0xfb, 0, 0xfb, 0, 0xfb, 0])
    #expect(art.shapes.count == 2 && art.shapes[0].stroke == RGBA(red: 0, green: 0, blue: 255))
    #expect(points(art.shapes[1].path) == [0, 5, 10, 15].map { CGPoint(x: $0, y: 0) })
    let image = try #require(NSImage(data: art.pdf())?.tiffRepresentation)
    let page = try #require(NSBitmapImageRep(data: image))
    func alpha(_ x: Int, _ y: Int) -> Double { Double(page.colorAt(x: x * page.pixelsWide / 100, y: y * page.pixelsHigh / 100)?.alphaComponent ?? -1) }
    #expect(alpha(20, 50) == 1 && alpha(48, 52) == 0 && alpha(97, 50) == 0)
}

@Test func linesKeepTheirThicknessOnPaper() throws {
    // 200 is 200/1200 of an inch, 12 points, whatever the size: at half size it takes 24 of the drawing's units.
    let art = try art(3, [0x0c, 200, 0x01, 4, 2, 0, 0, 0, 50, 0, 100, 0, 50, 0, 0x0c, 10])
    #expect(art.shapes.map(\.lineWidth) == [12])
    for (scale, reach) in [(1.0, 6), (0.5, 12)] {
        let image = try #require(NSImage(data: art.pdf(scale: scale))?.tiffRepresentation)
        let page = try #require(NSBitmapImageRep(data: image))
        func isMarked(_ y: Int) -> Bool { (page.colorAt(x: page.pixelsWide / 2, y: y * page.pixelsHigh / 100)?.alphaComponent ?? 0) > 0.5 }
        #expect(isMarked(50 - reach + 2) && !isMarked(50 - reach - 2))
    }
}

@Test func compressedDrawingsUnpack() throws {
    // Method 4: 12 bits of place, starting at 4096 - 18. The pair repeats the four bytes before it, overlapping itself: 12 more.
    let place = 4078 + 1
    let pair = 9 << 12 | place
    let packed: [UInt8] = [0b1011_1111, 7, 1, 2, 3, 4, 5, UInt8(pair >> 8), UInt8(pair & 255), 9]
    let header: [UInt8] = [4, 1, 100, 0, 100, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0, UInt8(packed.count), 0, 0, 0, 19, 0, 0, 0]
    let result = try PrintShopArt.unpack(Bytes(header + packed))
    #expect(result.bytes == [7, 1, 2, 3, 4, 5, 1, 2, 3, 4, 5, 1, 2, 3, 4, 5, 1, 2, 9])
    // The last pair may run over the end.
    var short = header
    short[20] = 10
    #expect(try PrintShopArt.unpack(Bytes(short + packed)).bytes == [7, 1, 2, 3, 4, 5, 1, 2, 3, 4])
    #expect(throws: PrintShopRecord.Failure.self) { try PrintShopArt.unpack(Bytes(header + packed.dropLast())) }
    // Backdrops have two bytes more before it.
    var backdrop = header
    backdrop[12] = 2
    #expect(try PrintShopArt.unpack(Bytes(backdrop + [9, 9] + packed)).bytes == result.bytes)
}

@Test func gradientsRunAlongTheirLine() throws {
    func floats(_ values: [Float]) -> [UInt8] { values.flatMap { withUnsafeBytes(of: $0.bitPattern.littleEndian) { Array($0) } } }
    let ramp: [UInt8] = [0x12, 1, 0, 0, 0, 2, 0, 0, 0, 255, 0, 50, 100, 255, 0, 0, 0, 50, 0]
    // From (5, 0), 50 long, twice as large on the page: red at 10, blue at 110.
    let placed: [UInt8] = [0x13, 1, 0] + [UInt8](repeating: 0, count: 12) + [1, 0, 5, 0, 0, 0, 0, 0, 50, 0]
        + floats([2, 0, 0, 2, 0, 0])
    let art = try art(4, ramp + placed + [0x11, 0, 0, 0, 0x02, 0x10, 0, 0, 100, 0, 100, 0, 0, 0])
    guard case .gradient(let gradient)? = art.shapes.first?.fill else { throw CancellationError() }
    #expect(gradient.start.applying(gradient.transform) == CGPoint(x: 10, y: 0) && gradient.end.applying(gradient.transform) == CGPoint(x: 110, y: 0))
    #expect(gradient.stops.map(\.color) == [RGBA(red: 255, green: 0, blue: 0), RGBA(red: 0, green: 0, blue: 255)])
}

@Test func damagedDrawingsAreRefused() {
    for commands: [UInt8] in [[0x77], [0x0e, 1], [0x08, 1, 255, 255, 1], [0x0b, 1, 2, 0, 0, 0, 0x4c, 9], [0x13, 1, 0, 0, 0]] {
        #expect(throws: PrintShopRecord.Failure.self) { try art(1, commands) }
    }
}

/// The old app isn't in the repository.
private let collections = URL(filePath: #filePath).deletingLastPathComponent()
    .appending(path: "../../research/original/app/F00170F8/Contents/Resources/Collections").standardizedFileURL

@Test(.enabled(if: FileManager.default.fileExists(atPath: collections.path))) func theOldCollectionsOpen() throws {
    let library = try ArtLibrary(collections)
    #expect(library.items.filter { !$0.isTrim }.count == 17174)
    #expect(library.search("", kind: .borders).count == 246 && library.search("", kind: .lines).count == 151)
    for item in library.items where item.isTrim { #expect(throws: Never.self, "\(item.id)") { try library.decoration(item) } }
    for (index, item) in library.items.enumerated() where index % 60 == 0 { #expect(library.thumbnail(item, pixels: 16) != nil, "\(item.id)") }
}
