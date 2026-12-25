// Draws the places that rmc_headpics.py lists on one sheet. Usage: swift head_crops.swift FOLDER OUT.png
import AppKit
let a = CommandLine.arguments, lines = try String(contentsOfFile: a[1] + "/list.txt", encoding: .utf8).split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
let columns = 8, w = 215.0, h = 130.0, rows = (lines.count + columns - 1) / columns
let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w) * columns, pixelsHigh: Int(h) * rows, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                             isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
NSColor.lightGray.setFill(); NSRect(x: 0, y: 0, width: w * Double(columns), height: h * Double(rows)).fill()
for (i, l) in lines.enumerated() {
    let place = NSRect(x: Double(i % columns) * w, y: Double(rows - 1 - i / columns) * h, width: w - 6, height: h - 20)
    guard let rep = NSBitmapImageRep(data: try Data(contentsOf: URL(filePath: a[1] + "/" + l[1]))), let image = rep.cgImage else { continue }
    let n = l[2...5].map { Double($0)! }, W = Double(image.width), H = Double(image.height), m = 0.02
    let area = CGRect(x: (n[0] - m) * W, y: (n[1] - m) * H, width: (n[2] + 2 * m) * W, height: (n[3] + 2 * m) * H).intersection(CGRect(x: 0, y: 0, width: W, height: H))
    if let part = image.cropping(to: area) {
        let s = min(place.width / area.width, place.height / area.height)
        NSImage(cgImage: part, size: area.size).draw(in: NSRect(x: place.minX, y: place.minY, width: area.width * s, height: area.height * s))
    }
    ("\(l[0]) \(l.count > 6 ? l[6] : "")" as NSString).draw(at: NSPoint(x: place.minX, y: place.maxY + 2), withAttributes: [.font: NSFont.systemFont(ofSize: 11)])
}
try sheet.representation(using: .png, properties: [:])!.write(to: URL(filePath: a[2]))
