import FanfoldKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct FanfoldApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: ProjectFile()) { file in
            EditorView(package: file.$document.package, fileURL: file.fileURL, imported: file.document.imported)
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
    /// Where a project just imported came from; not saved.
    var imported: Imported?

    init() {}

    init(_ imported: PrintShopImport, name: String) {
        package = imported.package
        self.imported = Imported(name: name, notes: imported.notes)
    }

    init(configuration: ReadConfiguration) throws {
        package = try ProjectPackage(fileWrapper: configuration.file)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try package.fileWrapper()
    }
}
