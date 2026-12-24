import CoreGraphics
import Foundation

/// A border or line of the old app, from its collections (`.brc`, `.lnc`) or a project: up to 11 small drawings. Little-endian. Four masks tell
/// which drawings there are, the same again or nearly, which are turned over on the opposite side, and which are stretched, not repeated. Then the
/// size of each (4 bytes), 12 more bytes, and the drawings in order.
struct PrintShopBorder {
    /// In a collection the masks are at 28, in a project at 6.
    static let inCollection = 28, inProject = 6
    /// The parts of a border in the old order. A line's are its left end, right end and middle.
    static let parts: [Border.Part] = [.corner, .endTop, .middleTop, .top, .endSide, .middleSide, .side, .top, .nextTop, .side, .nextSide]
    /// The old app's corners, at its size for a whole page.
    static let usualSize = 54.0

    let pieces: [Int: PrintShopArt]
    private let mirrored: Int
    private let stretched: Int

    init(_ data: Bytes, at start: Int) throws {
        let mask = try data.short(start)
        (mirrored, stretched) = (try data.short(start + 4), try data.short(start + 6))
        var pieces: [Int: PrintShopArt] = [:], at = start + 64
        for piece in 0..<11 where mask >> piece & 1 == 1 {
            let width = try data.short(start + 8 + piece * 4), height = try data.short(start + 10 + piece * 4)
            // Where a drawing ends isn't written. The next begins with its method, a 1 and its size, and ends its head with zeros.
            func begins() throws -> Bool {
                let head = try data.slice(at, 16)
                return try head.bytes[0] <= 8 && head.bytes[1] == 1 && head.short(2) == width && head.short(4) == height
                    && head.bytes[10...].allSatisfy { $0 == 0 }
            }
            while try !begins() { at += 1 }
            pieces[piece] = try PrintShopArt(data.slice(at, data.count - at))
            at += 16
        }
        guard pieces[0] != nil else { throw PrintShopRecord.Failure.damaged("a border without corners") }
        self.pieces = pieces
    }

    /// Ready for a page, with each drawing as a PDF file.
    func decoration(isLine: Bool, thickness: Double = Border.pageThickness) -> Decoration {
        var holder = ProjectPackage(), found: [Int: TrimPiece] = [:]
        for (number, art) in pieces {
            let name = holder.addMedia(art.pdf(scale: Self.usualSize / max(art.size.height, 1)), type: "pdf")
            found[number] = TrimPiece(media: name, isMirrored: mirrored >> number & 1 == 1, isStretched: stretched >> number & 1 == 1)
        }
        let corner = found[0] ?? TrimPiece(media: "")
        if isLine {
            return Decoration(content: .line(TrimLine(left: corner, right: found[1], middle: found[2] ?? corner)), media: holder.media)
        }
        let parts = Dictionary(found.map { (Self.parts[$0.key], $0.value) }) { first, _ in first }
        return Decoration(content: .border(Border(pieces: parts, thickness: thickness)), media: holder.media)
    }
}
