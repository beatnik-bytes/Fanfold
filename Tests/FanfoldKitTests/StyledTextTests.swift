import AppKit
import Testing
@testable import FanfoldKit

private let plain = TextStyle(size: 8)
private let loud = TextStyle(size: 12, bold: true, color: .red)
private let mixed = StyledText(pieces: [("Letter C\n", plain), ("Pictures", loud)])

@Test func editsKeepTheLooksOfTheRest() {
    var box = TextBox(mixed)
    box.text = "Letter CD\nPictures"
    #expect(box.runs == [StyleRun(length: 10, style: plain), StyleRun(length: 8, style: loud)])
    box.text = "Letter CD\nPictures!"
    #expect(box.runs.last == StyleRun(length: 9, style: loud))
    box.text = "Pictures!"
    #expect(box.runs == [StyleRun(length: 9, style: loud)])
    box.text = ""
    #expect(box.runs.isEmpty)
}

@Test func editsCountEmojiAsAppKitDoes() {
    var box = TextBox(mixed)
    box.text = "🎃 Letter C\nPictures"
    #expect(box.runs == [StyleRun(length: 12, style: plain), StyleRun(length: 8, style: loud)])
}

@Test func changingTheLookChangesOnlyWhatWasChanged() {
    var day = MonthCalendar.Day(mixed)
    day.style?.size = 16
    #expect(day.runs.map(\.style.size) == [16, 24])
    #expect(day.runs.map(\.style.bold) == [false, true])
    day.style?.color = .gray
    #expect(day.runs.map(\.style.color) == [.gray, .gray])
    day.style = nil
    #expect(day.runs.isEmpty)
}

@Test func piecesAreDrawnInTheirOwnLooks() {
    let text = TextLayout.attributed(mixed)
    let first = text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
    let last = text.attribute(.font, at: text.length - 1, effectiveRange: nil) as? NSFont
    #expect(first?.pointSize == 8 && last?.pointSize == 12)
    #expect(TextLayout.size(mixed, width: 500).height > TextLayout.size(mixed.text, plain, width: 500).height)
}

@Test func runsThatDoNotCoverTheTextAreIgnored() {
    #expect(StyledText("Hello", plain, runs: [StyleRun(length: 3, style: loud)]).runs.isEmpty)
}
