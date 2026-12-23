import Foundation
import Testing
@testable import FanfoldKit

private func wrapper(json: String) -> FileWrapper {
    FileWrapper(directoryWithFileWrappers: ["document.json": FileWrapper(regularFileWithContents: Data(json.utf8))])
}

@Test func savedProjectReopensTheSame() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).fanfold")
    defer { try? FileManager.default.removeItem(at: url) }
    var calendar = MonthCalendar(year: 2026, month: 10, firstWeekday: 2)
    calendar[day: "2026-10-31"] = .init(text: "Fall party", style: TextStyle(color: .red), fill: .paleGray)
    let project = Project(kind: .calendar, paper: .a4, orientation: .wide, objects: [
        PageObject(frame: CGRect(x: 1, y: 2, width: 300, height: 400), content: .calendar(calendar)),
        PageObject(frame: CGRect(x: 5, y: 6, width: 70, height: 80), rotation: 15, opacity: 0.5,
                   content: .text(TextBox(text: "Closed", vertical: .middle, fill: .white, border: .black))),
        PageObject(frame: CGRect(x: 9, y: 9, width: 90, height: 90), content: .picture(Picture(media: "pumpkin.png"))),
    ])
    let original = ProjectPackage(project: project, media: ["pumpkin.png": Data([1, 2, 3])])
    try original.fileWrapper().write(to: url, options: .atomic, originalContentsURL: nil)
    #expect(try ProjectPackage(fileWrapper: FileWrapper(url: url)) == original)
}

/// Files already saved must stay readable: this is version 1 as it was first written.
@Test func readsVersion1() throws {
    let json = #"{"formatVersion":1,"project":{"kind":"banner","orientation":"wide","paper":"letter"}}"#
    #expect(try ProjectPackage(fileWrapper: wrapper(json: json)).project
        == Project(kind: .banner, paper: .letter, orientation: .wide))
}

@Test func picturesNoLongerOnThePageAreNotSaved() throws {
    let files = try ProjectPackage(media: ["gone.png": Data([1])]).fileWrapper().fileWrappers
    #expect(files?.keys.sorted() == ["document.json"])
}

@Test func refusesNewerVersionEvenIfItsContentsAreUnknown() {
    #expect(throws: ProjectPackage.ReadError.madeByNewerVersion(3)) {
        try ProjectPackage(fileWrapper: wrapper(json: #"{"formatVersion":3,"project":{"kind":"hologram"}}"#))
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
