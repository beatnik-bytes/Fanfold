import Foundation

/// A `.printshop` document on disk: a folder holding `document.json` and `media/`.
public struct ProjectPackage: Equatable, Sendable {
    /// The newest `document.json` this app reads, and the one it writes.
    public static let formatVersion = 1

    public enum ReadError: LocalizedError, Equatable {
        case notAProject
        case madeByNewerVersion(Int)
        case damaged(String)

        public var errorDescription: String? {
            switch self {
            case .notAProject: "This isn’t a Printshop project: it has no document.json."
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
        Trace.document.log("read \(project.kind) \(project.paper) \(project.orientation), \(media.count) media")
    }

    public func fileWrapper() throws -> FileWrapper {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let json = try encoder.encode(Stored(formatVersion: Self.formatVersion, project: project))
        var files = ["document.json": FileWrapper(regularFileWithContents: json)]
        if !media.isEmpty {
            files["media"] = FileWrapper(directoryWithFileWrappers: media.mapValues(FileWrapper.init(regularFileWithContents:)))
        }
        Trace.document.log("write \(project.kind) \(project.paper) \(project.orientation), \(media.count) media")
        return FileWrapper(directoryWithFileWrappers: files)
    }
}
