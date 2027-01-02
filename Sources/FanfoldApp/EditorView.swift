import FanfoldKit
import SwiftUI

struct EditorView: View {
    @Binding var package: ProjectPackage
    let fileURL: URL?
    let imported: Imported?
    @Environment(\.newDocument) private var newDocument
    @State private var state = EditorState()
    @State private var showsInspector = true
    @State private var showsStart = false
    @State private var showsNotes = false
    @State private var found = WindowFinder.Found()

    /// All changes go through this, so that what is in a calendar's days goes with them.
    private var edited: Binding<ProjectPackage> {
        Binding { package } set: { new in
            var new = new
            new.followDays(after: package)
            package = new
        }
    }

    private var editor: Editor {
        Editor(package: edited, state: state, title: fileURL?.deletingPathExtension().lastPathComponent ?? imported?.name ?? "Untitled")
    }

    var body: some View {
        HStack(spacing: 0) {
            if state.showsArt {
                ArtBrowser(kind: Bindable(state).artKind) { editor.addArt($0) }.frame(width: 290)
                Divider()
            }
            Canvas(package: edited, editor: editor, state: state, panel: state.panel, chosen: state.chosen, day: state.day,
                   editing: state.editing, zoom: state.zoom)
                // Over the page, not in place of it: the menus act on the page.
                .overlay { if state.showsSheets { SheetPreview(package: package) } }
        }
            .inspector(isPresented: $showsInspector) {
                Inspector(package: edited, state: state, editor: editor)
                    .inspectorColumnWidth(min: 250, ideal: 280)
            }
            .toolbar {
                if package.project.kind == .card || package.project.kind == .banner {
                    ToolbarItem(placement: .principal) {
                        Picker("Part", selection: Binding { state.showsSheets ? nil : state.panel } set: { state.show($0) }) {
                            if package.project.kind == .card {
                                Text("Front").tag(Panel?.some(.front))
                                Text("Inside").tag(Panel?.some(.inside))
                                Text("Back").tag(Panel?.some(.back))
                            } else {
                                Text("Banner").tag(Panel?.some(.front))
                            }
                            Text("Sheets").tag(Panel?.none)
                        }
                        .pickerStyle(.segmented)
                        .help("Show what you are making, or the sheets as they are printed")
                    }
                }
                ToolbarItem {
                    Toggle("Art", systemImage: "photo.stack", isOn: Bindable(state).showsArt).help("Show or hide the art library")
                }
                if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
                ToolbarItemGroup {
                    Button("Text", systemImage: "textformat") { editor.addText() }
                        .help("Add a text box")
                    Button("Headline", systemImage: "textformat.size.larger") { editor.addHeadline() }
                        .help("Add big words in a shape")
                    Menu("Shape", systemImage: "square.on.circle") {
                        ForEach(DrawnShape.Form.offered, id: \.self) { form in Button(form.label) { editor.addShape(form) } }
                    }
                    .help("Add a shape or a straight line")
                    Button("Picture", systemImage: "photo.badge.plus") { editor.addPicture() }
                        .help("Add a picture; you can also drag one onto the page")
                    Button("Print", systemImage: "printer") { editor.print() }
                        .help("Print")
                }
                if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
                ToolbarItem {
                    Button("Inspector", systemImage: "sidebar.trailing") { showsInspector.toggle() }
                        .help("Show or hide the inspector")
                }
            }
            .frame(minWidth: 640, minHeight: 480)
            .background { WindowFinder(found: found, name: imported?.name) }
            .onAppear {
                showsStart = fileURL == nil && package == ProjectPackage() && imported == nil
                showsNotes = imported?.notes.isEmpty == false
            }
            .alert("Some things differ from the old project", isPresented: $showsNotes) {
            } message: {
                Text((imported?.notes ?? []).joined(separator: "\n\n"))
            }
            .sheet(isPresented: Bindable(state).showsQuotes) { QuoteChooser(editor: editor) }
            .sheet(isPresented: $showsStart) {
                StartView { project in
                    if let project { package.project = project }
                    showsStart = false
                } use: { design in
                    package = design.package
                    showsStart = false
                } importOld: {
                    // This empty document was only a way here. (SwiftUI's dismiss does nothing to it.)
                    let empty = found.document
                    if OldProjects.choose(newDocument) {
                        showsStart = false
                        empty?.close()
                    }
                }
            }
    }
}

