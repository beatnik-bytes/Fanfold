import AppKit
import os
import Testing
@testable import FanfoldKit

private let frame = CGRect(x: 100, y: 50, width: 400, height: 100)

private func close(_ a: CGRect, _ b: CGRect) -> Bool {
    [a.minX - b.minX, a.minY - b.minY, a.maxX - b.maxX, a.maxY - b.maxY].allSatisfy { abs($0) < 0.5 }
}

@Test(arguments: ["Hi", "December 2006", "Two lines\nof words", "a"]) func headlineInkFillsTheFrame(_ text: String) {
    #expect(close(Headline(text: text).path(in: frame).boundingBoxOfPath, frame))
}

@Test(arguments: Headline.Shape.allCases) func headlineShapesStayInTheFrame(_ shape: Headline.Shape) throws {
    let path = Headline(text: "HHHHHHHHH", shape: shape).path(in: frame)
    #expect(!path.isEmpty && frame.insetBy(dx: -0.5, dy: -0.5).contains(path.boundingBoxOfPath))
    let outline = shape.outline(in: frame).boundingBoxOfPath
    // Every shape touches the top and bottom, or the frame would be bigger than what is in it.
    #expect(abs(outline.minY - 50) < 1 && abs(outline.maxY - 150) < 1, "\(shape) \(outline)")
}

/// Letters that are bars, so the columns of ink show the shape.
@Test func archRisesAndWaveSwings() throws {
    func column(_ shape: Headline.Shape, _ part: Double) -> (top: Double, bottom: Double) {
        let path = Headline(text: String(repeating: "I", count: 60), shape: shape).path(in: frame)
        let xs = path.boundingBoxOfPath, x = xs.minX + part * xs.width
        var ys: [Double] = []
        path.applyWithBlock { element in
            guard element.pointee.type != .closeSubpath else { return }
            let point = element.pointee.points[0]
            if abs(point.x - x) < 6 { ys.append(point.y) }
        }
        return (ys.min() ?? 0, ys.max() ?? 0)
    }
    let left = column(.arch, 0), middle = column(.arch, 0.5), right = column(.arch, 1)
    #expect(abs(left.top - 90) < 4 && abs(left.bottom - 150) < 4 && abs(right.top - left.top) < 3)
    #expect(abs(middle.top - 50) < 4 && abs(middle.bottom - 110) < 4)
    let low = column(.wave, 0.2), high = column(.wave, 0.7)
    #expect(low.bottom > 146 && high.top < 54)
}

