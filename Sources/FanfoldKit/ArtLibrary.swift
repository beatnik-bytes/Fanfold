import AppKit
import ImageIO

/// A drawing or photo of the art library.
public struct ArtItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let category: Int
    public let keywords: [String]
    public let kind: ArtLibrary.Kind
    public var isPhoto: Bool { kind == .photos }
    /// A border or line, not a picture.
    public var isTrim: Bool { kind == .borders || kind == .lines }
    /// Where it is in the library's files.
    fileprivate let file: Int
    fileprivate let start: Int
    fileprivate let length: Int
    /// For searching: the words of its name, and all of its words.
    fileprivate let nameWords: String
    fileprivate let words: String

    public static func == (a: ArtItem, b: ArtItem) -> Bool { a.id == b.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

public struct ArtCategory: Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String

    /// The old app numbered them so that the ones within a group follow it: Animals is 1000, Birds 1010.
    var group: Int { id / 100 * 100 }
    public var isGroup: Bool { id == group }
}

/// The art of the old Print Shop, in collections copied from it into a folder of our own. It belongs to the old app: it is never part of Fanfold.
public final class ArtLibrary: Sendable {
    public enum Failure: LocalizedError {
        case noArt

        public var errorDescription: String? { "No Print Shop art was found there." }
        public var recoverySuggestion: String? { "Choose The Print Shop 2 itself, its art CD, or a folder that has them." }
    }

    public enum Kind: Sendable { case all, drawings, photos, borders, lines }

    /// Drawings are 8 inches wide in the old app; new ones go on the page at about this scale, and their lines are as thick as they would be then.
    static let usualScale = 0.35
    static let sampleArea = CGRect(x: 0, y: 0, width: 200, height: 150)

    /// By name.
    public let items: [ArtItem]
    /// Groups, each followed by what is within it.
    public let categories: [ArtCategory]
    private let files: [Data]
    /// The photos of the art CD, by their path in lower case.
    private let photos: [String: URL]
    public var hasPhotos: Bool { !photos.isEmpty }
    /// A copy made before Fanfold had borders lacks them.
    public var hasTrim: Bool { items.contains(where: \.isTrim) }

    public static let folder = URL.applicationSupportDirectory.appending(path: "Fanfold/Art", directoryHint: .isDirectory)

