import FanfoldKit
import SwiftUI

struct EditorView: View {
    @Binding var package: ProjectPackage
    let fileURL: URL?
    @State private var state = EditorState()
    @State private var showsInspector = true
    @State private var showsStart = false

    private var editor: Editor {
        Editor(package: $package, state: state, title: fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled")
    }

    var body: some View {
        Canvas(package: $package, editor: editor, state: state, selection: state.selection, day: state.day, editing: state.editing, zoom: state.zoom)
            .inspector(isPresented: $showsInspector) {
                Inspector(package: $package, state: state)
                    .inspectorColumnWidth(min: 250, ideal: 280)
            }
            .toolbar {
                ToolbarItemGroup {
                    Button("Text", systemImage: "textformat") { editor.addText() }
                        .help("Add a text box")
                    Button("Picture", systemImage: "photo.badge.plus") { editor.addPicture() }
                        .help("Add a picture; you can also drag one onto the page")
                    Button("Print", systemImage: "printer") { editor.print() }
                        .help("Print")
                }
                ToolbarSpacer(.fixed)
                ToolbarItem {
                    Button("Inspector", systemImage: "sidebar.trailing") { showsInspector.toggle() }
                        .help("Show or hide the inspector")
                }
            }
            .frame(minWidth: 640, minHeight: 480)
            .onAppear { showsStart = fileURL == nil && package == ProjectPackage() }
            .sheet(isPresented: $showsStart) {
                StartView { project in
                    if let project { package.project = project }
                    showsStart = false
                }
            }
    }
}

/// What a new document asks first.
private struct StartView: View {
    let start: (Project?) -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text("What would you like to make?").font(.title2.bold())
            HStack(spacing: 16) {
                tile("Calendar", "A month to write in", "calendar") {
                    let now = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: .now)
                    start(.calendar(year: now.year ?? 2026, month: now.month ?? 1, firstWeekday: Calendar.current.firstWeekday))
                }
                tile("Sign", "One blank page", "doc") { start(nil) }
            }
            Text("Greeting cards and banners are coming.").font(.callout).foregroundStyle(.secondary)
        }
        .padding(28)
    }

    private func tile(_ name: String, _ detail: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 44, weight: .light)).frame(height: 56)
                Text(name).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            .frame(width: 170, height: 140)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 14))
    }
}