@Test func headlineColorsAndOutlineAreDrawn() throws {
    let red = RGBA(red: 255, green: 0, blue: 0), blue = RGBA(red: 0, green: 0, blue: 255), green = RGBA(red: 0, green: 255, blue: 0)
    func colors(_ headline: Headline) throws -> (top: NSColor, bottom: NSColor, edge: NSColor, corner: NSColor) {
        let package = ProjectPackage(project: Project(objects: [PageObject(frame: frame, content: .headline(headline))]))
        let page = NSBitmapImageRep(cgImage: try #require(PageRenderer(package).image(scale: 1)))
        func at(_ x: Int, _ y: Int) throws -> NSColor { try #require(page.colorAt(x: x, y: y)) }
        return (try at(300, 60), try at(300, 138), try at(300, 51), try at(496, 146))
    }
    // One bar filling the frame.
    var bar = Headline(text: "|", style: TextStyle(color: red))
    let plain = try colors(bar)
    #expect(plain.top.redComponent > 0.9 && plain.bottom.redComponent > 0.9 && plain.edge.redComponent > 0.9 && plain.corner.greenComponent < 0.1)
    bar.bottomColor = blue
    bar.outline = green
    bar.outlineWidth = 4
    bar.shadow = .black
    let all = try colors(bar)
    #expect(all.top.redComponent > 0.8 && all.bottom.blueComponent > 0.8 && all.edge.greenComponent > 0.9 && all.edge.redComponent < 0.2)
    #expect(all.corner.redComponent < 0.1 && all.corner.greenComponent < 0.1 && all.corner.blueComponent < 0.1)
}

@Test func headlinesAreTypedAndSaved() throws {
    var package = ProjectPackage()
    let id = package.addHeadline(Headline(shape: .wave, outline: .red))
    package.setText("Bake Sale", of: .box(id))
    #expect(package.text(of: .box(id)) == "Bake Sale")
    let size = try #require(package[id]).frame.size
    let typing = try #require(package.styled(.box(id)))
    let needed = TextLayout.size(typing, width: size.width)
    #expect(needed.height <= size.height && needed.width <= size.width && needed.height < typing.style.size * 1.6)
    #expect(try ProjectPackage(fileWrapper: package.fileWrapper()) == package)
}

/// How much of each part of the frame is ink: rows, then columns.
private func ink(_ headline: Headline, rows: Int, columns: Int) -> [[Double]] {
    let path = headline.path(in: frame), steps = 12
    return (0..<rows).map { row in
        (0..<columns).map { column in
            let cell = CGSize(width: frame.width / Double(columns), height: frame.height / Double(rows))
            let hits = (0..<(steps * steps)).filter { step in
                path.contains(CGPoint(x: frame.minX + (Double(column) + (Double(step % steps) + 0.5) / Double(steps)) * cell.width,
                                      y: frame.minY + (Double(row) + (Double(step / steps) + 0.5) / Double(steps)) * cell.height))
            }
            return Double(hits.count) / Double(steps * steps)
        }
    }
}

@Test func headlineLettersAreUprightAndInLines() {
    let letter = ink(Headline(text: "L"), rows: 4, columns: 2)
    #expect(letter[0][1] < 0.05 && letter[3][1] > 0.3 && letter[0][0] > 0.2)
    // Two bars with a gap between them, not one on the other; the second is as wide as its text.
    let lines = ink(Headline(text: "HHHH\nH"), rows: 1, columns: 4)[0]
    #expect(lines[1] > lines[0] && lines[2] > lines[3])
    let middle = ink(Headline(text: "HHHH\nHHHH"), rows: 9, columns: 1)
    #expect(middle[4][0] < 0.1 && middle[1][0] > 0.2 && middle[7][0] > 0.2)
}

/// A long dash has only straight sides, which must follow the arch.
@Test func straightSidesBend() {
    let dash = Headline(text: "\u{2014}", shape: .arch).path(in: frame)
    #expect(dash.contains(CGPoint(x: 300, y: 55)) && !dash.contains(CGPoint(x: 300, y: 145)) && !dash.contains(CGPoint(x: 105, y: 55)))
}

@Test func headlineBeingTypedIsLeftOut() throws {
    var package = ProjectPackage()
    let id = package.addHeadline(Headline(text: "Sale"))
    let context = try #require(CGContext(data: nil, width: 612, height: 792, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    func drawn(_ package: ProjectPackage, _ hidden: TextTarget? = nil) throws -> Data {
        PageRenderer(package).draw(in: context, hidden: hidden)
        return Data(bytes: try #require(context.data), count: context.bytesPerRow * context.height)
    }
    let empty = try drawn(ProjectPackage())
    #expect(try drawn(package) != empty)
    #expect(try drawn(package, .box(id)) == empty)
}

/// Fonts are looked for one at a time: this one waits for its turn.
@Test func fontsAreLookedForInTurn() async throws {
    let isDone = OSAllocatedUnfairLock(initialState: false)
    let thread = Thread {
        _ = TextLayout.hasFamily("Lucida Grande")
        isDone.withLock { $0 = true }
    }
    TextLayout.withFonts {
        thread.start()
        Thread.sleep(forTimeInterval: 0.2)
        #expect(!isDone.withLock { $0 })
    }
    while !isDone.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(5)) }
    #expect(TextLayout.hasFamily("Lucida Grande") && !TextLayout.hasFamily("No Such Font"))
}

/// Bars along a half circle: upright in the middle, and lying down at both ends, where stretched letters would still stand.
@Test func lettersTurnAlongACircle() {
    let square = CGRect(x: 0, y: 0, width: 200, height: 100)
    func bounds(_ shape: Headline.Shape) -> [CGRect] {
        var all: [CGRect] = [], points: [CGPoint] = []
        Headline(text: String(repeating: "l", count: 45), shape: shape).path(in: square).applyWithBlock { element in
            if element.pointee.type == .closeSubpath {
                let (xs, ys) = (points.map(\.x), points.map(\.y))
                all.append(CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!))
                points = []
            } else { points.append(element.pointee.points[0]) }
        }
        return all
    }
    for (shape, middle) in [(Headline.Shape.halfCircle, 0.0), (.halfCircleDown, 100.0)] {
        let bars = bounds(shape)
        #expect(bars.count == 45)
        #expect(bars[0].width > 2 * bars[0].height && bars[44].width > 2 * bars[44].height && bars[22].height > 2 * bars[22].width, "\(shape) \(bars)")
        #expect(middle == 0 ? bars[22].minY < 15 : bars[22].maxY > 85)
        #expect(bars[0].midX < bars[22].midX && bars[22].midX < bars[44].midX)
    }
    #expect(bounds(.straight).allSatisfy { $0.height > $0.width })
}

@Test func fewLettersAreSmallOnACurve() {
    let square = CGRect(x: 0, y: 0, width: 200, height: 100)
    func ink(_ text: String) -> CGRect { Headline(text: text, shape: .hoop).path(in: square).boundingBoxOfPath }
    let few = ink("HOT"), many = ink("HAVE A VERY HAPPY BIRTHDAY")
    #expect(few.width < 80 && abs(few.midX - 100) < 3 && many.width > 170)
}
