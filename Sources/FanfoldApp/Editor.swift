import AppKit
import FanfoldKit
import SwiftUI
import UniformTypeIdentifiers

/// What is going on in one window; none of it is saved.
@MainActor @Observable
final class EditorState {
    var selection: UUID?
    /// The day chosen in the selected calendar.
    var day: String?
    var editing: TextTarget?
    /// The part of a card on the page.
    private(set) var panel = Panel.front
    /// Whether the printed sheets are shown in place of the page.
    private(set) var showsSheets = false
    /// Whether the art library is beside the page.
    var showsArt = false
    /// What of it is shown.
    var artKind = ArtLibrary.Kind.all
    /// Screen size against paper size; nil fits the page in the window.
    var zoom: Double?
    /// The size it has now, kept by the canvas.
    @ObservationIgnored var shownZoom = 1.0

    func select(_ id: UUID?, day: String? = nil) {
        selection = id
        self.day = day
    }

    func showArt(_ kind: ArtLibrary.Kind) {
        artKind = kind
        showsArt = true
    }

    /// Goes to a part of a card, or with nil to its printed sheets.
    func show(_ new: Panel?) {
        if new != panel || showsSheets { select(nil) }
        showsSheets = new == nil
        if let new { panel = new }
    }
}

/// The things a window's menus, toolbar and inspector do to its project.
@MainActor
struct Editor {
    let package: Binding<ProjectPackage>
    let state: EditorState
    let title: String

    /// Where new things go; that part is then shown.
    private var panel: Panel {
        state.show(state.panel)
        return state.panel
    }

    var selected: PageObject? { state.selection.flatMap { package.wrappedValue[$0] } }

    /// Only cards have more than a front, and only cards and banners need a look at their sheets.
    func show(_ panel: Panel?) {
        let project = package.wrappedValue.project
        guard panel.map(project.panels.contains) ?? (project.kind == .card || project.kind == .banner) else { return NSSound.beep() }
        state.show(panel)
    }

    func addText() {
        let id = package.wrappedValue.addText(on: panel)
        state.select(id)
        state.editing = .box(id)
    }

    func addHeadline() {
        let id = package.wrappedValue.addHeadline(on: panel)
        state.select(id)
        state.editing = .box(id)
    }

