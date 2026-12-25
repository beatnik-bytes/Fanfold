import AppKit
import Testing
@testable import FanfoldKit

/// An old border from its masks on: each piece is a rectangle in the top left part of its square, `number` × 10 red.
func oldPieces(count: Int, mask: Int, mirrored: Int, stretched: Int = 0, size: (Int, Int)) -> Data {
    let short = { (value: Int) in Data([UInt8(value & 255), UInt8(value >> 8)]) }
    let present = (0..<11).filter { mask >> $0 & 1 == 1 }
    var data = short(mask) + short(mask) + short(mirrored) + short(stretched)
    for piece in 0..<11 { data += present.contains(piece) ? short(size.0) + short(size.1) : Data(count: 4) }
    data += Data(count: 12)
    for piece in present {
        data += Data([0, 1]) + short(size.0) + short(size.1) + short(2) + Data(count: 8)
        data += Data([0x0e, UInt8(piece * 10), 0, 0, 0x02, 1, 0, 0]) + short(size.1) + short(size.0 / 2) + short(size.1 / 2)
        data += Data(count: piece % 3) // Between the pieces are zeros, or none.
    }
    return data
}

private func piece(_ name: String, mirrored: Bool = true, stretched: Bool = false) -> TrimPiece {
    TrimPiece(media: name, isMirrored: mirrored, isStretched: stretched)
}

private func border(_ parts: Border.Part..., stretched: Border.Part? = nil, thickness: Double = 0.1) -> Border {
    Border(pieces: Dictionary(uniqueKeysWithValues: parts.map { ($0, piece($0.rawValue, stretched: $0 == stretched)) }), thickness: thickness)
}

/// The pieces along the top or the left side, without the corners.
private func names(_ border: Border, _ size: CGSize, side: Bool = false) -> [String] {
    let cells = border.cells(in: CGRect(origin: .zero, size: size)).filter { $0.piece.media != "corner" }
    return cells.filter { side ? $0.frame.minX == 0 : $0.frame.minY == 0 }.sorted { side ? $0.frame.minY < $1.frame.minY : $0.frame.minX < $1.frame.minX }
        .map(\.piece.media)
}

/// Measured in the PDF files of two old projects.
@Test func aBorderHasAsManyPiecesAsInTheOldApp() throws {
    func check(_ size: CGSize, _ thickness: Double, _ corner: Double, across: (Int, Double), down: (Int, Double)) {
        let cells = border(.corner, .top, .side, thickness: thickness).cells(in: CGRect(origin: .zero, size: size))
        #expect(cells.filter { $0.piece.media == "corner" }.allSatisfy { abs($0.frame.width - corner) < 0.1 && $0.frame.width == $0.frame.height })
        let top = cells.filter { $0.piece.media == "top" }, side = cells.filter { $0.piece.media == "side" }
        #expect(top.count == across.0 * 2 && side.count == down.0 * 2)
        #expect(top.allSatisfy { abs($0.frame.width - across.1) < 0.1 } && side.allSatisfy { abs($0.frame.height - down.1) < 0.1 })
    }
    check(CGSize(width: 2376, height: 594), Border.pageThickness, 54, across: (42, 54), down: (10, 48.6))
    check(CGSize(width: 604.69, height: 356.95), Border.smallThickness, 27.46, across: (20, 27.5), down: (12, 25.17))
}

@Test func piecesTakeTurnsOrGoInTheMiddleOrAtTheEnds() {
    let size = CGSize(width: 100, height: 100)
    #expect(names(border(.corner, .top, .side), size) == Array(repeating: "top", count: 8))
    // Alike from both ends, so an odd number.
    let turns = border(.corner, .top, .nextTop, .side, .nextSide)
    #expect(names(turns, size).count == 9 && names(turns, size).first == "top" && names(turns, size).last == "top")
    #expect(names(turns, size, side: true)[..<3] == ["side", "nextSide", "side"])
    let middle = names(border(.corner, .top, .middleTop, .side, .middleSide), size)
    #expect(middle.count % 2 == 1 && middle.filter { $0 == "middleTop" }.count == 1 && middle[middle.count / 2] == "middleTop")
    let ends = names(border(.corner, .top, .endTop, .side, .endSide), size, side: true)
    #expect(ends == ["endSide"] + Array(repeating: "side", count: 6) + ["endSide"])
    #expect(names(border(.corner, .top, .endTop, .side, stretched: .top), size) == ["endTop", "top", "endTop"])
    #expect(names(border(.corner, .top, .middleTop, .side, stretched: .top), size) == ["top", "middleTop", "top"])
    // One drawing all around.
    #expect(border(.corner).cells(in: CGRect(origin: .zero, size: size)).count == 4 + 8 * 4)
}

