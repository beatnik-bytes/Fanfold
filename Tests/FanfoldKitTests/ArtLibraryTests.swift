import AppKit
import Testing
@testable import FanfoldKit

/// A made-up collection: name, category, form, keywords and what follows an item's first 20 bytes.
private func collection(_ items: [(name: String, category: Int, form: Int, keywords: [String], data: Data)], _ head: String = "GRHD",
                        _ groups: String = "CTGR") -> Data {
    var names = Data(), keywords = Data(), records: [Old] = []
    for (index, item) in items.enumerated() {
        let words = Data(item.keywords.joined(separator: "\0").utf8) + Data(count: 2)
        records.append(Old(name: "GRPH", data: Old.long(index + 1, item.form | item.category << 16, names.count, keywords.count) + Data(count: 4) + item.data))
        names += Data(item.name.utf8) + Data(count: 1)
        keywords += Old.long(words.count) + words
    }
    let categories = [(1000, "Animals"), (1010, "Birds"), (5000, "Food"), (9000, "Unused")]
    let table = categories.reduce(Old.long(categories.count)) { $0 + Old.long($1.0 | $1.0 << 16) + Data($1.1.utf8) + Data(count: 1) }
    return Old(name: "", children: [Old(name: "CONT", children: [
        Old(name: head, data: Old.long(items.count, 0), children: records), Old(name: groups, data: table), Old(name: "NAMS", data: names),
        Old(name: "GKWC", data: keywords),
    ])]).bytes()
}

private func jpeg(_ width: Int) throws -> Data {
    let context = try #require(CGContext(data: nil, width: width, height: width, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let image = try #require(context.makeImage())
    return try #require(NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [:]))
}

private let square = Data(count: 16) + drawing(1, [0x02, 1, 0, 0, 50, 0, 50, 0, 100, 0])

private func photo(_ path: String) throws -> Data {
    let preview = try jpeg(20)
    return Data(count: 4) + Old.long(preview.count) + preview + Data(count: 20) + Data(repeating: 255, count: 4) + Data(path.utf8) + Data(count: 4)
}

private func withFolder(_ body: (URL) throws -> Void) throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(folder)
}

private func write(_ data: Data, _ folder: URL, _ path: String) throws {
    let file = folder.appending(path: path)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: file)
}

private func names(_ items: [ArtItem]) -> [String] { items.map(\.name) }

@Test func artIsFoundByNameCategoryAndKeyword() throws {
    try withFolder { folder in
        try write(collection([("Turkey 10", 1010, 0, ["thanksgiving"], square), ("Turkey 2", 1010, 1, ["thanksgiving"], square),
                              ("Dinner", 5000, 0, ["turkey", "caf\u{e9}s"].map { $0.replacing("\u{e9}", with: "e") }, square),
                              ("Mother's Dog", 1000, 11, ["pet"], try photo("A.JPG"))]), folder, "a.grc")
        let library = try ArtLibrary(folder)
        #expect(names(library.items) == ["Dinner", "Mother's Dog", "Turkey 2", "Turkey 10"])
        // Named so first, then the one with only a keyword.
        #expect(names(library.search("turk")) == ["Turkey 2", "Turkey 10", "Dinner"])
        #expect(names(library.search("urkey")) == [])
        #expect(names(library.search("  THANKS turkey 10 ")) == ["Turkey 10"])
        #expect(names(library.search("mothers")) == ["Mother's Dog"] && names(library.search("café")) == ["Dinner"])
        #expect(names(library.search("birds animals")) == ["Turkey 2", "Turkey 10"])
        #expect(names(library.search("", category: 1000)) == ["Mother's Dog", "Turkey 2", "Turkey 10"])
        #expect(names(library.search("", category: 1010)) == ["Turkey 2", "Turkey 10"])
        #expect(names(library.search("", kind: .photos)) == ["Mother's Dog"] && library.search("", kind: .drawings).count == 3)
        #expect(library.categories.map(\.name) == ["Animals", "Birds", "Food"])
    }
}

