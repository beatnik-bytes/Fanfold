import PrintshopKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct PrintshopApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: ProjectFile()) { file in
            EditorView(project: file.$document.package.project)
        }
        .defaultSize(width: 1000, height: 760)
    }
}

extension UTType {
    /// Declared in Resources/Info.plist.
    static let printshopProject = UTType(exportedAs: "com.beatnik-bytes.printshop.project")
}

struct ProjectFile: FileDocument {
    static let readableContentTypes = [UTType.printshopProject]

    var package = ProjectPackage()

    init() {}

    init(configuration: ReadConfiguration) throws {
        package = try ProjectPackage(fileWrapper: configuration.file)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try package.fileWrapper()
    }
}
