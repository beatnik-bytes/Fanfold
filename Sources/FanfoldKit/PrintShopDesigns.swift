import Foundation

/// The old app's ready-made projects, from one of its collections (`.rmc`). Each is a whole project file with a small picture of it.
public struct PrintShopDesigns: Sendable {
    public struct Design: Sendable {
        public let name: String
        /// The old app's numbers for what it is: a kind of project, and a category.
        public let numbers: [Int]
        /// Where its project file is in the collection's.
        public let start: Int
        public let length: Int
    }

    public let designs: [Design]

    public init(_ file: Data) throws {
        let contents = try PrintShopRecord(file: file).child("CONT"), names = try contents.child("NAMS").data
        designs = try contents.child("RMHD").children.compactMap { record in
            guard let project = record["PROJ"], record.data.count >= 16 else { return nil }
            let start = try record.data.long(0)
            guard start < names.count else { throw PrintShopRecord.Failure.damaged("no name at \(start)") }
            return Design(name: try names.string(start, names.count - start), numbers: try (2..<8).map { try record.data.short($0 * 2) },
                          start: project.start, length: project.data.count)
        }
    }

    /// The JPEG picture in a project file.
    public static func preview(_ project: Data) -> Data? {
        guard let data = try? PrintShopRecord(file: project)["TMBN"]?.data, data.count > 8 else { return nil }
        return Data(data.bytes[4...])
    }
}
