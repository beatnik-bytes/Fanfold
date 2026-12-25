import AppKit

/// A clip-art drawing of The Print Shop 2, as its art collections and projects hold it. A 16-byte header (method, 1, width, height, number
/// of commands, size of the block table), the block table, and the drawing commands, which are compressed unless the method is 0.
/// Worked out with the scripts `art_items.py` and `art_commands.py` in `research/`; every read is checked.
public struct PrintShopArt {
    /// Colors run along the line from `start` to `end`, or outward from `start`.
    struct Gradient {
        var isRadial: Bool
        var stops: [(place: Double, color: RGBA)]
        var start = CGPoint.zero
        var end = CGPoint.zero
        var transform = CGAffineTransform.identity
    }

    enum Paint {
        case color(RGBA)
        case gradient(Gradient)
    }

    struct Shape {
        var path: CGPath
        var fill: Paint?
        var stroke: RGBA?
        /// In points on paper, however large the drawing is placed.
        var lineWidth: Double
    }

    public let size: CGSize
    private(set) var shapes: [Shape] = []

    init(_ data: Bytes) throws {
        size = CGSize(width: try data.short(2), height: try data.short(4))
        guard (1...10000).contains(size.width), (1...10000).contains(size.height) else { throw Self.damaged("size \(size)") }
        var reader = Commands(data: try Self.unpack(data))
        for _ in 0..<(try data.short(6)) { try reader.next(&shapes) }
    }

    /// A drawing in black and grays in another color: black becomes that color and white stays white.
    func tinted(_ tint: RGBA) -> PrintShopArt {
        func change(_ color: RGBA) -> RGBA {
            let light = (Double(color.red) * 0.299 + Double(color.green) * 0.587 + Double(color.blue) * 0.114) / 255
            func mix(_ part: UInt8) -> UInt8 { UInt8((Double(part) + (255 - Double(part)) * light).rounded()) }
            return RGBA(red: mix(tint.red), green: mix(tint.green), blue: mix(tint.blue), alpha: color.alpha)
        }
        var result = self
        for index in result.shapes.indices {
            switch result.shapes[index].fill {
            case .color(let color): result.shapes[index].fill = .color(change(color))
            case .gradient(var gradient):
                gradient.stops = gradient.stops.map { ($0.place, change($0.color)) }
                result.shapes[index].fill = .gradient(gradient)
            case nil: break
            }
            result.shapes[index].stroke = result.shapes[index].stroke.map(change)
        }
        return result
    }

    fileprivate static func damaged(_ what: String) -> PrintShopRecord.Failure { .damaged("clip art: \(what)") }

    /// LZSS in one stream; the blocks of the table are only places in it. Eight items follow each flag byte, lowest bit first: a plain byte
    /// for 1, or two bytes that point into the last 2^(16 - method) bytes, with the length less 3 in their top bits.
    static func unpack(_ data: Bytes) throws -> Bytes {
        let method = try data.short(0) & 0xff, table = try data.short(8)
        guard method > 0 else { return try data.slice(16, data.count - 16) }
        guard method < 8, table % 8 == 0 else { throw damaged("method \(method)") }
        let size = try stride(from: 0, to: table, by: 8).reduce(0) { $0 + (try data.long(20 + $1)) }
        // No pair of bytes gives more than 130.
        guard size <= data.count * 130 else { throw damaged("too long") }
        let window = 1 << (16 - method)
        var ring = [UInt8](repeating: 0, count: window), place = window - (1 << method) - 2
        var result: [UInt8] = []
        result.reserveCapacity(size + 130)
        func add(_ byte: UInt8) {
            result.append(byte)
            ring[place] = byte
            place = (place + 1) % window
        }
        // Backdrops have two more bytes before their data, and say so.
        var from = 16 + table + (try data.short(12))
        let bytes = data.bytes
        while result.count < size {
            guard from < bytes.count else { throw damaged("ends early") }
            let flags = bytes[from]
            from += 1
            for bit in 0..<8 where result.count < size {
                if flags >> bit & 1 == 1 {
                    guard from < bytes.count else { throw damaged("ends early") }
                    add(bytes[from])
                    from += 1
                } else {
                    guard from + 1 < bytes.count else { throw damaged("ends early") }
                    let pair = Int(bytes[from]) << 8 | Int(bytes[from + 1])
                    from += 2
                    for index in 0..<((pair >> (16 - method)) + 3) { add(ring[(pair + index) % window]) }
                }
            }
        }
        return Bytes(Array(result.prefix(size)))
    }