    func addPicture() {
        let choice = NSOpenPanel()
        choice.allowedContentTypes = [.image, .pdf]
        choice.message = "Choose a picture to put on the page"
        guard choice.runModal() == .OK, let url = choice.url else { return }
        do {
            guard let id = package.wrappedValue.addPicture(try Data(contentsOf: url), type: url.pathExtension, on: panel) else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: url])
            }
            state.select(id)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func addShape(_ form: DrawnShape.Form) {
        state.select(package.wrappedValue.addShape(form, on: panel))
    }

    func addArt(_ item: ArtItem) {
        do {
            guard let library = ArtStore.shared.library else { return }
            if item.isTrim { return state.select(package.wrappedValue.add(try library.decoration(item), on: panel, replacing: state.selection)) }
            let art = try library.picture(item)
            guard let id = package.wrappedValue.addPicture(art.data, type: art.type, on: panel) else { throw CocoaError(.fileReadCorruptFile) }
            state.select(id)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func addCalendar() {
        let now = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: .now)
        state.show(.front)
        package.wrappedValue.project.addCalendar(MonthCalendar(year: now.year ?? 2026, month: now.month ?? 1,
                                                               firstWeekday: Calendar.current.firstWeekday))
        state.select(package.wrappedValue.project.objects.first?.id)
    }

    func duplicate() {
        guard let id = state.selection, let clipping = package.wrappedValue.clipping(of: id) else { return }
        state.select(package.wrappedValue.paste(clipping, on: panel))
    }

    func arrange(_ arrangement: Arrangement) {
        guard let id = state.selection else { return }
        package.wrappedValue.arrange(id, arrangement)
    }

    func zoom(by factor: Double) { state.zoom = min(max(state.shownZoom * factor, 0.1), 8) }

    func print() {
        if package.wrappedValue.project.isTwoSided {
            switch TwoSidedPrinting.ask() {
            case .oneAtATime: return TwoSidedPrinting.printOneAtATime(package.wrappedValue, title: title)
            case .cancel: return
            case .together: break
            }
        }
        let operation = Printing.operation(for: package.wrappedValue, title: title)
        if let window = NSApp.keyWindow {
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            operation.run()
        }
    }

    func exportPDF() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = title
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try PageRenderer(package.wrappedValue).pdf().write(to: url, options: .atomic)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

/// The page in the front window, which the menus act on. (SwiftUI's focusedSceneValue stayed empty in these document windows.)
@MainActor
final class FrontPage {
    static let shared = FrontPage()
    private(set) var canvas: CanvasView?

    func windowBecameMain(_ canvas: CanvasView) { self.canvas = canvas }
    func windowLeft(_ canvas: CanvasView) { if self.canvas === canvas { self.canvas = nil } }
}

struct EditorCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .newItem) { ImportCommand() }
        CommandGroup(replacing: .printItem) {
            EditorItem("Export as PDF…") { $0.exportPDF() }.keyboardShortcut("e")
            Divider()
            EditorItem("Print…") { $0.print() }.keyboardShortcut("p")
        }
        CommandGroup(after: .pasteboard) {
            EditorItem("Duplicate Object", needsSelection: true) { $0.duplicate() }.keyboardShortcut("d")
        }
        CommandGroup(before: .toolbar) {
            EditorItem("Show or Hide Art") { $0.state.showsArt.toggle() }.keyboardShortcut("a", modifiers: [.command, .shift])
            Divider()
            EditorItem("Front") { $0.show(.front) }.keyboardShortcut("1", modifiers: [.command, .option])
            EditorItem("Inside") { $0.show(.inside) }.keyboardShortcut("2", modifiers: [.command, .option])
            EditorItem("Back") { $0.show(.back) }.keyboardShortcut("3", modifiers: [.command, .option])
            EditorItem("Printed Sheets") { $0.show(nil) }.keyboardShortcut("4", modifiers: [.command, .option])
            Divider()
            EditorItem("Zoom In") { $0.zoom(by: 1.25) }.keyboardShortcut("+")
            EditorItem("Zoom Out") { $0.zoom(by: 0.8) }.keyboardShortcut("-")
            EditorItem("Fit Page in Window") { $0.state.zoom = nil }.keyboardShortcut("0")
            EditorItem("Actual Size") { $0.state.zoom = 1 }.keyboardShortcut("1")
            Divider()
        }
        CommandMenu("Insert") {
            EditorItem("Text Box") { $0.addText() }.keyboardShortcut("t", modifiers: [.command, .option])
            EditorItem("Headline") { $0.addHeadline() }.keyboardShortcut("h", modifiers: [.command, .option, .shift])
            Menu("Shape") {
                ForEach(DrawnShape.Form.offered, id: \.self) { form in EditorItem(form.label) { $0.addShape(form) } }
            }
            EditorItem("Picture…") { $0.addPicture() }.keyboardShortcut("i", modifiers: [.command, .option])
            EditorItem("Art…") { $0.state.showArt(.all) }
            EditorItem("Border…") { $0.state.showArt(.borders) }
            EditorItem("Line…") { $0.state.showArt(.lines) }
            EditorItem("Month Calendar") { $0.addCalendar() }
        }
        CommandMenu("Arrange") {
            EditorItem("Bring to Front", needsSelection: true) { $0.arrange(.front) }.keyboardShortcut("]", modifiers: [.command, .shift])
            EditorItem("Bring Forward", needsSelection: true) { $0.arrange(.forward) }.keyboardShortcut("]")
            EditorItem("Send Backward", needsSelection: true) { $0.arrange(.backward) }.keyboardShortcut("[")
            EditorItem("Send to Back", needsSelection: true) { $0.arrange(.back) }.keyboardShortcut("[", modifiers: [.command, .shift])
        }
    }
}

/// A menu command for the front page. It is never gray: SwiftUI refreshes grayed items only when their menu is opened, and until then
/// their keys (Command-P!) would do nothing. It beeps when there is nothing to act on.
private struct EditorItem: View {
    let title: String
    let needsSelection: Bool
    let action: (Editor) -> Void

    init(_ title: String, needsSelection: Bool = false, action: @escaping (Editor) -> Void) {
        self.title = title
        self.needsSelection = needsSelection
        self.action = action
    }

    var body: some View {
        Button(title) {
            guard let editor = FrontPage.shared.canvas?.editor, !needsSelection || editor.selected != nil else { return NSSound.beep() }
            action(editor)
        }
    }
}
