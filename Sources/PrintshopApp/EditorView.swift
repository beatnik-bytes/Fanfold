import PrintshopKit
import SwiftUI

struct EditorView: View {
    @Binding var project: Project
    @State private var showsInspector = true

    var body: some View {
        Sheet(size: project.sheetSize)
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .underPageBackgroundColor))
            .inspector(isPresented: $showsInspector) {
                ProjectInspector(project: $project)
                    .inspectorColumnWidth(min: 220, ideal: 260)
            }
            .toolbar {
                Button("Inspector", systemImage: "sidebar.trailing") { showsInspector.toggle() }
                    .help("Show or hide the inspector")
            }
            .frame(minWidth: 640, minHeight: 480)
    }
}

/// The blank paper, as large as fits.
private struct Sheet: View {
    let size: CGSize

    var body: some View {
        Rectangle()
            .fill(.white)
            .aspectRatio(size.width / size.height, contentMode: .fit)
            .shadow(radius: 6, y: 2)
            .accessibilityLabel("Page")
    }
}

private struct ProjectInspector: View {
    @Binding var project: Project

    var body: some View {
        Form {
            Section("Project") {
                Picker("Type", selection: $project.kind) {
                    ForEach(Project.Kind.allCases, id: \.self) { Text($0.label) }
                }
                Picker("Paper", selection: $project.paper) {
                    ForEach(Project.Paper.allCases, id: \.self) { Text($0.label) }
                }
                Picker("Orientation", selection: $project.orientation) {
                    ForEach(Project.Orientation.allCases, id: \.self) { Text($0.label) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private extension Project.Kind {
    var label: String {
        switch self {
        case .card: "Greeting Card"
        case .calendar: "Calendar"
        case .banner: "Banner"
        case .sign: "Sign"
        }
    }
}

private extension Project.Paper {
    var label: String {
        switch self {
        case .letter: "US Letter"
        case .legal: "US Legal"
        case .a4: "A4"
        case .tabloid: "Tabloid"
        }
    }
}

private extension Project.Orientation {
    var label: String {
        switch self {
        case .tall: "Tall"
        case .wide: "Wide"
        }
    }
}
