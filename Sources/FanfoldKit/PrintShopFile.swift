import CoreGraphics
import Foundation

/// Reads the container of The Print Shop 2 for Mac (.psf). A record is a 56-byte big-endian header, a payload with its child records
/// and its own data, and then a directory of the children: 32 bytes each, with name, offset and length. What the records hold is
/// little-endian. Worked out from samples with the scripts in `research/`; every read is checked, as files may be damaged.
struct PrintShopRecord {
    enum Failure: Error { case notPrintShop, damaged(String) }

    let name: String
    let data: Bytes
    /// Where the data starts in the file.
    let start: Int
    let children: [PrintShopRecord]

    static let photo = "\u{03}\u{16}\u{00}\u{01}"
    /// The path of a photo on the art CD, and the outline a photo is cut out along.
    static let photoPath = "\u{03}\u{16}\u{00}\u{03}"
    static let photoOutline = "\u{03}\u{16}\u{00}\u{04}"
    static let art = "\u{02}\u{16}\u{00}\u{01}"
    /// A drawing behind the whole page, stored like the others.
    static let backdrop = "\u{02}\u{16}\u{00}\u{08}"
    /// The same, if it can be given another color.
    static let plainBackdrop = "\u{02}\u{16}\u{00}\u{09}"
    static let line = "\u{02}\u{16}\u{00}\u{05}"
    static let border = "\u{02}\u{16}\u{00}\u{06}"

    init(file: Data) throws {
        guard file.starts(with: Self.magic) else { throw Failure.notPrintShop }
        try self.init(Bytes(Array(file)), at: 0, name: "", depth: 0)
    }

    private static let magic: [UInt8] = [0, 0, 0xa6, 0x79, 0x4d, 0x4d, 0x4d, 0x4d]

    private init(_ file: Bytes, at start: Int, name: String, depth: Int) throws {
        guard depth < 20 else { throw Failure.damaged("records nested too deep") }
        guard try file.slice(start, 8).bytes == Self.magic else { throw Failure.damaged("no record at \(start)") }
        let count = try file.big(start + 24), size = try file.big(start + 28), offset = try file.big(start + 36)
        let length = try file.big(start + 40)
        let payload = start + 56
        self.start = payload + (offset == 0xffff_ffff ? 0 : offset)
        data = offset == 0xffff_ffff ? Bytes([]) : try file.slice(payload + offset, length)
        self.name = name
        children = try (0..<count).map { index in
            let entry = payload + size + index * 32
            let place = try file.big(entry + 12)
            let name = String(try file.slice(entry, 4).bytes.map { Character(UnicodeScalar($0)) })
            return try PrintShopRecord(file, at: payload + place, name: name, depth: depth + 1)
        }
    }

    subscript(name: String) -> PrintShopRecord? { children.first { $0.name == name } }

    /// The ready-made projects are packed: the size, the packed size, and a whole file in zlib's format.
    func unpacked() throws -> PrintShopRecord {
        let size = try data.long(0), packed = try data.slice(8, data.long(4)).bytes
        // No more than 1032 times smaller is possible; a two-byte head comes before what Apple's reader wants.
        guard size <= packed.count * 1032, packed.count > 6,
              let file = try? (Data(packed[2...]) as NSData).decompressed(using: .zlib), file.length == size else {
            throw Failure.damaged("packed project")
        }
        return try PrintShopRecord(file: file as Data)
    }

    func child(_ name: String) throws -> PrintShopRecord {
        guard let child = self[name] else { throw Failure.damaged("no \(name) in \(self.name)") }
        return child
    }
}

/// Bytes read with bounds checks.
struct Bytes {
    let bytes: [UInt8]

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    var count: Int { bytes.count }

    func slice(_ offset: Int, _ length: Int) throws -> Bytes {
        guard offset >= 0, length >= 0, length <= bytes.count, offset <= bytes.count - length else {
            throw PrintShopRecord.Failure.damaged("\(length) bytes at \(offset) of \(bytes.count)")
        }
        return Bytes(Array(bytes[offset..<(offset + length)]))
    }

    private func number(_ offset: Int, _ size: Int) throws -> [Int] {
        guard offset >= 0, offset <= bytes.count - size else {
            throw PrintShopRecord.Failure.damaged("read at \(offset) of \(bytes.count)")
        }
        return (0..<size).map { Int(bytes[offset + $0]) }
    }

    func big(_ offset: Int) throws -> Int { try number(offset, 4).reduce(0) { $0 << 8 | $1 } }
    func long(_ offset: Int) throws -> Int { try number(offset, 4).reversed().reduce(0) { $0 << 8 | $1 } }
    func short(_ offset: Int) throws -> Int { try number(offset, 2).reversed().reduce(0) { $0 << 8 | $1 } }

    func float(_ offset: Int) throws -> Double {
        let value = Double(Float(bitPattern: UInt32(try long(offset))))
        guard value.isFinite, abs(value) < 1e7 else { throw PrintShopRecord.Failure.damaged("not a number at \(offset)") }
        return value
    }

