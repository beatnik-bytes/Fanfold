// Puts the pictures of a folder on one sheet. Usage: swift contact_sheet.swift FOLDER OUT.png [FIRST COUNT COLUMNS]
import AppKit
let a = CommandLine.arguments, folder = URL(filePath: a[1])
let first = a.count > 3 ? Int(a[3])! : 0, count = a.count > 4 ? Int(a[4])! : 24, columns = a.count > 5 ? Int(a[5])! : 4
let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "png" }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }.dropFirst(first).prefix(count)
let (w, h) = (430, 235), rows = (files.count + columns - 1) / columns
let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * columns, pixelsHigh: h * rows, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                             isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
NSColor.white.setFill(); NSRect(x: 0, y: 0, width: w * columns, height: h * rows).fill()
for (i, file) in files.enumerated() {
    let place = NSRect(x: i % columns * w, y: (rows - 1 - i / columns) * h, width: w - 8, height: h - 24)
    NSImage(contentsOf: file)?.draw(in: place)
    (file.deletingPathExtension().lastPathComponent as NSString).draw(at: NSPoint(x: place.minX, y: place.maxY + 2), withAttributes: [.font: NSFont.systemFont(ofSize: 11)])
}
try sheet.representation(using: .png, properties: [:])!.write(to: URL(filePath: a[2]))
