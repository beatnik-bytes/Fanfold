import Foundation

public struct Quote: Identifiable, Hashable, Sendable {
    public let id: Int
    public let title: String
    /// Many end with who said it, on a line that starts with two hyphens.
    public let text: String
    public let category: Int
    /// For searching.
    fileprivate let words: String

    public var withoutAuthor: String {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let author = lines.lastIndex(where: { $0.drop(while: \.isWhitespace).hasPrefix("--") }), author > 0 else { return text }
        lines.removeSubrange(author...)
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The quotes and verses of the old Print Shop, from the copy of its collection (`.qvc`). Like its art, they are never part of Fanfold.
public struct QuoteLibrary: Sendable {
    /// By title.
    public let quotes: [Quote]
    /// Groups, each followed by what is within it.
    public let categories: [ArtCategory]

    static func collections(in folder: URL) -> [URL] {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return files.filter { $0.pathExtension.lowercased() == "qvc" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Empty if none were copied. A collection that can't be read is skipped.
    public init(_ folder: URL = ArtLibrary.folder) {
        var quotes: [Quote] = [], names: [Int: String] = [:]
        for file in Self.collections(in: folder) {
            do {
                let (more, categories) = try Self.read(Data(contentsOf: file), from: quotes.count)
                quotes += more
                names.merge(categories) { first, _ in first }
            } catch {
                Trace.art.log("\(file.lastPathComponent): \(error)")
            }
        }
        self.quotes = quotes.sorted {
            let order = $0.title.compare($1.title, options: [.caseInsensitive, .numeric])
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        // Their numbers are in order: by the alphabet, and January before February.
        categories = names.sorted { $0.key < $1.key }.map { ArtCategory(id: $0.key, name: $0.value) }
        Trace.art.log("\(quotes.count) quotes")
    }

    /// Each has where its title and keywords are, its length, its category, and its text.
    private static func read(_ file: Data, from first: Int) throws -> ([Quote], [Int: String]) {
        let contents = try PrintShopRecord(file: file).child("CONT")
        let titles = try contents.child("NAMS").data, keywords = try contents.child("QVKW").data, table = try contents.child("CTQV").data
        func string(_ bytes: some Collection<UInt8>) -> String { String(bytes: bytes, encoding: .windowsCP1252) ?? String(decoding: bytes, as: UTF8.self) }
        var categories: [Int: String] = [:], at = 4
        for _ in 0..<(try table.long(0)) {
            let name = try table.slice(at + 4, table.count - at - 4).bytes.prefix { $0 != 0 }
            categories[try table.short(at)] = string(name)
            at += 5 + name.count
        }
        let quotes = try contents.child("QVHD").children.enumerated().map { index, record in
            let data = record.data, place = try data.long(4)
            let title = string(try titles.slice(data.long(0), titles.count - data.long(0)).bytes.prefix { $0 != 0 }).split(separator: " ").joined(separator: " ")
            let text = string(try data.slice(16, data.long(8)).bytes).replacing("\r\n", with: "\n").replacing("\r", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            let more = string(try keywords.slice(place + 4, keywords.long(place)).bytes.map { $0 == 0 ? 32 : $0 })
            return Quote(id: first + index, title: title, text: text, category: try data.short(12), words: ArtLibrary.words("\(title) \(text) \(more)"))
        }
        return (quotes, categories)
    }

    /// Those with words that start with each word typed, in a category or, for a group, in any of its categories.
    public func search(_ text: String, category: Int? = nil) -> [Quote] {
        let typed = ArtLibrary.words(text).split(separator: " ").map { " " + $0 }
        let isGroup = category.map { $0 % 100 == 0 } ?? false
        return quotes.filter { quote in
            if let category, isGroup ? quote.category / 100 * 100 != category : quote.category != category { return false }
            return typed.allSatisfy { quote.words.contains($0) }
        }
    }
}

extension ProjectPackage {
    /// A box of centered words, smaller the more there are, to stay well within the page.
    public mutating func addVerse(_ text: String, on panel: Panel = .front) -> UUID {
        let scale = project.kind == .banner ? 3.0 : 1, page = project.size(of: panel), width = min(project.room(on: panel) * 0.8, 420 * scale)
        let most = page.height * 0.8
        var box = TextBox(text: text, style: TextStyle(size: 24 * scale, alignment: .center), vertical: .middle)
        func height() -> CGFloat {
            let frame = CGRect(x: 0, y: 0, width: width, height: 1000), area = PageRenderer.textArea(of: frame)
            return ceil(TextLayout.size(box.styled, width: area.width).height + frame.height - area.height)
        }
        while height() > most, box.style.size > 8 { box.style.size -= 1 }
        let object = PageObject(panel: panel, frame: CGRect(center: project.middle(of: panel), size: CGSize(width: width, height: min(height(), page.height))), content: .text(box))
        project.objects.append(object)
        return object.id
    }
}
