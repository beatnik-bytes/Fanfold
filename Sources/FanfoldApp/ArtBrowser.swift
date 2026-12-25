import AppKit
import FanfoldKit
import SwiftUI
import UniformTypeIdentifiers

/// The art library, read once for all windows.
@MainActor @Observable
final class ArtStore {
    enum State {
        case unread, missing, reading, copying
        case ready(ArtLibrary)
    }

    static let shared = ArtStore()
    private(set) var state = State.unread
    @ObservationIgnored private let thumbnails = NSCache<NSString, CGImage>()

    var library: ArtLibrary? { if case .ready(let library) = state { library } else { nil } }

    func read() async {
        guard case .unread = state else { return }
        state = .reading
        let library = await Task.detached { try? ArtLibrary() }.value
        state = library.map { .ready($0) } ?? .missing
    }

    /// Asks where the old app and its CD are, and copies their art into our own folder.
    func setUp() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.applicationBundle, .folder]
        panel.allowsMultipleSelection = true
        panel.message = "Choose The Print Shop 2 and its art CD, or a folder that has them. Their art is copied; about 900 MB with all the photos and ready-made designs."
        panel.prompt = "Copy Art"
        guard panel.runModal() == .OK else { return }
        let sources = panel.urls
        state = .copying
        Task {
            do {
                try await Task.detached { try ArtLibrary.copy(from: sources) }.value
            } catch {
                NSAlert(error: error).runModal()
            }
            state = .unread
            await read()
            await DesignStore.shared.readAgain()
            await QuoteStore.shared.readAgain()
        }
    }

    func thumbnail(_ item: ArtItem) async -> CGImage? {
        if let image = thumbnails.object(forKey: item.id as NSString) { return image }
        guard let library else { return nil }
        let image = await Task.detached { Task.isCancelled ? nil : library.thumbnail(item, pixels: 200) }.value
        if let image { thumbnails.setObject(image, forKey: item.id as NSString) }
        return image
    }
}

/// The panel beside the page: search, choose a category, and drag to the page or double-click.
struct ArtBrowser: View {
    @Binding var kind: ArtLibrary.Kind
    let add: (ArtItem) -> Void
    @State private var store = ArtStore.shared
    @State private var text = ""
    @State private var category: Int?
    @State private var found: [ArtItem] = []

    var body: some View {
        Group {
            switch store.state {
            case .unread, .reading: ProgressView("Reading the art…")
            case .copying: ProgressView("Copying the art…")
            case .missing:
                ContentUnavailableView {
                    Label("No Art Yet", systemImage: "photo.stack")
                } description: {
                    Text("Fanfold can use the clip art and photos of The Print Shop 2. It keeps its own copy.")
                } actions: {
                    Button("Copy Art…") { store.setUp() }
                }
            case .ready(let library): browser(library)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await store.read() }
    }

    private func browser(_ library: ArtLibrary) -> some View {
        VStack(spacing: 8) {
            VStack(spacing: 8) {
                TextField("Search", text: $text, prompt: Text("Search the art")).textFieldStyle(.roundedBorder)
                Picker("Category", selection: $category) {
                    Text("All Categories").tag(Int?.none)
                    ForEach(library.categories) { Text($0.isGroup ? $0.name : "    " + $0.name).tag(Int?.some($0.id)) }
                }
                Picker("Kind", selection: $kind) {
                    Text("All").tag(ArtLibrary.Kind.all)
                    Text("Drawings").tag(ArtLibrary.Kind.drawings)
                    Text("Photos").tag(ArtLibrary.Kind.photos)
                    Text("Borders").tag(ArtLibrary.Kind.borders)
                    Text("Lines").tag(ArtLibrary.Kind.lines)
                }
            }
            .labelsHidden()
            .padding(.horizontal, 12)
            .padding(.top, 8)
            if !library.hasTrim, kind == .borders || kind == .lines {
                ContentUnavailableView {
                    Label("Not Copied Yet", systemImage: "square.dashed")
                } description: {
                    Text("Fanfold's copy of the art was made before it had borders and lines. Choose The Print Shop 2 to add them.")
                } actions: {
                    Button("Copy Art…") { store.setUp() }
                }
            } else if found.isEmpty {
                ContentUnavailableView.search(text: text)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 10) {
                        ForEach(found) { ArtCell(item: $0, library: library, add: add) }
                    }
                    .padding(.horizontal, 12)
                }
                // A new search starts at its top.
                .id("\(text) \(category ?? 0) \(kind)")
            }
            HStack {
                Text("\(found.count) found. Drag to the page, or double-click.")
                Spacer()
                if !library.hasPhotos {
                    Button("Add Art CD…") { store.setUp() }.help("Without the art CD, photos are only small previews and print blurry")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding([.horizontal, .bottom], 12)
        }
        .onChange(of: [text, "\(category ?? 0)", "\(kind)"], initial: true) { found = library.search(text, category: category, kind: kind) }
    }
}

private struct ArtCell: View {
    let item: ArtItem
    let library: ArtLibrary
    let add: (ArtItem) -> Void
    @State private var image: CGImage?

    var body: some View {
        VStack(spacing: 3) {
            Group {
                if let image {
                    Image(decorative: image, scale: 2).resizable().scaledToFit()
                } else {
                    Color.clear
                }
            }
            .padding(5)
            .frame(maxWidth: .infinity)
            .frame(height: 84)
            // Drawings are made for white paper, in dark mode too.
            .background(.white, in: .rect(cornerRadius: 6))
            Text(item.name).font(.caption2).lineLimit(1)
        }
        .contentShape(.rect)
        .help(item.name)
        .onTapGesture(count: 2) { add(item) }
        .onDrag { Self.provider(item, library) }
        .contextMenu { Button("Add to Page") { add(item) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { add(item) }
        .task(id: item.id) { image = await ArtStore.shared.thumbnail(item) }
    }

    /// The picture itself, so that it can be dropped in other apps too.
    static func provider(_ item: ArtItem, _ library: ArtLibrary) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.suggestedName = item.name
        if item.isTrim {
            // First, so that our own pages get a border and not a picture of one.
            provider.registerDataRepresentation(forTypeIdentifier: CanvasView.objectType.rawValue, visibility: .all) { done in
                do { done(try JSONEncoder().encode(library.clipping(item)), nil) } catch { done(nil, error) }
                return nil
            }
        }
        provider.registerDataRepresentation(for: UTType(filenameExtension: library.fileType(item)) ?? .image) { done in
            do { done(try library.picture(item).data, nil) } catch { done(nil, error) }
            return nil
        }
        return provider
    }
}
