import AppKit
import FanfoldKit

/// See drive_app.sh.
@MainActor
enum Drive {
    static let out = URL(filePath: ProcessInfo.processInfo.environment["DRIVE_OUT"] ?? "/nowhere")

    static let old = out.appending(path: "October 2008.psf")

    static func start() {
        Task { @MainActor in
            await run()
            exit(0)
        }
    }

    static func pause(_ seconds: Double = 0.5) async { try? await Task.sleep(for: .seconds(seconds)) }

    static func check(_ what: String, _ passed: Bool) { print(passed ? "ok   \(what)" : "FAIL \(what)"); fflush(stdout) }

    static func find<View: NSView>(_ type: View.Type, in view: NSView?) -> View? {
        guard let view else { return nil }
        if let found = view as? View { return found }
        for child in view.subviews { if let found = find(type, in: child) { return found } }
        return nil
    }

    static func picture(_ window: NSWindow?, _ name: String) {
        guard let view = window?.contentView?.superview, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            return print("note no picture of \(name)")
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: out.appending(path: "\(name).png"))
    }

    /// The inspector by itself: in a picture of a whole new window it is blank.
    static func inspector(_ window: NSWindow, _ name: String) {
        func field(_ view: NSView) -> NSTextField? { (view as? NSTextField) ?? view.subviews.lazy.compactMap(field).first }
        guard let content = window.contentView, let scroll = field(content)?.enclosingScrollView, let view = scroll.documentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return print("note no inspector for \(name)") }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: out.appending(path: "\(name).png"))
    }

    /// As it is on the screen, glass included. An app may do this with its own windows; Swift hides the old function, so it is looked up by name.
    static func photograph(_ window: NSWindow, _ name: String) {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let image = unsafeBitCast(symbol, to: Capture.self)(.null, 8, UInt32(window.windowNumber), 1)?.takeRetainedValue()
        else { return print("note no photograph of \(name)") }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: out.appending(path: "\(name).png"))
    }

    static func click(_ window: NSWindow, _ point: CGPoint, clicks: Int = 1) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1) {
                NSApp.postEvent(event, atStart: false)
            }
        }
    }

    static func pressReturn(_ window: NSWindow?) {
        if let window, let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: "\r",
            charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) { NSApp.postEvent(event, atStart: false) }
    }

    static func command(_ character: String, _ code: UInt16, shift: Bool = false) {
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? [.command, .shift] : .command,
                                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: NSApp.keyWindow?.windowNumber ?? 0,
                                        context: nil, characters: character.lowercased(), charactersIgnoringModifiers: character, isARepeat: false,
                                        keyCode: code) {
            NSApp.postEvent(event, atStart: false)
        }
    }

    static func choose(_ menu: String, _ item: String) {
        guard let menu = NSApp.mainMenu?.item(withTitle: menu)?.submenu else { return check("menu \(menu)", false) }
        menu.update()
        let index = menu.indexOfItem(withTitle: item)
        guard index >= 0, menu.items[index].isEnabled else { return check("\(item) can be chosen", false) }
        menu.performActionForItem(at: index)
    }

    /// Every menu command with its key and whether it can be chosen now.
    static func listMenus(_ when: String) {
        print("note menus \(when); key window: \(NSApp.keyWindow?.title ?? "none"), active: \(NSApp.isActive), front page: \(FrontPage.shared.canvas.map { "\($0.window?.title ?? "no window"), editor \($0.editor != nil), selection \($0.state.selection != nil)" } ?? "none")")
        for menu in NSApp.mainMenu?.items.dropFirst() ?? [] {
            if menu.title != "File" { menu.submenu?.update() }
            let items = menu.submenu?.items.filter { !$0.isSeparatorItem }.map {
                "\($0.title) [\($0.keyEquivalentModifierMask.contains(.shift) ? "shift-" : "")\($0.keyEquivalent)]\($0.isEnabled ? "" : " off")"
            }
            print("note   \(menu.title): \(items?.joined(separator: ", ") ?? "")")
        }
        fflush(stdout)
    }

    /// The window of a project just imported, which has the old name but no file.
    static var importedWindow: NSWindow? {
        NSDocumentController.shared.documents.first { $0.displayName == "October 2008" && $0.fileURL == nil }?.windowControllers.first?.window
    }

    static func importOld() async {
        guard let before = try? Data(contentsOf: old) else { return print("note no old project to import") }
        choose("File", "Import Print Shop Project…")
        await pause(2)
        let window = importedWindow
        check("File > Import opens an old project under its name, without a file", window != nil)
        check("the page shows the month", find(CanvasView.self, in: window?.contentView)?.package.project.objects.count == 9)
        check("it says what differs", window?.attachedSheet != nil)
        picture(window?.attachedSheet, "import-notes")
        window?.attachedSheet.map { window?.endSheet($0) }
        await pause()
        picture(window, "import")
        check("the window has the old name", window?.title == "October 2008")
        for document in NSDocumentController.shared.documents { document.updateChangeCount(.changeCleared); document.close() }

        NSDocumentController.shared.newDocument(nil)
        await pause(1.5)
        if let new = NSApp.windows.first(where: { $0.attachedSheet != nil }), let sheet = new.attachedSheet {
            click(sheet, CGPoint(x: sheet.frame.width / 2, y: 40))
            await pause(2.5)
            check("the start sheet's button imports too", importedWindow != nil)
            check("and closes the empty document", NSDocumentController.shared.documents.count == 1)
        } else { check("a second new document asks what to make", false) }
        for window in NSApp.windows { window.attachedSheet.map { window.endSheet($0) } }
        for document in NSDocumentController.shared.documents { document.updateChangeCount(.changeCleared); document.close() }
        check("the old file is untouched", (try? Data(contentsOf: old)) == before)
    }

    static func makeCard() async {
        NSDocumentController.shared.newDocument(nil)
        await pause(1.5)
        guard let window = NSApp.windows.first(where: { $0.attachedSheet != nil }), let sheet = window.attachedSheet else { return check("a card can be begun", false) }
        click(sheet, CGPoint(x: sheet.frame.width * 0.13, y: sheet.frame.height * 0.5))
        await pause(1)
        picture(window.attachedSheet, "card-start")
        pressReturn(window.attachedSheet)
        await pause(1.5)
        guard let canvas = find(CanvasView.self, in: window.contentView), canvas.package.project.kind == .card else { return check("Make Card makes a card", false) }
        check("Make Card makes a card", canvas.package.objects(on: .front).count == 1)
        window.makeKeyAndOrderFront(nil)
        canvas.state.select(canvas.package.objects(on: .front).first?.id)
        await pause()
        picture(window, "card-front")
        inspector(window, "card-inspector")
        photograph(window, "screen-front")
        choose("View", "Inside")
        await pause()
        check("View > Inside shows the inside", abs(canvas.frame.width - 612 - 2 * CanvasView.desk) < 1)
        choose("Insert", "Headline")
        await pause()
        canvas.textView?.insertText("Hip Hip Hooray", replacementRange: NSRange(location: 0, length: 0))
        await pause()
        picture(window, "card-typing")
        canvas.stopEditing()
        await pause()
        check("Insert > Headline puts one inside", canvas.package.objects(on: .inside).contains { if case .headline(let line) = $0.content { line.text == "Hip Hip Hooray" } else { false } })
        picture(window, "card-inside")
        choose("View", "Printed Sheets")
        await pause(1)
        check("View > Printed Sheets", canvas.state.showsSheets && canvas.state.selection == nil)
        picture(window, "card-sheet")
        NSApp.appearance = NSAppearance(named: .darkAqua)
        canvas.state.show(.front)
        canvas.state.showsArt = true
        await pause(3)
        canvas.state.select(canvas.package.objects(on: .front).first?.id)
        await pause()
        picture(window, "card-dark")
        photograph(window, "screen-dark")
        NSApp.appearance = nil
        for document in NSDocumentController.shared.documents { document.updateChangeCount(.changeCleared); document.close() }
        await pause()
    }

    static func makeBanner() async {
        NSDocumentController.shared.newDocument(nil)
        await pause(1.5)
        guard let window = NSApp.windows.first(where: { $0.attachedSheet != nil }), let sheet = window.attachedSheet else { return check("a banner can be begun", false) }
        photograph(sheet, "screen-start")
        click(sheet, CGPoint(x: sheet.frame.width * 0.62, y: sheet.frame.height * 0.5))
        await pause(1)
        if let sheet = window.attachedSheet {
            photograph(sheet, "screen-banner-start")
            if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: sheet.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) {
                NSApp.postEvent(event, atStart: false)
            }
        }
        await pause(1.5)
        guard let canvas = find(CanvasView.self, in: window.contentView), canvas.package.project.kind == .banner else { return check("Make Banner makes a banner", false) }
        check("Make Banner makes a banner", canvas.package.project.objects.count == 1)
        window.makeKeyAndOrderFront(nil)
        await pause()
        photograph(window, "screen-banner")
        choose("View", "Printed Sheets")
        await pause(1.5)
        photograph(window, "screen-banner-sheets")
        for document in NSDocumentController.shared.documents { document.updateChangeCount(.changeCleared); document.close() }
        await pause()
    }

    /// Needs the art copied before; see fanfold-tool copy-art.
    static func useArt(_ window: NSWindow, _ canvas: CanvasView) async {
        canvas.state.showsArt = true
        await pause(4)
        guard ArtStore.shared.library != nil else { picture(window, "no-art"); return print("note no art copied") }
        picture(window, "art")
        guard let field = find(NSTextField.self, in: window.contentView), field.isEditable else { return check("the art has a search field", false) }
        window.makeFirstResponder(field)
        field.currentEditor()?.insertText("snowman")
        await pause(2)
        picture(window, "art-search")
        let count = canvas.package.project.objects.count
        // The first picture.
        let place = field.convert(CGPoint(x: 40, y: field.isFlipped ? field.bounds.maxY + 130 : -130), to: nil)
        click(window, place, clicks: 1)
        click(window, place, clicks: 2)
        await pause(1)
        check("a double-click puts art on the page", canvas.package.project.objects.count == count + 1)
        picture(window, "art-added")
        canvas.edit { package in if let last = package.project.objects.last { package[last.id] = nil } }
        canvas.state.showsArt = false
        await pause()
    }

    static func run() async {
        await pause(2)
        NSApp.activate()
        NSDocumentController.shared.newDocument(nil)
        await pause(1.5)
        let new = NSApp.windows.first { $0.attachedSheet != nil }
        check("a new document asks what to make", new != nil)
        picture(new?.attachedSheet, "start")
        if let new, let sheet = new.attachedSheet {
            click(sheet, CGPoint(x: sheet.frame.width * 0.38, y: sheet.frame.height * 0.5))
            await pause(1)
            picture(new.attachedSheet, "calendar-start")
            pressReturn(new.attachedSheet)
            await pause(1)
            check("choosing Calendar and Make Calendar makes one", find(CanvasView.self, in: new.contentView)?.package.project.hasCalendar == true)
            new.attachedSheet.map { new.endSheet($0) }
            picture(new, "new-calendar")
        }
        for document in NSDocumentController.shared.documents { document.updateChangeCount(.changeCleared); document.close() }

        await makeCard()
        await makeBanner()
        if ProcessInfo.processInfo.environment["DRIVE_ONLY"] == "card" { return }
        await importOld()

        let file = out.appending(path: "work.fanfold")
        let opened = try? await NSDocumentController.shared.openDocument(withContentsOf: file, display: true)
        await pause(1.5)
        guard let document = opened?.0, let window = document.windowControllers.first?.window,
              let canvas = find(CanvasView.self, in: window.contentView), let month = canvas.package.project.objects.first,
              case .calendar(let calendar) = month.content else { return check("the saved calendar opens", false) }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        await pause()
        if !NSApp.isActive { print("note NOT IN FRONT: something else is being used, so the checks with command keys and menus will fail") }
        func text(_ day: Int) -> String {
            canvas.package.text(of: .day(month.id, CalendarGrid.key(year: 2026, month: 10, day: day))) ?? "none"
        }
        await useArt(window, canvas)
        guard let place = CalendarLayout(calendar, in: month.frame).days.first(where: { $0.cell.isInMonth && $0.cell.day == 14 }) else { return }
        click(window, canvas.convert(place.frame.center, to: nil), clicks: 1)
        click(window, canvas.convert(place.frame.center, to: nil), clicks: 2)
        await pause()
        check("double-click on a day opens it", canvas.textView != nil)
        canvas.textView?.insertText("Field trip to the farm", replacementRange: NSRange(location: 0, length: 0))
        await pause()
        picture(window, "typing")
        command("s", 1)
        await pause(1.5)
        let saved = try? ProjectPackage(fileWrapper: FileWrapper(url: file))
        check("Command-S saves what was just typed", saved?.text(of: .day(month.id, "2026-10-14")) == "Field trip to the farm")
        check("nothing is left unsaved", !document.isDocumentEdited)
        canvas.stopEditing()
        await pause()
        command("z", 6)
        await pause()
        check("Undo takes the typing back", text(14).isEmpty)
        choose("Edit", "Redo")
        await pause()
        check("Redo brings it back", text(14) == "Field trip to the farm")
        picture(window, "day")
        let art = URL(filePath: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/ToolbarFavoritesIcon.icns")
        canvas.edit { package in
            _ = package.addPicture((try? Data(contentsOf: art)) ?? Data(), type: "icns", at: CGPoint(x: 90, y: 75))
            let label = package.addText(at: CGPoint(x: 306, y: 420))
            if case .text(var box) = package[label]?.content {
                (box.text, box.style.bold, box.fill) = ("Closed – Fall Break", true, .paleGray)
                package[label]?.content = .text(box)
            }
            canvas.state.select(label)
        }
        await pause()
        picture(window, "text")
        canvas.state.select(nil)
        await pause()
        picture(window, "page")
        canvas.state.select(month.id)
        canvas.update()
        await pause()
        picture(window, "calendar")
        let count = canvas.package.project.objects.count
        choose("Insert", "Text Box")
        await pause()
        check("Insert > Text Box adds one, ready to type in", canvas.package.project.objects.count == count + 1 && canvas.textView != nil)
        canvas.stopEditing()
        canvas.state.select(canvas.package.project.objects.last?.id)
        await pause()
        choose("Arrange", "Send to Back")
        await pause()
        check("Arrange > Send to Back", canvas.state.selection == canvas.package.project.objects.first?.id)
        listMenus("before print")
        command("p", 35)
        await pause(2.5)
        check("Command-P opens the print panel, the File menu never having been opened", window.attachedSheet != nil)
        document.updateChangeCount(.changeCleared)
    }
}
