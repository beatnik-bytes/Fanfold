import FanfoldKit
import SwiftUI

/// The old app's quotes and verses, read once for all windows, when first asked for.
@MainActor @Observable
final class QuoteStore {
    static let shared = QuoteStore()
    /// Nil until they are read.
    private(set) var library: QuoteLibrary?

    func read() async {
        guard library == nil else { return }
        library = await Task.detached { QuoteLibrary() }.value
    }

    /// After more has been copied.
    func readAgain() async {
        guard library != nil else { return }
        library = nil
        await read()
    }
}

/// Finds a quote or verse, and puts it on the page or in the text being written.
struct QuoteChooser: View {
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @State private var store = QuoteStore.shared
    @State private var text = ""
    @State private var category: Int?
    @State private var chosen: Quote.ID?
    @State private var hasAuthor = true

    var body: some View {
        VStack(spacing: 14) {
            Text("Quotes and Verses").font(.title2.bold())
            Group {
                if case .copying = ArtStore.shared.state {
                    ProgressView("Copying…")
                } else if let library = store.library {
                    if library.quotes.isEmpty { missing } else { chooser(library) }
                } else {
                    ProgressView("Reading the quotes…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                Toggle("With the author’s name", isOn: $hasAuthor).disabled(quote.map { $0.withoutAuthor == $0.text } ?? true)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                if let place = editor.quotePlace {
                    Button("New Text Box") { add(nil) }.disabled(quote == nil)
                    Button(place == .cursor ? "Insert at Cursor" : "Replace Text") { add(place) }.keyboardShortcut(.defaultAction).disabled(quote == nil)
                } else {
                    Button("Add to Page") { add(nil) }.keyboardShortcut(.defaultAction).disabled(quote == nil)
                }
            }
        }
        .padding(24)
        .frame(width: 720, height: 520)
        .task { await store.read() }
    }

    private var quote: Quote? { chosen.flatMap { id in store.library?.quotes.first { $0.id == id } } }
    private func words(_ quote: Quote) -> String { hasAuthor ? quote.text : quote.withoutAuthor }

    private func add(_ place: Editor.QuotePlace?) {
        guard let quote else { return }
        dismiss()
        editor.addQuote(words(quote), at: place)
    }

    private var missing: some View {
        ContentUnavailableView {
            Label("No Quotes Yet", systemImage: "text.quote")
        } description: {
            Text("Fanfold can use the quotes and verses of The Print Shop 2. It keeps its own copy. Choose the old app again, even if its art is here already.")
        } actions: {
            Button("Copy Art and Quotes…") { ArtStore.shared.setUp() }
        }
    }

    private func chooser(_ library: QuoteLibrary) -> some View {
        let found = library.search(text, category: category)
        return VStack(spacing: 10) {
            HStack {
                Picker("Category", selection: $category) {
                    Text("All Categories").tag(Int?.none)
                    ForEach(library.categories) { Text($0.isGroup ? $0.name : "    " + $0.name).tag(Int?.some($0.id)) }
                }
                .labelsHidden()
                .frame(width: 230)
                TextField("Search", text: $text, prompt: Text("Search words, such as friend or Twain")).textFieldStyle(.roundedBorder)
                Text("\(found.count) found").font(.caption).foregroundStyle(.secondary).frame(width: 70, alignment: .trailing)
            }
            HStack(spacing: 12) {
                List(found, selection: $chosen) { Text($0.title).lineLimit(1) }
                    .frame(width: 230)
                    .clipShape(.rect(cornerRadius: 8))
                ScrollView {
                    if let quote {
                        Text(words(quote)).font(.title3).multilineTextAlignment(.center).textSelection(.enabled).frame(maxWidth: .infinity).padding(20)
                    } else {
                        Text(found.isEmpty ? "Nothing found" : "Choose one to read it").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(20)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 8))
            }
        }
        // What isn't in the list can't be the one that is added.
        .onChange(of: [text, "\(category ?? 0)"]) { if !library.search(text, category: category).contains(where: { $0.id == chosen }) { chosen = nil } }
    }
}
