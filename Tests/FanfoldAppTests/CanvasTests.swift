import AppKit
import FanfoldKit
import SwiftUI
import XCTest
@testable import FanfoldApp

/// A canvas in a window that is never shown, worked with real events.
@MainActor
private final class Bench {
    let state = EditorState()
    var saved: ProjectPackage
    let window: NSWindow
    let canvas: CanvasView

    init(_ package: ProjectPackage) {
        _ = NSApplication.shared
        saved = package
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 700, height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        canvas = CanvasView(package: package, state: state) { _ in }
        window.contentView = CanvasScrollView(canvas: canvas)
        canvas.edit = { [unowned self] change in change(&saved) }
        window.layoutIfNeeded()
    }

    func mouse(_ type: NSEvent.EventType, _ point: CGPoint, clicks: Int = 1, _ modifiers: NSEvent.ModifierFlags = []) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: canvas.convert(point, to: nil), modifierFlags: modifiers,
                                                    timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                    clickCount: clicks, pressure: 1))
        switch type {
        case .leftMouseDown: canvas.mouseDown(with: event)
        case .leftMouseDragged: canvas.mouseDragged(with: event)
        default: canvas.mouseUp(with: event)
        }
    }

    func click(_ point: CGPoint, clicks: Int = 1) throws {
        try mouse(.leftMouseDown, point, clicks: clicks)
        try mouse(.leftMouseUp, point, clicks: clicks)
    }

    func drag(from start: CGPoint, to end: CGPoint, _ modifiers: NSEvent.ModifierFlags = []) throws {
        try mouse(.leftMouseDown, start, modifiers)
        try mouse(.leftMouseDragged, end, modifiers)
        try mouse(.leftMouseUp, end, modifiers)
    }

    func key(_ characters: String, code: UInt16 = 0) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                  windowNumber: window.windowNumber, context: nil, characters: characters,
                                                  charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
        window.firstResponder?.keyDown(with: event)
    }
}

/// `NSPasteboard.withUniqueName` names them by the clock, and two test runs at once can get the same one.
private func ownPasteboard() -> NSPasteboard { NSPasteboard(name: .init("fanfold-test-\(UUID().uuidString)")) }

@MainActor
private func october() throws -> (bench: Bench, id: UUID, day: (Int) -> CGPoint) {
    let project = Project.calendar(year: 2026, month: 10)
    let object = try XCTUnwrap(project.objects.first)
    let layout = CalendarLayout(CalendarGrid(year: 2026, month: 10), in: object.frame)
    return (Bench(ProjectPackage(project: project)), object.id, { number in
        let day = layout.days.first { $0.cell.isInMonth && $0.cell.day == number }?.frame ?? .zero
        return CGPoint(x: day.midX, y: day.midY)
    })
}

private let square = PageObject(frame: CGRect(x: 100, y: 150, width: 80, height: 60), content: .text(TextBox(text: "Hi", fill: .red)))

private func near(_ a: CGPoint?, _ b: CGPoint) -> Bool { a.map { hypot($0.x - b.x, $0.y - b.y) < 0.001 } ?? false }

/// XCTest, not Swift Testing: key events can stop the main run loop, and Swift Testing's runner then quits with success partway
/// through, hiding failures.
@MainActor
final class CanvasTests: XCTestCase {
    func testDroppingAPhoto() throws {
        let bench = Bench(ProjectPackage())
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
        let pasteboard = ownPasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setData(image.representation(using: .jpeg, properties: [:]), forType: CanvasView.jpeg)
        XCTAssertTrue(bench.canvas.registeredDraggedTypes.contains(CanvasView.jpeg))
        XCTAssertTrue(bench.canvas.insert(from: pasteboard, at: CGPoint(x: 100, y: 200)))
        XCTAssertEqual(bench.saved.project.objects.first?.frame.center, CGPoint(x: 100, y: 200))
        XCTAssertEqual(bench.saved.media.keys.first?.hasSuffix(".jpg"), true)
    }

