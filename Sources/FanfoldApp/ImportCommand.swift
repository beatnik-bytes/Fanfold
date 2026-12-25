import AppKit
import FanfoldKit
import SwiftUI
import UniformTypeIdentifiers

/// What to say about a project that was just imported.
struct Imported: Equatable, Sendable {
    var name: String
    var notes: [String]
}

/// Opens old Print Shop projects, each as a new document without a file, so that nothing is ever saved over the old one.
@MainActor
enum OldProjects {
    /// Asks for files. Returns whether any were opened.
    @discardableResult
    static func choose(_ newDocument: NewDocumentAction) -> Bool {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "psf")].compactMap { $0 }
        panel.allowsMultipleSelection = true
        panel.message = "Choose projects made with The Print Shop 2. They are copied, not changed."
        panel.prompt = "Import"
        guard panel.runModal() == .OK else { return false }
        return open(panel.urls, newDocument)
    }

    @discardableResult
    static func open(_ files: [URL], _ newDocument: NewDocumentAction) -> Bool {
        var opened = false
        var failures: [String] = []
        let photos = PhotoFolder(in: ArtLibrary.folder)
        for file in files {
            do {
                let project = ProjectFile(try PrintShopImport(Data(contentsOf: file), photos: photos), name: file.deletingPathExtension().lastPathComponent)
                newDocument(project)
                opened = true
            } catch {
                failures.append("\(file.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if !failures.isEmpty {
            let alert = NSAlert()
            alert.messageText = failures.count == 1 ? "A project couldn’t be imported." : "\(failures.count) projects couldn’t be imported."
            alert.informativeText = failures.joined(separator: "\n")
            alert.runModal()
        }
        return opened
    }
}

struct ImportCommand: View {
    @Environment(\.newDocument) private var newDocument

    var body: some View {
        Button("Import Print Shop Project…") { OldProjects.choose(newDocument) }.keyboardShortcut("i", modifiers: [.command, .shift])
    }
}

/// The window a view is in. A new document gets the old project's name: it shows in the title and is offered when saving.
struct WindowFinder: NSViewRepresentable {
    @MainActor final class Found {
        weak var window: NSWindow?
        var document: NSDocument? { window?.windowController?.document as? NSDocument }
    }

    let found: Found
    let name: String?

    final class Finder: NSView {
        var found: Found?
        var name: String?

        override func viewDidMoveToWindow() {
            guard let window else { return }
            found?.window = window
            guard let name, let document = found?.document, document.fileURL == nil else { return }
            document.displayName = name
            // SwiftUI sets the title once more after this.
            DispatchQueue.main.async { [weak window] in window?.windowController?.synchronizeWindowTitleWithDocumentName() }
        }
    }

    func makeNSView(context: Context) -> Finder {
        let view = Finder()
        (view.found, view.name) = (found, name)
        return view
    }

    func updateNSView(_ view: Finder, context: Context) {}
}