    /// Reads one command after another, and keeps the colors they set.
    private struct Commands {
        let data: Bytes
        var at = 0
        var fill = RGBA.black
        var stroke = RGBA.black
        /// Stored in 1/1200 inch.
        var lineWidth = 20 * 0.06
        var ramps: [Gradient] = []
        var gradients: [Gradient] = []
        var gradient = 0
        /// Where the last shape's last point was: the next may start with a step from there.
        var point = CGPoint.zero

        private mutating func byte() throws -> Int { defer { at += 1 }; return Int(try data.slice(at, 1).bytes[0]) }
        private mutating func short() throws -> Int { defer { at += 2 }; return try data.short(at) }
        private mutating func signed() throws -> Double { Double(Int16(truncatingIfNeeded: try short())) }
        private mutating func step() throws -> Double { Double(Int8(truncatingIfNeeded: try byte())) }
        private mutating func float() throws -> Double { defer { at += 4 }; return try data.float(at) }
        private mutating func color() throws -> RGBA {
            let bytes = try data.slice(at, 3).bytes
            at += 3
            return RGBA(red: bytes[0], green: bytes[1], blue: bytes[2])
        }

        mutating func next(_ shapes: inout [Shape]) throws {
            let command = try byte()
            switch command {
            case 0x0c: lineWidth = Double(try byte()) * 0.06
            case 0x0e: fill = try color()
            case 0x0f: stroke = try color()
            case 0x10: _ = try byte() // The end of a block; the next one follows.
            case 0x11:
                gradient = try short()
                _ = try byte()
            case 0x12: try readRamps()
            case 0x13: try readGradients()
            case 0x01, 0x08:
                let flags = try byte(), points = try points(try short(), flags)
                let path = CGMutablePath()
                path.addLines(between: points)
                if command == 0x08, !points.isEmpty { path.closeSubpath() }
                add(path, command == 0x08 ? flags : flags & ~0x11 | 2, &shapes)
            case 0x02:
                let flags = try byte()
                let (x, y) = (try signed(), try signed())
                point = CGPoint(x: try signed(), y: try signed())
                add(CGPath(rect: CGRect(x: x, y: y, width: point.x - x, height: point.y - y).standardized, transform: nil), flags, &shapes)
            case 0x0b: try readPath(&shapes)
            default: throw PrintShopArt.damaged("command \(command)")
            }
        }

        private func add(_ path: CGPath, _ flags: Int, _ shapes: inout [Shape]) {
            var paint: Paint?
            if flags & 0x10 != 0, gradients.indices.contains(gradient) {
                paint = .gradient(gradients[gradient])
            } else if flags & 0x11 != 0 {
                paint = .color(fill)
            }
            shapes.append(Shape(path: path, fill: paint, stroke: flags & 2 != 0 ? stroke : nil, lineWidth: lineWidth))
        }

