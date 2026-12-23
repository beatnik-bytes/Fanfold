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
    /// Whether the art library is beside the page.
    var showsArt = false
    /// Screen size against paper size; nil fits the page in the window.
    var zoom: Double?
    /// The size it has now, kept by the canvas.
    @ObservationIgnored var shownZoom = 1.0

    func select(_ id: UUID?, day: String? = nil) {
        selection = id
        self.day = day
    }
}

/// The things a window's menus, toolbar and inspector do to its project.
@MainActor
struct Editor {
    let package: Binding<ProjectPackage>
    let state: EditorState
    let title: String

    var selected: PageObject? { state.selection.flatMap { package.wrappedValue[$0] } }

    func addText() {
        let id = package.wrappedValue.addText()
        state.select(id)
        state.editing = .box(id)
    }

    func addPicture() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.message = "Choose a picture to put on the page"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            guard let id = package.wrappedValue.addPicture(try Data(contentsOf: url), type: url.pathExtension) else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: url])
            }
            state.select(id)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func addArt(_ item: ArtItem) {
        do {
            guard let art = try ArtStore.shared.library?.picture(item) else { return }
            guard let id = package.wrappedValue.addPicture(art.data, type: art.type) else { throw CocoaError(.fileReadCorruptFile) }
            state.select(id)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func addCalendar() {
        let now = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: .now)
        package.wrappedValue.project.addCalendar(MonthCalendar(year: now.year ?? 2026, month: now.month ?? 1,
                                                               firstWeekday: Calendar.current.firstWeekday))
        state.select(package.wrappedValue.project.objects.first?.id)
    }

    func duplicate() {
        guard let id = state.selection, let clipping = package.wrappedValue.clipping(of: id) else { return }
        state.select(package.wrappedValue.paste(clipping))
    }

    func arrange(_ arrangement: Arrangement) {
        guard let id = state.selection else { return }
        package.wrappedValue.arrange(id, arrangement)
    }

    func zoom(by factor: Double) { state.zoom = min(max(state.shownZoom * factor, 0.1), 8) }

    func print() {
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
            EditorItem("Zoom In") { $0.zoom(by: 1.25) }.keyboardShortcut("+")
            EditorItem("Zoom Out") { $0.zoom(by: 0.8) }.keyboardShortcut("-")
            EditorItem("Fit Page in Window") { $0.state.zoom = nil }.keyboardShortcut("0")
            EditorItem("Actual Size") { $0.state.zoom = 1 }.keyboardShortcut("1")
            Divider()
        }
        CommandMenu("Insert") {
            EditorItem("Text Box") { $0.addText() }.keyboardShortcut("t", modifiers: [.command, .option])
            EditorItem("Picture…") { $0.addPicture() }.keyboardShortcut("i", modifiers: [.command, .option])
            EditorItem("Art…") { $0.state.showsArt = true }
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