@Test func onlyTheFarEndIsTurnedAlongASide() {
    let cells = border(.corner, .top, .endTop, .side, .endSide).cells(in: CGRect(x: 0, y: 0, width: 100, height: 100))
    let top = cells.filter { $0.frame.minY == 0 && $0.frame.minX > 5 && $0.frame.maxX < 95 }.sorted { $0.frame.minX < $1.frame.minX }
    let side = cells.filter { $0.frame.minX == 0 && $0.frame.minY > 5 && $0.frame.maxY < 95 }.sorted { $0.frame.minY < $1.frame.minY }
    #expect(top.map(\.isFlippedAcross) == Array(repeating: false, count: 7) + [true] && top.allSatisfy { !$0.isFlippedDown })
    #expect(side.map(\.isFlippedDown) == Array(repeating: false, count: 7) + [true] && side.allSatisfy { !$0.isFlippedAcross })
}

@Test func piecesMeetAndNeverLeaveTheFrame() {
    let parts: [[Border.Part]] = [[.corner, .top, .side], [.corner, .top, .nextTop, .side, .nextSide], [.corner, .top, .endTop, .middleTop, .side]]
    for size in [CGSize(width: 12, height: 12), CGSize(width: 300, height: 14), CGSize(width: 90, height: 700)] {
        for parts in parts {
            for thickness in [0.0, 0.1, 5] {
                let frame = CGRect(origin: CGPoint(x: 7, y: 9), size: size)
                let border = Border(pieces: Dictionary(uniqueKeysWithValues: parts.map { ($0, piece($0.rawValue)) }), thickness: thickness)
                let cells = border.cells(in: frame), inside = border.inside(frame)
                #expect(cells.allSatisfy { frame.insetBy(dx: -0.001, dy: -0.001).contains($0.frame) })
                let area = cells.reduce(0) { $0 + $1.frame.width * $1.frame.height }
                #expect(abs(area - (frame.width * frame.height - inside.width * inside.height)) < 0.01)
            }
        }
    }
}

