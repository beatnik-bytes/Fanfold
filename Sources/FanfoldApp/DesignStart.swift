import AppKit
import FanfoldKit
import SwiftUI

/// The ready-made designs, read once for all windows, when first asked for.
@MainActor @Observable
final class DesignStore {
    static let shared = DesignStore()
    /// Nil until they are read.
    private(set) var library: DesignLibrary?
    @ObservationIgnored private var isReading = false
    @ObservationIgnored private let previews = NSCache<NSString, CGImage>()

    func read() async {
        guard library == nil, !isReading else { return }
        isReading = true
        library = await Task.detached { DesignLibrary() }.value
        isReading = false
    }

    /// After more has been copied.
    func readAgain() async {
        guard library != nil else { return }
        library = nil
        await read()
    }

    func preview(_ design: DesignLibrary.Design) async -> CGImage? {
        if let image = previews.object(forKey: design.id as NSString) { return image }
        guard let library else { return nil }
        let image = await Task.detached { Task.isCancelled ? nil : library.preview(design) }.value
        if let image { previews.setObject(image, forKey: design.id as NSString) }
        return image
    }
}

/// Chooses a ready-made design of the old Print Shop to start from.
struct DesignStart: View {
    let back: () -> Void
    let use: (PrintShopImport) -> Void
    @State private var store = DesignStore.shared
    @State private var kind = DesignLibrary.Kind.card
    @State private var text = ""
    @State private var chosen: DesignLibrary.Design?
    @State private var isOpening = false

    var body: some View {
        VStack(spacing: 14) {
            Text("Ready-Made Designs").font(.title2.bold())
            Group {
                if let library = store.library {
                    if library.designs.isEmpty { missing } else { chooser(library) }
                } else if case .copying = ArtStore.shared.state {
                    ProgressView("Copying the designs…")
                } else {
                    ProgressView("Reading the designs…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                Button("Back", action: back).keyboardShortcut(.cancelAction)
                Text("Fonts that aren’t on this Mac are replaced, so words may look different.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if isOpening { ProgressView().controlSize(.small) }
                Button("Use Design") { if let chosen { open(chosen) } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen == nil || isOpening)
            }
        }
        .padding(24)
        .frame(width: 800, height: 620)
        .task { await store.read() }
    }

    private var missing: some View {
        ContentUnavailableView {
            Label("No Designs Yet", systemImage: "square.grid.2x2")
        } description: {
            Text("Fanfold can start from the ready-made designs of The Print Shop 2. It keeps its own copy. Choose the old app again, even if its art is here already.")
        } actions: {
            Button("Copy Art and Designs…") { ArtStore.shared.setUp() }
        }
    }

    private func chooser(_ library: DesignLibrary) -> some View {
        let found = library.search(text, kind: kind)
        return VStack(spacing: 10) {
            HStack {
                Picker("Kind", selection: $kind) {
                    ForEach(DesignLibrary.Kind.allCases, id: \.self) { Text($0.label) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                TextField("Search", text: $text, prompt: Text("Search names, such as birthday")).textFieldStyle(.roundedBorder).frame(width: 210)
            }
            if found.isEmpty {
                ContentUnavailableView.search(text: text)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 12)], spacing: 14) {
                        ForEach(found) { design in
                            DesignCell(design: design, isChosen: design == chosen)
                                // Both at once: waiting for a second click would make choosing slow.
                                .simultaneousGesture(TapGesture(count: 2).onEnded { open(design) })
                                .simultaneousGesture(TapGesture().onEnded { chosen = design })
                                .accessibilityAction { chosen = design }
                        }
                    }
                    .padding(4)
                }
                // A new search starts at its top.
                .id("\(kind) \(text)")
            }
        }
        .onChange(of: [text, kind.rawValue]) { chosen = nil }
    }

    private func open(_ design: DesignLibrary.Design) {
        guard let library = store.library, !isOpening else { return }
        isOpening = true
        Task {
            let result = await Task.detached { Result { try library.project(design) } }.value
            isOpening = false
            switch result {
            case .success(let project): use(project)
            case .failure(let error): NSAlert(error: error).runModal()
            }
        }
    }
}

private struct DesignCell: View {
    let design: DesignLibrary.Design
    let isChosen: Bool
    @State private var image: CGImage?

    var body: some View {
        VStack(spacing: 5) {
            Group {
                if let image {
                    Image(decorative: image, scale: 2).resizable().scaledToFit().shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                } else {
                    Color.clear
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .frame(height: 135)
            .background(isChosen ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.05), in: .rect(cornerRadius: 8))
            .overlay { if isChosen { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: 2) } }
            Text(design.name).font(.caption).lineLimit(1)
        }
        .contentShape(.rect)
        .help(design.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(design.name)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .task(id: design.id) { image = await DesignStore.shared.preview(design) }
    }
}

private extension DesignLibrary.Kind {
    var label: String {
        switch self {
        case .card: "Cards"
        case .sign: "Signs"
        case .banner: "Banners"
        case .calendar: "Calendars"
        case .certificate: "Certificates"
        case .letterhead: "Letterheads"
        }
    }
}
