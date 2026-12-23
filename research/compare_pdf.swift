// Words of two one-page PDFs: which are missing or extra, and how far the common ones have moved. Usage: compare_pdf OLD.pdf NEW.pdf
import AppKit
import PDFKit
func words(_ path: String) -> [(String, CGPoint)] {
    let page = PDFDocument(url: URL(filePath: path))!.page(at: 0)!, text = page.string! as NSString, height = page.bounds(for: .mediaBox).height
    var found: [(String, CGPoint)] = []
    try! NSRegularExpression(pattern: "\\S+").enumerateMatches(in: text as String, range: NSRange(location: 0, length: text.length)) { m, _, _ in
        guard let r = m?.range, let b = page.selection(for: r)?.bounds(for: page) else { return }
        found.append((text.substring(with: r), CGPoint(x: b.minX, y: height - b.midY)))
    }
    return found
}
var new = words(CommandLine.arguments[2]), missing: [String] = [], moves: [(Double, String, CGPoint)] = []
for (word, at) in words(CommandLine.arguments[1]) {
    guard let best = new.indices.filter({ new[$0].0 == word }).min(by: { hypot(new[$0].1.x - at.x, new[$0].1.y - at.y) < hypot(new[$1].1.x - at.x, new[$1].1.y - at.y) })
    else { missing.append(word); continue }
    let d = CGPoint(x: new[best].1.x - at.x, y: new[best].1.y - at.y); moves.append((hypot(d.x, d.y), word, d)); new.remove(at: best)
}
moves.sort { $0.0 < $1.0 }
print("same words: \(moves.count); missing: \(missing); extra: \(new.map(\.0))")
print("moved, points: middle \(moves[moves.count / 2].0), 90% within \(moves[moves.count * 9 / 10].0), most:", moves.suffix(5).map { "\($0.1) \(Int($0.2.x)),\(Int($0.2.y))" })
