import FanfoldKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct FanfoldApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: ProjectFile()) { file in
            EditorView(package: file.$document.package, fileURL: file.fileURL)
        }
        .defaultSize(width: 1080, height: 820)
        .commands { EditorCommands() }
    }
}

extension UTType {
    /// Declared in Resources/Info.plist.
    static let fanfoldProject = UTType(exportedAs: "com.beatnik-bytes.fanfold.project")
}

struct ProjectFile: FileDocument {
    static let readableContentTypes = [UTType.fanfoldProject]

    var package = ProjectPackage()

    init() {}

    init(configuration: ReadConfiguration) throws {
        package = try ProjectPackage(fileWrapper: configuration.file)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try package.fileWrapper()
    }
}
