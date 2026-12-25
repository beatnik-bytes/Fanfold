import Foundation

/// The photos of the old app's art CD. Its projects and collections name them by their path there, whose case differs from the files'.
public struct PhotoFolder: Sendable {
    /// By path in lower case, with slashes.
    private let files: [String: URL]
    public var isEmpty: Bool { files.isEmpty }

    /// None.
    public init() { files = [:] }

    /// Those found anywhere in a folder, which takes a moment.
    public init(in folder: URL) {
        var files: [String: URL] = [:]
        if let root = Self.root(in: folder), let all = FileManager.default.enumerator(atPath: root.path) {
            for case let path as String in all { files[path.lowercased()] = root.appending(path: path) }
        }
        self.files = files
    }

    /// `PHOTOS2` on the art CD, `Photos` in our folder.
    static func root(in folder: URL) -> URL? {
        func isPhotos(_ url: URL) -> Bool { ["photos2", "photos"].contains(url.lastPathComponent.lowercased()) && url.hasDirectoryPath }
        if isPhotos(folder) { return folder }
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) else { return nil }
        return all.lazy.compactMap { $0 as? URL }.first(where: isPhotos)
    }

    /// `path` may have backslashes, as on Windows. Only files found in the folder are ever given.
    public func file(_ path: String) -> URL? { files[path.replacing("\\", with: "/").lowercased()] }
}