        /// Its segments spelled in letters (M, L and B with a count, C), then all of their points.
        private mutating func readPath(_ shapes: inout [Shape]) throws {
            let flags = try byte(), length = try short(), count = try short()
            let letters = try data.slice(at, length).bytes
            at += length
            let points = try points(count, flags)
            let path = CGMutablePath()
            var used = 0, index = 0
            func take(_ count: Int) throws -> ArraySlice<CGPoint> {
                guard used + count <= points.count else { throw PrintShopArt.damaged("too few points") }
                defer { used += count }
                return points[used..<(used + count)]
            }
            func times() throws -> Int {
                guard index < letters.count else { throw PrintShopArt.damaged("no count") }
                defer { index += 1 }
                return Int(letters[index])
            }
            while index < letters.count, letters[index] != 0 {
                let letter = letters[index]
                index += 1
                if letter != 0x4d, path.isEmpty { throw PrintShopArt.damaged("no start") }
                switch letter {
                case 0x4d: for point in try take(1) { path.move(to: point) }
                case 0x4c: for point in try take(times()) { path.addLine(to: point) }
                case 0x42:
                    for _ in 0..<(try times()) {
                        let three = Array(try take(3))
                        path.addCurve(to: three[2], control1: three[0], control2: three[1])
                    }
                case 0x43: path.closeSubpath()
                default: throw PrintShopArt.damaged("segment \(letter)")
                }
            }
            add(path, flags, &shapes)
        }

        /// Each point is a new place, or a step to be subtracted from the one before. The flags say how they are packed: half a byte per number (8),
        /// two bytes (4), or one.
        private mutating func points(_ count: Int, _ flags: Int) throws -> [CGPoint] {
            return try (0..<count).map { _ in
                if flags & 8 != 0 {
                    let both = try byte()
                    switch both {
                    case 0xf0: point = CGPoint(x: try signed(), y: try signed())
                    case 0xff: point = CGPoint(x: point.x - (try step()), y: point.y - (try step()))
                    default: point = CGPoint(x: point.x + 7 - Double(both >> 4), y: point.y + 7 - Double(both & 15))
                    }
                } else if flags & 4 != 0 {
                    point = CGPoint(x: try signed(), y: try signed())
                } else {
                    let x = try byte()
                    if x == 0x80 {
                        point = CGPoint(x: try signed(), y: try signed())
                    } else {
                        point = CGPoint(x: point.x - Double(Int8(truncatingIfNeeded: x)), y: point.y - (try step()))
                    }
                }
                return point
            }
        }

        /// The colors of gradients, with their places in percent.
        private mutating func readRamps() throws {
            for _ in 0..<(try short()) {
                var ramp = Gradient(isRadial: try short() == 1, stops: [])
                for _ in 0..<(try short()) {
                    let color = try color()
                    _ = try short() // A zero, and where the middle color to the next one is; 50 in nearly all.
                    ramp.stops.append((Double(try byte()) / 100, color))
                }
                ramp.stops.sort { $0.place < $1.place }
                ramps.append(ramp)
            }
        }

        /// Where gradients go, as Adobe Illustrator described it: origin, angle, length and a transform.
        private mutating func readGradients() throws {
            for _ in 0..<(try short()) {
                let ramp = try short()
                guard ramps.indices.contains(ramp) else { throw PrintShopArt.damaged("gradient \(ramp)") }
                var gradient = ramps[ramp]
                at += 12
                let origin = CGPoint(x: try signed(), y: try signed()), angle = try signed() * .pi / 180, length = try signed()
                gradient.start = origin
                gradient.end = CGPoint(x: origin.x + cos(angle) * length, y: origin.y + sin(angle) * length)
                gradient.transform = CGAffineTransform(a: try float(), b: try float(), c: try float(), d: try float(), tx: try float(),
                                                       ty: try float())
                gradients.append(gradient)
            }
        }
    }