    func testArrowsInAWeekADayAndAYear() throws {
        let calendar = CalendarGrid(.week, year: 2026, month: 10, day: 14)
        let bench = Bench(ProjectPackage(project: .calendar(calendar)))
        let object = try XCTUnwrap(bench.saved.project.objects.first)
        try bench.click(CalendarLayout(calendar, in: object.frame).days[3].frame.center)
        XCTAssertEqual(bench.state.day, "2026-10-14")
        // Down is the next day, where a month has the next week.
        try bench.key("\u{F701}", code: 125)
        XCTAssertEqual(bench.state.day, "2026-10-15")
        try bench.key("x")
        XCTAssertEqual(bench.state.editing, .day(object.id, "2026-10-15"))
        bench.canvas.stopEditing()
        // In a day, down is the next hour.
        func show(_ span: CalendarGrid.Span) {
            bench.canvas.edit { package in
                guard case .calendar(var calendar) = package[object.id]?.content else { return }
                calendar.span = span
                package[object.id]?.content = .calendar(calendar)
            }
            bench.canvas.package = bench.saved
            bench.canvas.update()
        }
        show(.day)
        bench.state.day = "2026-10-14"
        try bench.key("\u{F701}", code: 125)
        XCTAssertEqual(bench.state.day, "2026-10-14T08")
        try bench.key("z")
        XCTAssertEqual(bench.state.editing, .day(object.id, "2026-10-14T08"))
        bench.canvas.stopEditing()
        // A year has no days to write in, also not the one chosen before: arrows move it as a whole.
        show(.year)
        try bench.key("y")
        XCTAssertNil(bench.state.editing)
        try bench.key("\u{F701}", code: 125)
        XCTAssertEqual(bench.saved.project.objects.first?.frame.minY, object.frame.minY + 1)
    }