@Test func artGivesPicturesForThePage() throws {
    try withFolder { folder in
        try write(collection([("Drawing", 1000, 0, [], square), ("Full", 1000, 11, [], try photo("Animals\\Pets\\CAT.JPEG")),
                              ("Small", 1000, 23, [], try photo("Animals\\GONE.JPG")), ("Stencil", 1000, 11, [], try photo("SIGN.PNG"))]), folder, "a.grc")
        let full = try jpeg(300)
        try write(full, folder, "Photos/animals/PETS/cat.jpeg")
        try write(full, folder, "Photos/SIGN.PNG")
        let library = try ArtLibrary(folder)
        let items = library.items
        #expect(names(items) == ["Drawing", "Full", "Small", "Stencil"] && items.map(library.isPreview) == [false, false, true, false])
        #expect(items.map(library.fileType) == ["pdf", "jpg", "jpg", "png"])
        #expect(try library.picture(items[0]).type == "pdf" && library.picture(items[1]).data == full)
        #expect(try NSBitmapImageRep(data: library.picture(items[2]).data)?.pixelsWide == 20)
        var package = ProjectPackage()
        for item in items {
            let picture = try library.picture(item)
            #expect(package.addPicture(picture.data, type: picture.type) != nil)
        }
        let thumbnail = try #require(library.thumbnail(items[0], pixels: 40))
        #expect(thumbnail.width == 40)
        #expect(NSBitmapImageRep(cgImage: thumbnail).colorAt(x: 10, y: 10)?.alphaComponent == 1)
        #expect(NSBitmapImageRep(cgImage: thumbnail).colorAt(x: 30, y: 30)?.alphaComponent == 0)
    }
}

@Test func artIsCopiedIntoItsOwnFolder() throws {
    try withFolder { folder in
        let own = folder.appending(path: "Support/Fanfold/Art", directoryHint: .isDirectory)
        let app = folder.appending(path: "Old.app", directoryHint: .isDirectory), disc = folder.appending(path: "CD", directoryHint: .isDirectory)
        try write(collection([("Cat", 1000, 11, [], try photo("CAT.JPG"))]), app, "Contents/Resources/Collections/PH.grc")
        try write(try jpeg(300), disc, "PHOTOS2/CAT.JPG")
        #expect(throws: ArtLibrary.Failure.self) { try ArtLibrary(own) }
        #expect(throws: ArtLibrary.Failure.self) { try ArtLibrary.copy(from: [folder.appending(path: "Support")], to: own) }
        try ArtLibrary.copy(from: [app], to: own)
        #expect(try !ArtLibrary(own).hasPhotos)
        // The CD comes later: what was copied before stays.
        try ArtLibrary.copy(from: [disc], to: own)
        try FileManager.default.removeItem(at: app)
        try FileManager.default.removeItem(at: disc)
        let library = try ArtLibrary(own)
        #expect(library.hasPhotos && library.items.map(library.isPreview) == [false])
        // And nothing else is left behind.
        #expect(try FileManager.default.contentsOfDirectory(atPath: own.deletingLastPathComponent().path) == ["Art"])
    }
}

@Test func damagedCollectionsAreSkipped() throws {
    try withFolder { folder in
        let whole = collection([("Drawing", 1000, 0, ["x"], square)])
        try write(whole, folder, "a.grc")
        try write(whole.prefix(whole.count / 2), folder, "b.grc")
        #expect(try ArtLibrary(folder).items.count == 1)
        for index in stride(from: 8, to: whole.count, by: 5) {
            var broken = whole
            broken[index] = 0xff
            _ = try? PrintShopCollection(broken)
        }
    }
}

@Test func bordersAndLinesAreInTheLibraryToo() throws {
    try withFolder { folder in
        try write(collection([("Turkey", 1010, 0, [], square)]), folder, "a.grc")
        #expect(try !ArtLibrary(folder).hasTrim)
        let pieces = oldPieces(count: 7, mask: 0x49, mirrored: 0x49, size: (95, 95))
        try write(collection([("Turkeys", 1010, 4, [], Data(count: 8) + pieces)], "BRHD", "CTBR"), folder, "b.brc")
        let ends = oldPieces(count: 3, mask: 0x7, mirrored: 0x3, size: (54, 54))
        try write(collection([("Turkey Line", 1010, 5, [], Data(count: 8) + ends)], "LNHD", "CTLN"), folder, "c.lnc")
        let library = try ArtLibrary(folder)
        #expect(library.hasTrim)
        #expect(names(library.search("turkey", kind: .borders)) == ["Turkeys"] && names(library.search("", kind: .lines)) == ["Turkey Line"])
        #expect(names(library.search("", kind: .drawings)) == ["Turkey"] && library.search("birds").count == 3)
        for item in library.items where item.isTrim {
            #expect(library.thumbnail(item, pixels: 40) != nil)
            #expect(NSImage(data: try library.picture(item).data)?.size == CGSize(width: 200, height: 150))
            // Dragged to a page, it is a border and not a picture of one.
            var package = ProjectPackage()
            let id = package.paste(try library.clipping(item), at: CGPoint(x: 300, y: 200))[0]
            #expect(package[id]?.frame.center == CGPoint(x: 300, y: 200))
            let used = try #require(package[id]?.content.media)
            #expect(used.count > 2 && used.allSatisfy { package.media[$0] != nil })
        }
        // They are copied with the rest.
        try ArtLibrary.copy(from: [folder], to: folder.appending(path: "own"))
        #expect(try ArtLibrary(folder.appending(path: "own")).hasTrim)
    }
}
