import CoreGraphics
import Foundation
import Testing
@testable import FanfoldKit

/// As in a `.qvc`: titles one after the other, keywords with their length before them, and categories with their number twice.
private func quotes() -> Data {
    func number(_ value: Int) -> Data { Data([UInt8(value & 255), UInt8(value >> 8)]) }
    let texts: [(title: String, text: [UInt8], keys: String, category: Int)] = [
        ("Two  Heads", Array("Two heads are\r\nbetter than one.\r\n-- Charlotte Bront".utf8) + [0xeb], "wisdom\0teamwork\0", 8910),
        ("April 10", Array("You".utf8) + [0x92] + Array("re early - by a day".utf8), "facts\0\0", 8320),
        ("April 9", Array("Rain".utf8), "facts\0", 8320),
    ]
    var titles = Data(), keys = Data(), items: [Old] = []
    for item in texts {
        items.append(Old(name: "QVTX", data: Old.long(titles.count, keys.count, item.text.count, item.category) + Data(item.text) + Data(count: 4)))
        titles += Data(item.title.utf8) + [0]
        keys += Old.long(item.keys.utf8.count) + Data(item.keys.utf8)
    }
    let categories = [(8300, "On This Day"), (8320, "April"), (8900, "Proverbs"), (8910, "Challenges")]
    let table = Old.long(categories.count) + categories.reduce(Data()) { $0 + number($1.0) + number($1.0) + Data($1.1.utf8) + [0] }
    return Old(name: "", children: [Old(name: "CONT", children: [
        Old(name: "QVHD", data: Old.long(3, 0), children: items), Old(name: "CTQV", data: table), Old(name: "NAMS", data: titles), Old(name: "QVKW", data: keys),
    ])]).bytes()
}

@Test func quotesAreCopiedAndFound() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: folder) }
    let app = folder.appending(path: "Old.app/Contents", directoryHint: .isDirectory), own = folder.appending(path: "Own/Art", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
    let whole = quotes()
    try whole.write(to: app.appending(path: "A.qvc"))
    try whole.prefix(whole.count / 2).write(to: app.appending(path: "B.qvc"))
    try ArtLibrary.copy(from: [app], to: own)
    #expect(try FileManager.default.contentsOfDirectory(atPath: own.path).sorted() == ["A.qvc", "B.qvc"])

    let library = QuoteLibrary(own)
    #expect(library.quotes.map(\.title) == ["April 9", "April 10", "Two Heads"])
    #expect(library.categories.map(\.name) == ["On This Day", "April", "Proverbs", "Challenges"] && library.categories.map(\.isGroup) == [true, false, true, false])
    let heads = try #require(library.search("bronte team").first)
    #expect(heads.text == "Two heads are\nbetter than one.\n-- Charlotte Brontë" && heads.withoutAuthor == "Two heads are\nbetter than one.")
    #expect(library.search("", category: 8300).count == 2 && library.search("", category: 8910).count == 1 && library.search("rain", category: 8900).isEmpty)
    // A hyphen within the words is no author.
    let early = try #require(library.search("early").first)
    #expect(early.text == "You’re early - by a day" && early.withoutAuthor == early.text)
    #expect(QuoteLibrary(folder.appending(path: "nothing")).quotes.isEmpty)
}

@Test(arguments: [Project(), Project(kind: .card), Project(kind: .banner)]) func versesFitThePage(_ project: Project) throws {
    for count in [1, 12, 40] {
        var package = ProjectPackage(project: project)
        let id = package.addVerse(Array(repeating: "May your spirit keep the freedom", count: count).joined(separator: " "))
        let page = CGRect(origin: .zero, size: project.size(of: .front)), object = try #require(package[id])
        #expect(page.contains(object.frame))
        #expect(PageRenderer(package).overflows(on: .front).isEmpty)
    }
}
