// Text of a PDF with fonts and places, in points from the page's top left. Usage: swift pdf_text.swift FILE.pdf
import AppKit
import PDFKit
let page = PDFDocument(url: URL(filePath: CommandLine.arguments[1]))!.page(at: 0)!
let box = page.bounds(for: .mediaBox); print("page", box.size)
let all = page.attributedString!
let text = all.string as NSString
var line = NSRange(location: 0, length: 0)
var at = 0
while at < text.length {
    let r = text.lineRange(for: NSRange(location: at, length: 0)); at = NSMaxRange(r)
    guard let s = page.selection(for: r) else { continue }
    let b = s.bounds(for: page)
    var fonts: [String] = []
    all.enumerateAttributes(in: r) { a, _, _ in
        let f = a[.font] as? NSFont; fonts.append("\(f?.fontName ?? "-") \(String(format: "%.1f", f?.pointSize ?? 0))")
    }
    print(String(format: "x%.1f y%.1f w%.1f h%.1f", b.minX, box.height - b.maxY, b.width, b.height), Array(Set(fonts)), text.substring(with: r).trimmingCharacters(in: .newlines))
}