    func testAPictureDroppedOnADayFitsIt() throws {
        let (bench, id, day) = try october()
        let context = try XCTUnwrap(CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let pasteboard = ownPasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setData(NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage())).representation(using: .png, properties: [:]), forType: .png)
        XCTAssertTrue(bench.canvas.insert(from: pasteboard, at: day(14)))
        let frame = try XCTUnwrap(bench.saved.project.objects.last).frame, calendar = try XCTUnwrap(bench.saved[id])
        XCTAssertLessThan(frame.width, calendar.frame.width / 7)
        XCTAssertEqual(frame.width, frame.height * 2, accuracy: 0.01)
        XCTAssertEqual(frame.midX, day(14).x, accuracy: 0.01)
    }

    func testPartsOfACard() throws {
        let bench = Bench(ProjectPackage(project: .card(.quarter, greeting: .birthday)))
        let front = try XCTUnwrap(bench.saved.objects(on: .front).first), inside = try XCTUnwrap(bench.saved.objects(on: .inside).first)
        XCTAssertEqual(bench.canvas.frame.width, 306 + 2 * CanvasView.desk)
        try bench.click(front.frame.center)
        XCTAssertEqual(bench.state.selection, front.id)
        bench.state.show(.inside)
        bench.canvas.update()
        XCTAssertNil(bench.state.selection)
        XCTAssertEqual(bench.canvas.frame.width, 612 + 2 * CanvasView.desk)
        // The front is not there to click, also where it would be.
        try bench.click(front.frame.center)
        XCTAssertNil(bench.state.selection)
        try bench.click(inside.frame.center)
        XCTAssertEqual(bench.state.selection, inside.id)
        // What is dropped stays on this part, and a drag snaps to the middle of the half.
        let pasteboard = ownPasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("Love, Grandma", forType: .string)
        XCTAssertTrue(bench.canvas.insert(from: pasteboard, at: CGPoint(x: 150, y: 80)))
        let added = try XCTUnwrap(bench.saved.objects(on: .inside).last)
        XCTAssertEqual(bench.saved.objects(on: .inside).count, 2)
        try bench.drag(from: added.frame.center, to: CGPoint(x: 155, y: 120))
        XCTAssertEqual(try XCTUnwrap(bench.saved[added.id]).frame.midX, 153)
        try bench.key("\t", code: 48)
        XCTAssertEqual(bench.state.selection, inside.id)
    }

    func testSheetsAreOnlyForCardsAndBanners() throws {
        for (project, hasSheets) in [(Project(), false), (.banner("Hi"), true), (.card(), true)] {
            let state = EditorState()
            var package = ProjectPackage(project: project)
            let editor = Editor(package: Binding { package } set: { package = $0 }, state: state, title: "Test")
            editor.show(nil)
            XCTAssertEqual(state.showsSheets, hasSheets)
            // Something new goes on the page, and the page is shown.
            editor.addText()
            XCTAssertFalse(state.showsSheets)
            editor.show(.back)
            XCTAssertEqual(state.panel, project.kind == .card ? .back : .front)
        }
    }

    func testTypingAHeadline() throws {
        var package = ProjectPackage()
        let id = package.addHeadline(Headline(text: "Sale", shape: .arch))
        let bench = Bench(package)
        let middle = try XCTUnwrap(package[id]).frame.center
        try bench.click(middle, clicks: 2)
        let view = try XCTUnwrap(bench.canvas.textView)
        view.insertText("Bake Sale\nToday", replacementRange: NSRange(location: 0, length: 4))
        try bench.click(CGPoint(x: 5, y: 700))
        XCTAssertNil(bench.canvas.textView)
        guard case .headline(let headline) = bench.saved[id]?.content else { return XCTFail("no headline") }
        XCTAssertEqual(headline.text, "Bake Sale\nToday")
        XCTAssertEqual(headline.shape, .arch)
        // More words than there were get smaller at once, not only when saved.
        try bench.click(middle, clicks: 2)
        let again = try XCTUnwrap(bench.canvas.textView)
        again.insertText("Bake Sale on Saturday Morning", replacementRange: NSRange(location: 0, length: 15))
        let layout = try XCTUnwrap(again.layoutManager), container = try XCTUnwrap(again.textContainer)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        XCTAssertLessThanOrEqual(used.height + again.textContainerInset.height, again.frame.height + 1)
        XCTAssertLessThan(used.height, try XCTUnwrap(again.font).pointSize * 2)
        try bench.click(CGPoint(x: 5, y: 700))
        // Emptied, it goes away.
        try bench.click(middle, clicks: 2)
        bench.canvas.textView?.insertText("", replacementRange: NSRange(location: 0, length: 29))
        try bench.click(CGPoint(x: 5, y: 700))
        XCTAssertNil(bench.saved[id])
    }

    func testTypingInMixedTextKeepsItsLooks() throws {
        let (plain, loud) = (TextStyle(size: 12), TextStyle(size: 18, bold: true, color: .red))
        let box = TextBox(StyledText(pieces: [("Letter C\n", plain), ("Pictures", loud)]))
        let object = PageObject(frame: CGRect(x: 100, y: 150, width: 200, height: 90), content: .text(box))
        let bench = Bench(ProjectPackage(project: Project(objects: [object])))
        try bench.click(CGPoint(x: 200, y: 190), clicks: 2)
        let view = try XCTUnwrap(bench.canvas.textView)
        func size(at index: Int) -> CGFloat? { (view.textStorage?.attribute(.font, at: index, effectiveRange: nil) as? NSFont)?.pointSize }
        XCTAssertEqual(size(at: 0), 12)
        view.insertText("!", replacementRange: NSRange(location: view.string.utf16.count, length: 0))
        XCTAssertEqual(size(at: view.string.utf16.count - 1), 18)
        view.insertText("D", replacementRange: NSRange(location: 8, length: 0))
        XCTAssertEqual(size(at: 8), 12)
        bench.canvas.stopEditing()
        guard case .text(let saved)? = bench.saved[object.id]?.content else { return XCTFail("no text") }
        XCTAssertEqual(saved.text, "Letter CD\nPictures!")
        XCTAssertEqual(saved.runs, [StyleRun(length: 10, style: plain), StyleRun(length: 9, style: loud)])
    }

    func testTypingInDaysAndTabbingOn() throws {
        let (bench, id, day) = try october()
        try bench.click(day(14), clicks: 2)
        let view = try XCTUnwrap(bench.canvas.textView)
        // Typed where it is printed.
        XCTAssertTrue(bench.canvas.convert(view.bounds, from: view).contains(day(14)))
        view.insertText("Field trip", replacementRange: view.selectedRange())
        try bench.key("\t", code: 48)
        XCTAssertTrue(bench.saved.text(of: .day(id, "2026-10-14")) == "Field trip")
        XCTAssertTrue(bench.state.editing == .day(id, "2026-10-15"))
        bench.canvas.textView?.insertText("Pictures", replacementRange: NSRange(location: 0, length: 0))
        try bench.key("\u{1b}", code: 53)
        XCTAssertTrue(bench.canvas.textView == nil)
        XCTAssertTrue(bench.saved.text(of: .day(id, "2026-10-15")) == "Pictures")
    }

    func testTypingWithADayChosenStartsWriting() throws {
        let (bench, id, day) = try october()
        try bench.click(day(3))
        XCTAssertTrue(bench.state.day == "2026-10-03" && bench.canvas.textView == nil)
        try bench.key("X")
        bench.canvas.stopEditing()
        XCTAssertTrue(bench.saved.text(of: .day(id, "2026-10-03")) == "X")
    }

    func testTypingReachesTheProjectBeforeSaving() throws {
        let (bench, id, day) = try october()
        try bench.click(day(14), clicks: 2)
        bench.canvas.textView?.insertText("Field trip", replacementRange: NSRange(location: 0, length: 0))
        XCTAssertTrue(bench.saved.text(of: .day(id, "2026-10-14"))?.isEmpty == true)
        let save = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                                 windowNumber: bench.window.windowNumber, context: nil, characters: "s",
                                                 charactersIgnoringModifiers: "s", isARepeat: false, keyCode: 1))
        NSApp.postEvent(save, atStart: true)
        if let event = NSApp.nextEvent(matching: .keyDown, until: .now + 2, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
        XCTAssertTrue(bench.saved.text(of: .day(id, "2026-10-14")) == "Field trip")
    }

    func testUndoReachesTheTextBeingTyped() throws {
        let (bench, _, day) = try october()
        let before = bench.saved
        try bench.click(day(14), clicks: 2)
        bench.canvas.textView?.insertText("Oops", replacementRange: NSRange(location: 0, length: 0))
        bench.canvas.saveText()
        bench.canvas.package = before
        bench.canvas.update()
        XCTAssertTrue(bench.canvas.textView?.string.isEmpty == true)
    }

    func testDeleteEmptiesADayButKeepsTheMonth() throws {
        let (bench, id, day) = try october()
        bench.canvas.package.setText("Closed", of: .day(id, "2026-10-14"))
        try bench.click(day(14))
        bench.canvas.delete(nil)
        XCTAssertTrue(bench.saved.text(of: .day(id, "2026-10-14"))?.isEmpty == true)
        bench.canvas.delete(nil)
        XCTAssertTrue(bench.saved[id] != nil)
    }

    func testDraggingADayDoesNotMoveTheMonth() throws {
        let (bench, _, day) = try october()
        let before = bench.saved
        try bench.drag(from: day(14), to: day(20))
        XCTAssertTrue(bench.saved == before)
    }

    func testDraggingMovesOnceAndSnaps() throws {
        let bench = Bench(ProjectPackage(project: Project(objects: [square])))
        var changes = 0
        let save = bench.canvas.edit
        bench.canvas.edit = { changes += 1; save($0) }
        try bench.drag(from: CGPoint(x: 140, y: 170), to: CGPoint(x: 141, y: 171))
        XCTAssertTrue(changes == 0)
        // 62 left would be 38 from the edge: it sticks to the margin at 36.
        try bench.drag(from: CGPoint(x: 140, y: 170), to: CGPoint(x: 78, y: 290))
        XCTAssertTrue(changes == 1)
        XCTAssertTrue(near(bench.saved[square.id]?.frame.origin, CGPoint(x: 36, y: 270)))
        try bench.drag(from: CGPoint(x: 60, y: 300), to: CGPoint(x: 62, y: 310), .command)
        XCTAssertTrue(near(bench.saved[square.id]?.frame.origin, CGPoint(x: 38, y: 280)))
    }

    func testSeveralAreChosenMovedAndDeleted() throws {
        func box(_ x: Double, _ y: Double) -> PageObject { PageObject(frame: CGRect(x: x, y: y, width: 40, height: 40), content: .text(TextBox(text: "a", fill: .red))) }
        let objects = [box(100, 100), box(200, 100), box(100, 300)], ids = objects.map(\.id)
        let bench = Bench(ProjectPackage(project: Project(objects: objects)))
        func frames() -> [CGPoint] { bench.saved.project.objects.map { CGPoint(x: $0.frame.minX.rounded(), y: $0.frame.minY.rounded()) } }
        // A box around the first two, starting on the empty page.
        try bench.drag(from: CGPoint(x: 80, y: 80), to: CGPoint(x: 260, y: 160))
        XCTAssertEqual(bench.state.chosen, Array(ids[..<2]))
        XCTAssertNil(bench.state.selection)
        try bench.drag(from: CGPoint(x: 120, y: 120), to: CGPoint(x: 127, y: 133), .command)
        XCTAssertEqual(frames(), [CGPoint(x: 107, y: 113), CGPoint(x: 207, y: 113), CGPoint(x: 100, y: 300)])
        XCTAssertEqual(bench.state.chosen, Array(ids[..<2]))
        // A plain click chooses the one; Shift adds and takes away.
        try bench.click(CGPoint(x: 120, y: 120))
        XCTAssertEqual(bench.state.chosen, [ids[0]])
        try bench.mouse(.leftMouseDown, CGPoint(x: 120, y: 320), .shift)
        try bench.mouse(.leftMouseUp, CGPoint(x: 120, y: 320), .shift)
        XCTAssertEqual(bench.state.chosen, [ids[0], ids[2]])
        try bench.key(String(UnicodeScalar(NSRightArrowFunctionKey)!), code: 124)
        XCTAssertEqual(frames(), [CGPoint(x: 108, y: 113), CGPoint(x: 207, y: 113), CGPoint(x: 101, y: 300)])
        bench.canvas.delete(nil)
        XCTAssertEqual(bench.saved.project.objects.map(\.id), [ids[1]])
        bench.canvas.selectAll(nil)
        XCTAssertEqual(bench.state.chosen, [ids[1]])
    }

    func testAGroupIsChosenWholeAndOpensWithADoubleClick() throws {
        func box(_ x: Double) -> PageObject { PageObject(frame: CGRect(x: x, y: 100, width: 40, height: 40), content: .text(TextBox(text: "a", fill: .red))) }
        let objects = [box(100), box(200), box(300)], ids = objects.map(\.id)
        var package = ProjectPackage(project: Project(objects: objects))
        package.group(Array(ids[..<2]))
        let bench = Bench(package)
        try bench.drag(from: CGPoint(x: 120, y: 120), to: CGPoint(x: 120, y: 220), .command)
        XCTAssertEqual(bench.state.chosen, Array(ids[..<2]))
        XCTAssertEqual(bench.saved.project.objects.map { $0.frame.minY.rounded() }, [200, 200, 100])
        try bench.click(CGPoint(x: 220, y: 220), clicks: 2)
        XCTAssertEqual(bench.state.editing, .box(ids[1]))
        bench.canvas.stopEditing()
        // Now that one moves alone.
        try bench.drag(from: CGPoint(x: 220, y: 220), to: CGPoint(x: 220, y: 320), .command)
        XCTAssertEqual(bench.saved.project.objects.map { $0.frame.minY.rounded() }, [200, 300, 100])
    }

    func testQuotesGoAtTheCursorOrInTheChosenBoxOrInANewOne() throws {
        let bench = Bench(ProjectPackage(project: Project(objects: [square])))
        let editor = Editor(package: Binding { bench.saved } set: { bench.saved = $0; bench.canvas.package = $0 }, state: bench.state, title: "Test")
        bench.canvas.editor = editor
        XCTAssertNil(editor.quotePlace)
        try bench.click(square.frame.center, clicks: 2)
        XCTAssertEqual(editor.quotePlace, .cursor)
        bench.canvas.textView?.setSelectedRange(NSRange(location: 1, length: 0))
        bench.canvas.type("a\nb")
        XCTAssertEqual(bench.saved.text(of: .box(square.id)), "Ha\nbi")
        bench.canvas.stopEditing()
        XCTAssertEqual(editor.quotePlace, .selection)
        editor.addQuote(String(repeating: "Long words. ", count: 20), at: .selection)
        XCTAssertEqual(bench.saved[square.id].map { $0.frame.height > 100 }, true)
        editor.addQuote("New", at: nil)
        XCTAssertEqual(bench.saved.project.objects.count, 2)
        XCTAssertEqual(bench.state.selection, bench.saved.project.objects.last?.id)
    }

    func testALongQuoteAtTheCursorStaysOnThePage() throws {
        let bench = Bench(ProjectPackage())
        bench.canvas.edit = { [unowned bench] change in change(&bench.saved); bench.canvas.package = bench.saved }
        let id = bench.saved.addText()
        bench.canvas.package = bench.saved
        bench.state.select(id)
        bench.state.editing = .box(id)
        bench.canvas.update()
        bench.canvas.type(String(repeating: "Long words. ", count: 120))
        bench.canvas.stopEditing()
        let page = CGRect(x: 0, y: 0, width: 612, height: 792), object = try XCTUnwrap(bench.saved[id])
        XCTAssertTrue(page.contains(object.frame))
        guard case .text(let box) = object.content else { return XCTFail("no text") }
        XCTAssertLessThan(box.style.size, 24)
        XCTAssertTrue(PageRenderer(bench.saved).overflows().isEmpty)
    }

    func testGuidesAreDraggedStuckToAndTakenAway() throws {
        var package = ProjectPackage(project: Project(objects: [square]))
        package.project.guides[.front] = Guides(vertical: [300])
        let bench = Bench(package)
        try bench.drag(from: CGPoint(x: 300, y: 500), to: CGPoint(x: 250, y: 520))
        XCTAssertEqual(bench.saved.project.guides[.front], Guides(vertical: [250]))
        XCTAssertTrue(bench.state.chosen.isEmpty)
        // The object's right edge, at 180, comes within reach of it, and then its corner.
        try bench.drag(from: CGPoint(x: 140, y: 180), to: CGPoint(x: 207, y: 240))
        XCTAssertEqual(bench.saved[square.id]?.frame.maxX, 250)
        let bottomLeft = try XCTUnwrap(bench.saved[square.id]?.position(of: .bottomRight))
        try bench.drag(from: bottomLeft, to: CGPoint(x: 253, y: 400))
        XCTAssertEqual(bench.saved[square.id]?.frame.maxX, 250)
        try bench.drag(from: CGPoint(x: 250, y: 600), to: CGPoint(x: -20, y: 600))
        XCTAssertNil(bench.saved.project.guides[.front])
    }

    func testHandlesResizeAndArrowsNudge() throws {
        let bench = Bench(ProjectPackage(project: Project(objects: [square])))
        try bench.click(CGPoint(x: 140, y: 170))
        try bench.drag(from: CGPoint(x: 180, y: 210), to: CGPoint(x: 200, y: 250))
        let size = try XCTUnwrap(bench.saved[square.id]).frame.size
        XCTAssertTrue(abs(size.width - 100) < 0.01 && abs(size.height - 100) < 0.01)
        try bench.key(String(UnicodeScalar(NSRightArrowFunctionKey)!), code: 124)
        XCTAssertTrue(bench.saved[square.id]?.frame.minX == 101)
    }

    func testEmptyNewBoxesDoNotStayBehind() throws {
        let bench = Bench(ProjectPackage())
        let id = bench.canvas.package.addText()
        bench.state.select(id)
        bench.state.editing = .box(id)
        bench.canvas.update()
        XCTAssertTrue(bench.canvas.textView != nil)
        try bench.click(CGPoint(x: 10, y: 10))
        XCTAssertTrue(bench.saved.project.objects.isEmpty)
    }

    func testPicturesAndTextComeFromThePasteboard() throws {
        let bench = Bench(ProjectPackage())
        let pasteboard = ownPasteboard()
        defer { pasteboard.releaseGlobally() }
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4,
                                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        pasteboard.setData(bitmap.representation(using: .png, properties: [:]), forType: .png)
        XCTAssertTrue(bench.canvas.insert(from: pasteboard, at: CGPoint(x: 200, y: 300)))
        XCTAssertTrue(bench.saved.project.objects.last?.frame == CGRect(x: 180, y: 290, width: 40, height: 20))
        XCTAssertTrue(bench.saved.media.count == 1)
        pasteboard.clearContents()
        pasteboard.setString("Birthdays:", forType: .string)
        XCTAssertTrue(bench.canvas.insert(from: pasteboard, at: nil))
        XCTAssertTrue(bench.state.selection.flatMap { bench.saved.text(of: .box($0)) } == "Birthdays:")
    }

    /// A border goes around things: they can still be clicked, and it is moved by its edge.
    func testABorderIsDroppedAndMoved() throws {
        var package = ProjectPackage()
        let text = package.addText(at: CGPoint(x: 300, y: 300))
        package.setText("Hello", of: .box(text))
        let bench = Bench(package)
        let border = PageObject(frame: CGRect(x: 0, y: 0, width: 400, height: 300),
                                content: .border(Border(pieces: [.corner: TrimPiece(media: "a.pdf")], thickness: 0.1)))
        let pasteboard = ownPasteboard()
        defer { pasteboard.releaseGlobally() }
        let library = ProjectPackage(project: Project(objects: [border]), media: ["a.pdf": Data([1])])
        pasteboard.setData(try JSONEncoder().encode(XCTUnwrap(library.clipping(of: [border.id]))), forType: CanvasView.objectType)
        // As when dragged from the art library, a picture of it comes along for other apps.
        pasteboard.setData(Data([1]), forType: .pdf)
        XCTAssertTrue(bench.canvas.registeredDraggedTypes.contains(CanvasView.objectType))
        XCTAssertTrue(bench.canvas.insert(from: pasteboard, at: CGPoint(x: 300, y: 300)))
        let id = try XCTUnwrap(bench.state.selection)
        XCTAssertTrue(bench.saved[id]?.frame == CGRect(x: 100, y: 150, width: 400, height: 300))
        try bench.click(CGPoint(x: 300, y: 300))
        XCTAssertTrue(bench.state.selection == text)
        try bench.drag(from: CGPoint(x: 110, y: 250), to: CGPoint(x: 117, y: 400), .command)
        XCTAssertTrue(bench.saved[id]?.frame.origin != CGPoint(x: 100, y: 150))
    }

    func testPageFitsTheWindow() throws {
        let bench = Bench(ProjectPackage())
        let scroll = try XCTUnwrap(bench.window.contentView as? CanvasScrollView)
        scroll.applyZoom()
        XCTAssertTrue(scroll.documentVisibleRect.width >= bench.canvas.frame.width - 1)
        XCTAssertTrue(scroll.documentVisibleRect.height >= bench.canvas.frame.height - 1)
    }
}