    /// Draws it, y upward, from the origin. `scale` is how much smaller or larger it will be on paper, for the thickness of its lines.
    public func draw(in context: CGContext, scale: Double) {
        context.setLineJoin(.round)
        for shape in shapes {
            switch shape.fill {
            case .color(let color):
                context.addPath(shape.path)
                context.setFillColor(color.cgColor)
                context.fillPath(using: .evenOdd)
            case .gradient(let gradient):
                guard let colors = CGGradient(colorsSpace: nil, colors: gradient.stops.map(\.color.cgColor) as CFArray,
                                              locations: gradient.stops.map { CGFloat($0.place) }) else { continue }
                context.saveGState()
                context.addPath(shape.path)
                context.clip(using: .evenOdd)
                context.concatenate(gradient.transform)
                let options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                if gradient.isRadial {
                    let radius = hypot(gradient.end.x - gradient.start.x, gradient.end.y - gradient.start.y)
                    context.drawRadialGradient(colors, startCenter: gradient.start, startRadius: 0, endCenter: gradient.start, endRadius: radius,
                                               options: options)
                } else {
                    context.drawLinearGradient(colors, start: gradient.start, end: gradient.end, options: options)
                }
                context.restoreGState()
            case nil: break
            }
            if let stroke = shape.stroke {
                context.addPath(shape.path)
                context.setStrokeColor(stroke.cgColor)
                context.setLineWidth(shape.lineWidth / scale)
                context.strokePath()
            }
        }
    }

    /// A page of its size with nothing else, to use as a picture.
    public func pdf(scale: Double = 1, upsideDown: Bool = false) -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        context.beginPDFPage(nil)
        if upsideDown { context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height)) }
        draw(in: context, scale: scale)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}

/// A collection of clip art or photos of the old app (`.grc`): the items' names, categories and keywords, and where in the file they are.
public struct PrintShopCollection: Sendable {
    public struct Item: Sendable {
        public let number: Int
        /// 0 for square, 1 for wide, 2 for tall, 11 for a photo, 23 for a photo of a thing cut out, by the old app's numbering.
        public let form: Int
        public let category: Int
        public let name: String
        public let keywords: [String]
        public let start: Int
        public let length: Int

        public var isPhoto: Bool { form == 11 || form == 23 }
    }

    public let items: [Item]
    public let categories: [Int: String]

    public init(_ file: Data) throws {
        let contents = try PrintShopRecord(file: file).child("CONT")
        let names = try contents.child("NAMS").data, keywords = try contents.child("GKWC").data, table = try contents.child(["CTGR", "CTBR", "CTLN"].first { contents[$0] != nil } ?? "CTGR").data
        /// Up to its zero byte.
        func string(_ data: Bytes, _ start: Int) throws -> String {
            guard data.bytes.indices.contains(start) else { throw PrintShopArt.damaged("no name at \(start)") }
            return String(bytes: data.bytes[start...].prefix { $0 != 0 }, encoding: .macOSRoman) ?? ""
        }
        var categories: [Int: String] = [:], at = 4
        for _ in 0..<(try table.long(0)) {
            let end = try table.slice(at + 4, table.count - at - 4).bytes.firstIndex(of: 0) ?? 0
            categories[try table.short(at)] = try string(table, at + 4)
            at += 5 + end
        }
        self.categories = categories
        items = try contents.child(["GRHD", "BRHD", "LNHD"].first { contents[$0] != nil } ?? "GRHD").children.filter { $0.data.count >= 28 }.map { record in
            let at = try record.data.long(12)
            let words = try keywords.slice(at + 4, try keywords.long(at)).bytes.split(separator: 0).map { String(bytes: $0, encoding: .macOSRoman) ?? "" }
            return Item(number: try record.data.long(0), form: try record.data.short(4), category: try record.data.short(6),
                        name: try string(names, try record.data.long(8)), keywords: words, start: record.start, length: record.data.count)
        }
    }

    /// A photo's data holds a JPEG preview, 200 pixels at most, and where the photo is in the art CD's folder PHOTOS2, as in "Animals\\Pets\\CATS2.JPG".
    static func photo(_ data: Bytes) throws -> (preview: Bytes, path: String?) {
        let length = try data.long(24), rest = try data.slice(28 + length, data.count - 28 - length).bytes
        let mark = rest.indices.dropLast(4).first { rest[$0..<($0 + 4)].allSatisfy { $0 == 255 } }
        let path = mark.flatMap { String(bytes: rest[($0 + 4)...].prefix { $0 != 0 }, encoding: .macOSRoman) }
        return (try data.slice(28, length), path?.replacing("\\", with: "/"))
    }
}
