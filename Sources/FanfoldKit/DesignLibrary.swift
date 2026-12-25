import CoreGraphics
import Foundation
import ImageIO

/// The old app's ready-made projects of the kinds that Fanfold makes, from the copy of its collections. (The others are labels, envelopes,
/// CD covers and the like.)
public final class DesignLibrary: Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case card, sign, banner, calendar, certificate, letterhead

        /// By the old app's numbers for its kinds of project. Its embossed cards are ordinary ones whose words stand out.
        public init?(number: Int) {
            switch number {
            case 0: self = .sign
            case 1: self = .certificate
            case 2: self = .letterhead
            case 4: self = .calendar
            case 7...14, 111, 112: self = .card
            case 21: self = .banner
            default: return nil
            }
        }
    }

    public struct Design: Identifiable, Hashable, Sendable {
        public let id: String
        public let name: String
        public let kind: Kind
        fileprivate let file: Int
        fileprivate let start: Int
        fileprivate let length: Int
        fileprivate let words: String
    }

    /// By name.
    public let designs: [Design]
    private let files: [Data]
    private let photos: PhotoFolder

    static func collections(in folder: URL) -> [URL] {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return files.filter { $0.pathExtension.lowercased() == "rmc" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Whether a collection has any designs for us; many have only CD covers.
    static func isUseful(_ file: URL) -> Bool {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe), let designs = try? PrintShopDesigns(data).designs else { return false }
        return designs.contains { Kind(number: $0.kindNumber) != nil }
    }

    /// Takes a few seconds. A collection that can't be read is skipped; `designs` is empty if none were copied.
    public init(_ folder: URL = ArtLibrary.folder) {
        let sources = Self.collections(in: folder)
        nonisolated(unsafe) var read = [(Data, PrintShopDesigns)?](repeating: nil, count: sources.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: sources.count) { index in
            do {
                let data = try Data(contentsOf: sources[index], options: .mappedIfSafe), designs = try PrintShopDesigns(data)
                lock.withLock { read[index] = (data, designs) }
            } catch {
                Trace.art.log("\(sources[index].lastPathComponent): \(error)")
            }
        }
        var designs: [Design] = [], files: [Data] = []
        for (source, result) in zip(sources, read) {
            guard let (data, collection) = result else { continue }
            for design in collection.designs {
                guard let kind = Kind(number: design.kindNumber) else { continue }
                designs.append(Design(id: "\(source.lastPathComponent)/\(design.start)", name: design.name, kind: kind, file: files.count,
                                      start: design.start, length: design.length, words: ArtLibrary.words(design.name)))
            }
            files.append(data)
        }
        self.designs = designs.sorted { a, b in
            let order = a.name.compare(b.name, options: [.caseInsensitive, .numeric])
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
        self.files = files
        photos = PhotoFolder(in: folder)
        Trace.art.log("\(designs.count) designs in \(files.count) collections")
    }

    /// Those with a word in their name that starts with each word typed.
    public func search(_ text: String, kind: Kind? = nil) -> [Design] {
        let typed = ArtLibrary.words(text).split(separator: " ").map { " " + $0 }
        return designs.filter { design in (kind == nil || design.kind == kind) && typed.allSatisfy { design.words.contains($0) } }
    }

    private func data(_ design: Design) -> Data {
        let file = files[design.file], start = file.startIndex + design.start
        return Data(file[start..<(start + design.length)])
    }

    /// The old app's own small picture of it.
    public func preview(_ design: Design) -> CGImage? {
        guard let jpeg = PrintShopDesigns.preview(data(design)), let source = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    public func project(_ design: Design) throws -> PrintShopImport { try PrintShopImport(data(design), photos: photos) }
}

private extension PrintShopDesigns.Design {
    var kindNumber: Int { numbers[2] }
}
