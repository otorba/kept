import KeptCore
import KeptUI
import SwiftUI
import UniformTypeIdentifiers

struct ImportView: View {
    private enum Source: String, CaseIterable {
        case anki = "Anki deck", json = "AI-generated set", text = "CSV or text"

        var hint: String {
            switch self {
            case .anki: "Basic Front and Back notes from an .apkg file."
            case .json: "Copy the prompt and paste the assistant’s answer."
            case .text: "Term, definition and optional example on each line."
            }
        }
    }

    let library: Library
    let finish: (Vault.Entry?, Bool) -> Void
    @State private var source = Source.json
    @State private var input = ""
    @State private var title = ""
    @State private var kind = SetKind.vocabulary
    @State private var cards: [Card] = []
    @State private var skipped: [String: Int] = [:]
    @State private var picking = false
    @State private var include = false
    @State private var sort = true
    @State private var busy = false
    @State private var saved: Vault.Entry?
    @State private var duplicate: String?
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Import").font(.headline)
                Spacer()
                Button(saved == nil ? "Cancel" : "Open saved set") { finish(saved, false) }
            }
            .header()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Where do the cards come from?").bold()
                        HStack(spacing: 12) {
                            ForEach(Source.allCases.filter { !compact || $0 != .anki }, id: \.self) { item in
                                Button { select(item) } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(item.rawValue).font(.headline)
                                        Text(item.hint).foregroundStyle(Palette.textSecondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
                                    .padding(14).panel(border: source == item ? Palette.accent : Palette.border,
                                                       fill: source == item ? Palette.accentSoft : Palette.surface)
                                }
                            }
                        }
                        if source == .json {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("Copy the prompt").bold()
                                    Spacer()
                                    Button("Copy prompt", systemImage: "doc.on.doc") {
                                        Clipboard.text = CardImport.prompt
                                    }.buttonStyle(ActionStyle())
                                }
                                Text(CardImport.prompt).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                            }.padding(16).panel()
                        }
                        if source != .anki {
                            TextEditor(text: $input).font(.system(size: 13, design: .monospaced))
                                .scrollContentBackground(.hidden).padding(10).frame(height: 148).panel()
                        }
                        adaptiveStack {
                            Button("Choose file", systemImage: "folder", action: choose).buttonStyle(ActionStyle())
                            if source != .anki {
                                Button("Paste from clipboard") { input = Clipboard.text }
                                    .buttonStyle(ActionStyle())
                                Spacer()
                                Button("Check", action: parse).buttonStyle(ActionStyle(primary: true)).disabled(input.isEmpty)
                            }
                            if busy { ProgressView().controlSize(.small) }
                        }
                        if !cards.isEmpty || !skipped.isEmpty { preview }
                    }
                    .disabled(saved != nil)
                    if !cards.isEmpty {
                        adaptiveStack {
                            Toggle("Include in Review", isOn: $include)
                            Toggle("Sort after import", isOn: $sort)
                            Spacer()
                            Button(saved != nil ? "Retry settings" : sort ? "Import and sort" : "Import", action: { save() })
                                .buttonStyle(ActionStyle(primary: true)).disabled(title.allSatisfy(\.isWhitespace))
                        }
                    }
                }
                .padding(compact ? 16 : 32).frame(maxWidth: 1080)
            }
        }
        #if os(iOS)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .commaSeparatedText, .plainText, .tabSeparatedText]) { result in
            do { read(try result.get()) } catch { self.error = error.localizedDescription }
        }
        #endif
        .onChange(of: input) { cards = []; skipped = [:] }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, !busy, saved == nil else { return false }
            read(url)
            return true
        }
        .disabled(busy).fileAlert($error)
        .duplicateWarning($duplicate) { save(allowRepeatedTerms: true) }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("^[\(cards.count) cards](inflect: true) found").font(.headline)
            ForEach(skipped.keys.sorted(), id: \.self) { reason in
                Text("Skipped \(skipped[reason, default: 0]) • \(reason)").foregroundStyle(Palette.warnText)
            }
            if !cards.isEmpty {
                adaptiveStack {
                    TextField("Set name", text: $title).textFieldStyle(.roundedBorder)
                    Picker("Kind", selection: $kind) {
                        ForEach(SetKind.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }.frame(width: 200)
                }
                ForEach(cards.prefix(3)) { card in
                    HStack { Text(card.front).bold(); Spacer(); Text(card.back) }
                }
                if cards.count > 3 { Text("and \(cards.count - 3) more").foregroundStyle(Palette.textSecondary) }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).panel()
    }

    private func select(_ item: Source) {
        source = item
        input = ""
        title = ""
        cards = []
        skipped = [:]
    }

    private func choose() {
        #if os(iOS)
        picking = true
        #else
        let picker = NSOpenPanel()
        picker.allowedContentTypes = source == .anki ? [UTType(filenameExtension: "apkg") ?? .data]
            : source == .json ? [.json] : [.commaSeparatedText, .plainText, .tabSeparatedText]
        if picker.runModal() == .OK, let url = picker.url { read(url) }
        #endif
    }

    private func read(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        #if os(iOS)
        guard ext != "apkg" else { error = "Import Anki decks on your Mac."; return }
        #endif
        select(ext == "apkg" ? .anki : ext == "json" ? .json : .text)
        title = url.deletingPathExtension().lastPathComponent
        busy = true
        Task {
            defer { busy = false }
            do {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                #if os(macOS)
                if source == .anki {
                    let result = try await Task.detached { try CardImport.anki(url) }.value
                    cards = result.cards
                    skipped = result.skipped
                    return
                }
                #endif
                input = try await Task.detached { try String(contentsOf: url, encoding: .utf8) }.value
            } catch { self.error = error.localizedDescription }
        }
    }

    private func parse() {
        let text = input
        busy = true
        Task {
            defer { busy = false }
            do {
                if source == .json {
                    let set = try await Task.detached { try SetFile.decode(Data(text.utf8)).set }.value
                    title = set.title
                    kind = set.kind
                    cards = set.cards
                } else {
                    cards = try await Task.detached { try CardImport.delimited(text) }.value
                }
            } catch { self.error = "Check your pasted cards. \(error)" }
        }
    }

    private func save(allowRepeatedTerms: Bool = false) {
        busy = true
        Task {
            defer { busy = false }
            do {
                if saved == nil {
                    let set = CardSet(title: title, kind: kind, cards: cards)
                    saved = try await library.save(set, replacing: nil, allowRepeatedTerms: allowRepeatedTerms)
                }
                guard let saved else { return }
                try await library.configure(saved, include: include, sort: sort)
                finish(saved, sort)
            } catch let Vault.LibraryError.duplicateTerm(term, title) {
                duplicate = Vault.LibraryError.duplicateTerm(term, title).localizedDescription
            } catch {
                self.error = saved == nil ? error.localizedDescription : "The set was saved. \(error.localizedDescription)"
            }
        }
    }
}