/// Black but for a red dot in the top left corner of each piece.
private func dotted(_ content: (String) -> PageObject.Content, frame: CGRect, scale: Double = 1) throws -> NSBitmapImageRep {
    let art = try PrintShopArt(Bytes(Array(drawing(3, [0x02, 1, 0, 0, 100, 0, 100, 0, 0, 0, 0x0e, 255, 0, 0, 0x02, 1, 0, 0, 100, 0, 20, 0, 80, 0]))))
    var package = ProjectPackage()
    let name = package.addMedia(art.pdf(scale: 0.2), type: "pdf")
    package.project.objects = [PageObject(frame: frame, content: content(name))]
    return NSBitmapImageRep(cgImage: try #require(PageRenderer(package).image(scale: scale)))
}

private func isRed(_ image: NSBitmapImageRep, _ x: Int, _ y: Int) -> Bool { (image.colorAt(x: x, y: y)?.redComponent ?? 0) > 0.5 }

@Test func theBottomAndTheRightAreTurnedOver() throws {
    let frame = CGRect(x: 100, y: 100, width: 400, height: 400)
    for isMirrored in [true, false] {
        let image = try dotted({ .border(Border(pieces: [.corner: piece($0, mirrored: isMirrored)], thickness: 0.1)) }, frame: frame)
        // The dots are 8 points wide, in cells of 40.
        #expect(isRed(image, 104, 104))
        #expect(isRed(image, 496, 104) == isMirrored && isRed(image, 464, 104) != isMirrored)
        #expect(isRed(image, 104, 496) == isMirrored && isRed(image, 104, 464) != isMirrored)
        #expect(isRed(image, 144, 496) == isMirrored && isRed(image, 496, 144) == isMirrored)
    }
}

@Test func noLightShowsBetweenPieces() throws {
    for scale in [0.37, 1, 1.7] {
        let image = try dotted({ .border(Border(pieces: [.corner: piece($0)], thickness: 0.07)) }, frame: CGRect(x: 50, y: 50, width: 500, height: 600), scale: scale)
        let y = Int((50 + 17) * scale)
        for x in Int(54 * scale)..<Int(546 * scale) { #expect((image.colorAt(x: x, y: y)?.greenComponent ?? 1) < 0.1, "\(x) at \(scale)") }
    }
}

@Test func aLineHasItsEnds() {
    let frame = CGRect(x: 10, y: 10, width: 200, height: 20)
    let both = TrimLine(left: piece("left"), right: piece("right"), middle: piece("middle")).cells(in: frame)
    #expect(both.map(\.piece.media) == ["left"] + Array(repeating: "middle", count: 6) + ["right"])
    #expect(both.map(\.frame.width) == [40] + Array(repeating: 20, count: 6) + [40] && both.allSatisfy { !$0.isFlippedAcross })
    #expect(both.last?.frame.maxX == 210)
    #expect(TrimLine(left: piece("left"), middle: piece("middle")).cells(in: frame).last?.isFlippedAcross == true)
    #expect(TrimLine(left: piece("left", mirrored: false), middle: piece("middle")).cells(in: frame).last?.isFlippedAcross == false)
    // Too short for more than its ends.
    #expect(TrimLine(left: piece("left"), middle: piece("middle")).cells(in: CGRect(x: 0, y: 0, width: 30, height: 20)).map(\.frame.width) == [15, 15])
}

@Test func anOldBorderIsRead() throws {
    for (start, mask) in [(28, 0x49), (6, 0x781), (6, 0x5b)] {
        let data = Bytes(Array(Data(count: start) + oldPieces(count: 11, mask: mask, mirrored: 0x41, stretched: 0x48, size: (95, 94))))
        let old = try PrintShopBorder(data, at: start)
        #expect(old.pieces.keys.sorted() == (0..<11).filter { mask >> $0 & 1 == 1 })
        for (number, art) in old.pieces {
            guard art.shapes.count == 1, case .color(let color) = art.shapes[0].fill else { Issue.record("piece \(number)"); continue }
            #expect(color == RGBA(red: UInt8(number * 10), green: 0, blue: 0))
        }
        guard case .border(let border) = old.decoration(isLine: false).content else { Issue.record("no border"); continue }
        #expect(border.pieces.count == old.pieces.count && border.pieces[.corner]?.isMirrored == true && border.pieces[.top]?.isMirrored == false)
        #expect(border.pieces[.top]?.isStretched == (mask & 8 != 0))
    }
    let whole = Array(oldPieces(count: 11, mask: 0x49, mirrored: 0, size: (95, 95)))
    for length in stride(from: 0, to: whole.count - 4, by: 7) {
        #expect(throws: (any Error).self) { try PrintShopBorder(Bytes(Array(whole[..<length])), at: 0) }
    }
}

@Test func aBorderIsAddedChangedAndSaved() throws {
    let old = try PrintShopBorder(Bytes(Array(oldPieces(count: 11, mask: 0x49, mirrored: 0x49, size: (95, 95)))), at: 0)
    let other = try PrintShopBorder(Bytes(Array(oldPieces(count: 11, mask: 0x1, mirrored: 0, size: (90, 95)))), at: 0)
    var package = ProjectPackage()
    let text = package.addText(at: CGPoint(x: 300, y: 300)), id = package.add(old.decoration(isLine: false))
    #expect(package[id]?.frame == CGRect(x: 18, y: 18, width: 576, height: 756))
    // What it goes around can still be clicked.
    #expect(package.object(at: CGPoint(x: 300, y: 300))?.id == text && package.object(at: CGPoint(x: 40, y: 300))?.id == id)

    guard case .border(var border) = package[id]?.content else { throw CancellationError() }
    border.thickness = 0.2
    package[id]?.content = .border(border)
    #expect(package.add(other.decoration(isLine: false), replacing: id) == id)
    guard case .border(let changed) = package[id]?.content else { throw CancellationError() }
    #expect(changed.thickness == 0.2 && changed.pieces.count == 1 && package.project.objects.count == 2)
    // A line doesn't take the place of a border.
    #expect(package.add(old.decoration(isLine: true), replacing: id) != id)

    let saved = try ProjectPackage(fileWrapper: package.fileWrapper())
    #expect(saved.project == package.project)
    // The first border's drawings are used by the line only where it needs them.
    #expect(saved.media.keys.sorted() == Set(package.project.objects.flatMap(\.content.media)).sorted() && saved.media.count < package.media.count)
    let clipping = try #require(package.clipping(of: [id]))
    #expect(clipping.media.count == 1)

    package.project.setSheet(orientation: .wide)
    let frame = try #require(package[id]?.frame)
    #expect(frame.width > 700 && frame.maxX < 792 && frame.maxY < 612)
}
