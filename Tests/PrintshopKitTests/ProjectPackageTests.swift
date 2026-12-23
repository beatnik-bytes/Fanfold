import Foundation
import Testing
@testable import PrintshopKit

private func wrapper(json: String) -> FileWrapper {
    FileWrapper(directoryWithFileWrappers: ["document.json": FileWrapper(regularFileWithContents: Data(json.utf8))])
}

@Test func savedProjectReopensTheSame() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).printshop")
    defer { try? FileManager.default.removeItem(at: url) }
    let original = ProjectPackage(project: Project(kind: .calendar, paper: .a4, orientation: .wide),
                                  media: ["pumpkin.png": Data([1, 2, 3])])
    try original.fileWrapper().write(to: url, options: .atomic, originalContentsURL: nil)
    #expect(try ProjectPackage(fileWrapper: FileWrapper(url: url)) == original)
}

/// Files already saved must stay readable: this is version 1 as it was first written.
@Test func readsVersion1() throws {
    let json = #"{"formatVersion":1,"project":{"kind":"banner","orientation":"wide","paper":"letter"}}"#
    #expect(try ProjectPackage(fileWrapper: wrapper(json: json)).project
        == Project(kind: .banner, paper: .letter, orientation: .wide))
}

@Test func refusesNewerVersionEvenIfItsContentsAreUnknown() {
    #expect(throws: ProjectPackage.ReadError.madeByNewerVersion(2)) {
        try ProjectPackage(fileWrapper: wrapper(json: #"{"formatVersion":2,"project":{"kind":"hologram"}}"#))
    }
}

@Test func refusesOtherFoldersAndDamage() {
    #expect(throws: ProjectPackage.ReadError.notAProject) {
        try ProjectPackage(fileWrapper: FileWrapper(directoryWithFileWrappers: [:]))
    }
    #expect { try ProjectPackage(fileWrapper: wrapper(json: "{")) } throws: {
        if case ProjectPackage.ReadError.damaged = $0 { true } else { false }
    }
}

@Test func wideSheetsAreTurned() {
    #expect(Project(paper: .letter, orientation: .tall).sheetSize == CGSize(width: 612, height: 792))
    #expect(Project(paper: .letter, orientation: .wide).sheetSize == CGSize(width: 792, height: 612))
}

@Test func traceIsOffUnlessNamed() {
    #expect(Trace.topics(in: nil).isEmpty)
    #expect(Trace.topics(in: "nonsense").isEmpty)
    #expect(Trace.topics(in: "other, document") == [.document])
    #expect(Trace.topics(in: "all") == Set(Trace.allCases))
}
