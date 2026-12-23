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

    static func click(_ window: NSWindow, _ point: CGPoint, clicks: Int = 1) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1) {
                NSApp.postEvent(event, atStart: false)
            }
        }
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
            click(sheet, CGPoint(x: sheet.frame.width / 2, y: 76))
            await pause(2.5)
            check("the start sheet's button imports too", importedWindow != nil)
            check("and closes the empty document", NSDocumentController.shared.documents.count == 1)
        } else { check("a second new document asks what to make", false) }
        for window in NSApp.windows { window.attachedSheet.map { window.endSheet($0) } }
        for document in NSDocumentController.shared.documents { document.updateChangeCount(.changeCleared); document.close() }
        check("the old file is untouched", (try? Data(contentsOf: old)) == before)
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
            click(sheet, CGPoint(x: sheet.frame.width * 0.3, y: sheet.frame.height * 0.5))
            await pause(1)
            check("choosing Calendar makes one", find(CanvasView.self, in: new.contentView)?.package.project.hasCalendar == true)
            new.attachedSheet.map { new.endSheet($0) }
        }
        for document in NSDocumentController.shared.documents { document.updateChangeCount(.changeCleared); document.close() }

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
            canvas.package.text(of: .day(month.id, MonthCalendar.key(year: 2026, month: 10, day: day))) ?? "none"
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