    static func collections(in folder: URL) -> [URL] {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return files.filter { ["grc", "brc", "lnc"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// The art CD's folder of photos: `PHOTOS2` there, `Photos` in our folder.
    private static func photoFolder(in folder: URL) -> URL? {
        func isPhotos(_ url: URL) -> Bool { ["photos2", "photos"].contains(url.lastPathComponent.lowercased()) && url.hasDirectoryPath }
        if isPhotos(folder) { return folder }
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) else { return nil }
        return all.lazy.compactMap { $0 as? URL }.first(where: isPhotos)
    }

    /// Copies the collections and the photos found anywhere in `sources`. What isn't there is kept from before, so the old app and its CD can
    /// be copied one after the other. The folder is replaced only once all is copied.
    public static func copy(from sources: [URL], to folder: URL = folder) throws {
        let manager = FileManager.default
        var found: [String: URL] = [:]
        for file in sources.flatMap(collections) { found[file.lastPathComponent] = found[file.lastPathComponent] ?? file }
        let photos = sources.lazy.compactMap(photoFolder).first
        guard !found.isEmpty || photos != nil else { throw Failure.noArt }
        for file in collections(in: folder) { found[file.lastPathComponent] = found[file.lastPathComponent] ?? file }
        try manager.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        let new = folder.deletingLastPathComponent().appending(path: "Art-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? manager.removeItem(at: new) }
        try manager.createDirectory(at: new, withIntermediateDirectories: false)
        for (name, file) in found { try manager.copyItem(at: file, to: new.appending(path: name)) }
        if let photos = photos ?? photoFolder(in: folder) {
            try manager.copyItem(at: photos, to: new.appending(path: "Photos", directoryHint: .isDirectory))
        }
        if manager.fileExists(atPath: folder.path) {
            _ = try manager.replaceItemAt(folder, withItemAt: new)
        } else {
            try manager.moveItem(at: new, to: folder)
        }
        Trace.art.log("\(found.count) collections, photos from \(photos?.path ?? "before, if any")")
    }

    /// Takes about a second; the pictures themselves are read when asked for. A collection that can't be read is skipped.
    public init(_ folder: URL = folder) throws {
        let sources = Self.collections(in: folder)
        guard !sources.isEmpty else { throw Failure.noArt }
        nonisolated(unsafe) var read = [(Data, PrintShopCollection)?](repeating: nil, count: sources.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: sources.count) { index in
            do {
                let data = try Data(contentsOf: sources[index], options: .mappedIfSafe), collection = try PrintShopCollection(data)
                lock.withLock { read[index] = (data, collection) }
            } catch {
                Trace.art.log("\(sources[index].lastPathComponent): \(error)")
            }
        }
        var items: [ArtItem] = [], names: [Int: String] = [:], files: [Data] = []
        for (source, result) in zip(sources, read) {
            guard let (data, collection) = result else { continue }
            names.merge(collection.categories) { first, _ in first }
            let prefix = source.deletingPathExtension().lastPathComponent
            let trim = ["brc": Kind.borders, "lnc": .lines][source.pathExtension.lowercased()]
            for item in collection.items {
                let category = [item.category / 100 * 100, item.category].compactMap { collection.categories[$0] }
                items.append(ArtItem(id: "\(prefix)/\(item.number)/\(item.form)/\(item.start)", name: item.name, category: item.category,
                                     keywords: item.keywords, kind: trim ?? (item.isPhoto ? .photos : .drawings), file: files.count, start: item.start, length: item.length,
                                     nameWords: Self.words(item.name), words: Self.words(([item.name] + category + item.keywords).joined(separator: " "))))
            }
            files.append(data)
        }
        self.items = items.sorted { a, b in
            let order = a.name.compare(b.name, options: [.caseInsensitive, .numeric])
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
        self.files = files
        var photos: [String: URL] = [:]
        if let root = Self.photoFolder(in: folder), let all = FileManager.default.enumerator(atPath: root.path) {
            for case let path as String in all { photos[path.lowercased()] = root.appending(path: path) }
        }
        self.photos = photos
        let used = Set(items.map(\.category)), groups = Set(used.map { $0 / 100 * 100 })
        categories = names.filter { used.contains($0.key) || groups.contains($0.key) }.map { ArtCategory(id: $0.key, name: $0.value) }
            .sorted { a, b in
                if a.group != b.group { return (names[a.group] ?? "", a.group) < (names[b.group] ?? "", b.group) }
                return a.isGroup != b.isGroup ? a.isGroup : (a.name, a.id) < (b.name, b.id)
            }
        Trace.art.log("\(items.count) items in \(files.count) collections")
    }

    /// Lower case without accents or punctuation, with a space before each word.
    static func words(_ text: String) -> String {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacing("'", with: "").replacing("’", with: "")
        return plain.split { !$0.isLetter && !$0.isNumber }.map { " " + $0 }.joined()
    }

    /// Items for which every word typed starts a word of the name, category or keywords; those with all of them in the name come first.
    public func search(_ text: String, category: Int? = nil, kind: Kind = .all) -> [ArtItem] {
        let typed = Self.words(text).split(separator: " ").map { " " + $0 }
        let isGroup = category.map { $0 % 100 == 0 } ?? false
        let found = items.filter { item in
            if let category, isGroup ? item.category / 100 * 100 != category : item.category != category { return false }
            if kind != .all, item.kind != kind { return false }
            return typed.allSatisfy { item.words.contains($0) }
        }
        guard !typed.isEmpty else { return found }
        let isNamed = { (item: ArtItem) in typed.allSatisfy { item.nameWords.contains($0) } }
        return found.filter(isNamed) + found.filter { !isNamed($0) }
    }

    private func data(_ item: ArtItem) throws -> Bytes {
        let file = files[item.file], start = file.startIndex + item.start
        return Bytes(Array(file[start..<(start + item.length)]))
    }

    /// What to put on a page for a border or line.
    public func decoration(_ item: ArtItem) throws -> Decoration {
        try PrintShopBorder(data(item), at: PrintShopBorder.inCollection).decoration(isLine: item.kind == .lines)
    }

    /// A small border or a short line, to drag to a page.
    public func clipping(_ item: ArtItem) throws -> Clipping {
        let decoration = try decoration(item), isLine = item.kind == .lines
        return Clipping(object: PageObject(frame: CGRect(x: 0, y: isLine ? 60 : 0, width: 200, height: isLine ? 30 : 150), content: decoration.content),
                        media: decoration.media)
    }

    private func sample(_ item: ArtItem) throws -> ProjectPackage {
        let clipping = try clipping(item)
        return ProjectPackage(project: Project(objects: [clipping.object]), media: clipping.media)
    }

    /// Whether only the small preview of a photo is here, which prints blurry.
    public func isPreview(_ item: ArtItem) -> Bool {
        item.isPhoto && photoFile(item) == nil
    }

    private func photoFile(_ item: ArtItem) -> URL? {
        (try? PrintShopCollection.photo(data(item)).path).flatMap { photos[$0.lowercased()] }
    }

    /// The type of file `picture` gives: pdf for a drawing, jpg or png for a photo.
    public func fileType(_ item: ArtItem) -> String {
        guard item.isPhoto else { return "pdf" }
        return photoFile(item)?.pathExtension.lowercased() == "png" ? "png" : "jpg"
    }

    /// The file to put on a page. A photo is the small preview if that is all we have.
    public func picture(_ item: ArtItem) throws -> (data: Data, type: String) {
        let data = try data(item)
        if item.isPhoto {
            if let file = photoFile(item) { return (try Data(contentsOf: file), fileType(item)) }
            return (Data(try PrintShopCollection.photo(data).preview.bytes), "jpg")
        }
        if item.isTrim { return (PageRenderer(try sample(item)).pdf(of: Self.sampleArea), "pdf") }
        return (try PrintShopArt(data.slice(36, data.count - 36)).pdf(scale: Self.usualScale), "pdf")
    }

    /// For the browser, no larger than `pixels` either way.
    public func thumbnail(_ item: ArtItem, pixels: Int) -> CGImage? {
        do {
            let data = try data(item)
            if item.isPhoto {
                guard let source = CGImageSourceCreateWithData(Data(try PrintShopCollection.photo(data).preview.bytes) as CFData, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                      kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary)
            }
            if item.isTrim { return PageRenderer(try sample(item)).image(of: Self.sampleArea, scale: Double(pixels) / Self.sampleArea.width) }
            let art = try PrintShopArt(data.slice(36, data.count - 36)), scale = Double(pixels) / max(art.size.width, art.size.height)
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: nil, width: max(Int(art.size.width * scale), 1), height: max(Int(art.size.height * scale), 1),
                                          bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            context.scaleBy(x: scale, y: scale)
            // Lines as they are against the drawing on the page.
            art.draw(in: context, scale: Self.usualScale)
            return context.makeImage()
        } catch {
            Trace.art.log("\(item.id): \(error)")
            return nil
        }
    }
}
