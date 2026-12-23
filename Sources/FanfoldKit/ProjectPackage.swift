import Foundation

/// A `.fanfold` document on disk: a folder holding `document.json` and `media/`.
public struct ProjectPackage: Equatable, Sendable {
    /// The newest `document.json` this app reads, and the one it writes.
    public static let formatVersion = 2

    public enum ReadError: LocalizedError, Equatable {
        case notAProject
        case madeByNewerVersion(Int)
        case damaged(String)

        public var errorDescription: String? {
            switch self {
            case .notAProject: "This isn’t a Fanfold project: it has no document.json."
            case .madeByNewerVersion: "This project was made by a newer version of the app."
            case .damaged(let detail): "This project is damaged and can’t be read. (\(detail))"
            }
        }
    }

    public var project: Project
    /// The pictures the project uses, by file name.
    public var media: [String: Data]

    public init(project: Project = Project(), media: [String: Data] = [:]) {
        self.project = project
        self.media = media
    }

    private struct Version: Decodable { var formatVersion: Int }
    private struct Stored: Codable { var formatVersion: Int; var project: Project }

    public init(fileWrapper: FileWrapper) throws {
        guard fileWrapper.isDirectory, let files = fileWrapper.fileWrappers,
              let json = files["document.json"]?.regularFileContents
        else { throw ReadError.notAProject }
        do {
            // The version first: a newer file may not decode as today's Project.
            let version = try JSONDecoder().decode(Version.self, from: json).formatVersion
            guard version <= Self.formatVersion else { throw ReadError.madeByNewerVersion(version) }
            project = try JSONDecoder().decode(Stored.self, from: json).project
        } catch let error as DecodingError {
            throw ReadError.damaged(String(describing: error))
        }
        media = (files["media"]?.fileWrappers ?? [:]).compactMapValues(\.regularFileContents)
        Trace.document.log("read \(project.kind) \(project.paper) \(project.orientation), \(project.objects.count) objects, \(media.count) media")
    }

    public func fileWrapper() throws -> FileWrapper {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let json = try encoder.encode(Stored(formatVersion: Self.formatVersion, project: project))
        var files = ["document.json": FileWrapper(regularFileWithContents: json)]
        // Pictures taken off the page stay in memory for undo, but not in the file.
        let used = project.objects.compactMap { if case .picture(let picture) = $0.content { picture.media } else { nil } }
        let media = media.filter { used.contains($0.key) }
        if !media.isEmpty {
            files["media"] = FileWrapper(directoryWithFileWrappers: media.mapValues(FileWrapper.init(regularFileWithContents:)))
        }
        Trace.document.log("write \(project.kind) \(project.paper) \(project.orientation), \(project.objects.count) objects, \(media.count) media")
        return FileWrapper(directoryWithFileWrappers: files)
    }
}
