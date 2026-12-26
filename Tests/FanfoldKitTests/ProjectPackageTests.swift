import Foundation
import Testing
@testable import FanfoldKit

private func wrapper(json: String) -> FileWrapper {
    FileWrapper(directoryWithFileWrappers: ["document.json": FileWrapper(regularFileWithContents: Data(json.utf8))])
}

@Test func savedProjectReopensTheSame() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).fanfold")
    defer { try? FileManager.default.removeItem(at: url) }
    var calendar = CalendarGrid(year: 2026, month: 10, firstWeekday: 2)
    calendar[day: "2026-10-31"] = .init(text: "Fall party", style: TextStyle(color: .red), fill: .paleGray)
    calendar[day: "2026-10-30"] = .init(StyledText(pieces: [("Letter F\n", TextStyle(size: 8)), ("Party", TextStyle(size: 12, bold: true))]))
    (calendar.lineWidth, calendar.sundayNameColor, calendar.alwaysSixWeeks) = (2, .gray, true)
    (calendar.span, calendar.day, calendar.monthStyle.size) = (.week, 28, 17)
    calendar.setHours(from: 6, to: 21)
    calendar.usesTwentyFourHours = true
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

/// Version 2 had one look per text, and none of the settings that came with old projects.
@Test func readsVersion2() throws {
    let style = ##"{"alignment":"left","bold":false,"color":"#000000FF","family":"Helvetica Neue","italic":false,"size":24}"##
    let json = """
        {"formatVersion":2,"project":{"kind":"calendar","orientation":"tall","paper":"letter","objects":[
        {"id":"6F1C9A52-6C0B-4B0B-9C86-0A6A0F0B7A11","frame":[[1,2],[300,400]],"opacity":1,"rotation":0,"content":{"text":
        {"text":"Closed","style":\(style),"vertical":"middle","border":"#000000FF"}}},
        {"id":"6F1C9A52-6C0B-4B0B-9C86-0A6A0F0B7A12","frame":[[1,2],[300,400]],"opacity":1,"rotation":0,"content":{"calendar":
        {"year":2026,"month":10,"firstWeekday":1,"showsTitle":true,"showsNeighborDays":true,"titleStyle":\(style),"weekdayStyle":\(style),
        "numberStyle":\(style),"noteStyle":\(style),"sundayColor":"#DC281EFF","lineColor":"#000000FF",
        "days":{"2026-10-31":{"text":"Party"}}}}}]}}
        """
    let objects = try ProjectPackage(fileWrapper: wrapper(json: json)).project.objects
    #expect(objects.first?.content == .text(TextBox(text: "Closed", style: TextStyle(), vertical: .middle, border: .black)))
    guard case .calendar(let calendar) = objects.last?.content else { throw CancellationError() }
    #expect(calendar[day: "2026-10-31"].text == "Party")
    #expect(calendar.span == .month && calendar.day == 1 && calendar.firstHour == 8 && calendar.lastHour == 18 && calendar.lineWidth == 1 && !calendar.alwaysSixWeeks && !calendar.writesInNeighborDays && !calendar.framesWeekdays)
}

@Test func picturesNoLongerOnThePageAreNotSaved() throws {
    let files = try ProjectPackage(media: ["gone.png": Data([1])]).fileWrapper().fileWrappers
    #expect(files?.keys.sorted() == ["document.json"])
}

@Test func refusesNewerVersionEvenIfItsContentsAreUnknown() {
    #expect(throws: ProjectPackage.ReadError.madeByNewerVersion(ProjectPackage.formatVersion + 1)) {
        try ProjectPackage(fileWrapper: wrapper(json: "{\"formatVersion\":\(ProjectPackage.formatVersion + 1),\"project\":{\"kind\":\"hologram\"}}"))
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