    /// Up to a zero byte.
    func string(_ offset: Int, _ length: Int) throws -> String {
        let text = try slice(offset, length).bytes.prefix { $0 != 0 }
        return String(bytes: text, encoding: .macOSRoman) ?? ""
    }

    /// Red, green and blue in 16 bits each.
    func color(_ offset: Int) throws -> RGBA {
        RGBA(red: UInt8(try short(offset) >> 8), green: UInt8(try short(offset + 2) >> 8), blue: UInt8(try short(offset + 4) >> 8))
    }
}

/// Where an object is: its size, and the transform that puts it on the page.
struct PrintShopPlace {
    var size: CGSize
    var transform: CGAffineTransform
    /// The outline's thickness in points; 0 for none.
    var outline: Double

    /// Lengths are stored in twentieths of a point.
    static let twip = 1.0 / 20

    init(_ object: PrintShopRecord) throws {
        let view = try object.child("VIEW").data
        let n = try (0..<8).map { try view.float($0 * 4) }
        size = CGSize(width: n[0] * Self.twip, height: n[1] * Self.twip)
        transform = CGAffineTransform(a: n[2], b: n[3], c: n[4], d: n[5], tx: n[6] * Self.twip, ty: n[7] * Self.twip)
        outline = min(Double(try view.long(32)), 24)
    }

    /// Makes it at least this wide and high, about its middle.
    mutating func grow(_ least: Double) {
        let new = CGSize(width: max(size.width, across > 0 ? least / across : 0), height: max(size.height, down > 0 ? least / down : 0))
        transform = CGAffineTransform(translationX: (size.width - new.width) / 2, y: (size.height - new.height) / 2).concatenating(transform)
        size = new
    }

    var across: Double { hypot(transform.a, transform.b) }
    var down: Double { hypot(transform.c, transform.d) }
    var rotation: Double { atan2(transform.b, transform.a) * 180 / .pi }
    var bounds: CGRect { CGRect(origin: .zero, size: size).applying(transform) }
    /// Mirrored; `rotation` then takes it for upside down and turned.
    var isMirrored: Bool { transform.a * transform.d < transform.b * transform.c }

    /// The place as a frame before rotation. (A slant, which one project's photos have a trace of, is lost.)
    var frame: CGRect {
        CGRect(center: CGPoint(x: size.width / 2, y: size.height / 2).applying(transform),
               size: CGSize(width: size.width * across, height: size.height * down))
    }
}

/// An entry of a table of fonts.
struct PrintShopFont {
    var family: String
    var size: Double
    var bold: Bool
    var italic: Bool
    var color: RGBA

    static func table(_ data: Bytes) throws -> [PrintShopFont] {
        try (0..<(try data.long(0))).map { index in
            let start = 4 + index * 282
            let traits = try data.long(start)
            return PrintShopFont(family: try data.string(start + 16, 256), size: Double(try data.long(start + 4)) / 20,
                                 bold: traits & 1 != 0, italic: traits & 2 != 0, color: try data.color(start + 276))
        }
    }
}

/// The text of a text box: styles, each based on another, and paragraphs that use them.
struct PrintShopStory {
    struct Paragraph {
        var text: String
        var tags: [String: Int]
        var isCentered: Bool
    }

    var paragraphs: [Paragraph] = []

    init(_ data: Bytes) throws {
        guard try data.long(0) == 0xbaca_acab else { throw PrintShopRecord.Failure.damaged("unknown text") }
        var styles: [Int: (base: Int, tags: [String: Int])] = [:]
        var at = 24
        while try data.long(at + 4) == 0x1000 {
            let (base, id, count) = (try data.long(at), try data.long(at + 8), try data.long(at + 16))
            at += 20
            var tags: [String: Int] = [:]
            for _ in 0..<count {
                tags[String(try data.slice(at, 4).bytes.reversed().map { Character(UnicodeScalar($0)) })] = try data.long(at + 8)
                at += 12
            }
            styles[id] = (base, tags)
        }
        func tags(_ id: Int, _ depth: Int = 0) -> [String: Int] {
            guard depth < 20, let style = styles[id] else { return [:] }
            return tags(style.base, depth + 1).merging(style.tags) { _, own in own }
        }
        let mark = Array("scContUnit\0".utf8)
        while let found = data.bytes[at...].firstRange(of: mark) {
            at = found.lowerBound + 32 + 20
            let count = try data.long(at)
            let characters = try data.slice(at + 4, count * 4)
            at += 4 + count * 4
            // One UTF-16 unit in each four bytes, ending with a zero.
            let units = try (0..<count).map { UInt16(try characters.short($0 * 4)) }.prefix { $0 != 0 }
            let runs = try data.long(at)
            // Every sample has one run in a paragraph; with more, the first one's look is used for all of it.
            let look = runs > 0 ? tags(try data.long(at + 4)) : [:]
            _ = try data.slice(at + 4, runs * 8)
            at += 4 + runs * 8
            paragraphs.append(Paragraph(text: String(decoding: units, as: UTF16.self), tags: look,
                                        isCentered: tags(try data.long(at))["paln"] == 0))
            at += 4
        }
    }
}
