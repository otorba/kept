import KeptCore
import KeptUI
import SwiftUI

struct SetEditor: View {
    let library: Library
    let original: Vault.Entry?
    let addCards: Bool
    let finish: (Vault.Entry?) -> Void
    @State private var include: Bool
    @State private var saved: Vault.Entry?
    @State private var expanded = Set<CardID>()
    @State private var draft: CardSet
    @State private var saving = false
    @State private var confirmingDelete = false
    @State private var duplicate: String?
    @State private var error: String?
    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case title, front(CardID), back(CardID), example(CardID)
    }

    init(library: Library, original: Vault.Entry?, addCards: Bool, finish: @escaping (Vault.Entry?) -> Void) {
        self.library = library
        self.original = original
        _include = State(initialValue: original.map { library.settings.included.contains($0.id) } ?? false)
        self.addCards = addCards
        self.finish = finish
        var set = original?.set ?? CardSet(title: "", kind: .vocabulary, cards: [])
        set.cards.append(Card(id: .random(), front: "", back: ""))
        _draft = State(initialValue: set)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if !compact { Text("Library   /").foregroundStyle(Palette.textSecondary) }
                Text(original == nil ? "New set" : "Edit set").fontWeight(.semibold)
                Spacer()
                if original != nil && !addCards {
                    Button("Delete set", systemImage: "trash", role: .destructive) {
                        confirmingDelete = true
                    }
                    .labelStyle(.iconOnly).foregroundStyle(.red)
                    .frame(width: 44, height: 44).contentShape(Rectangle()).help("Delete set")
                }
                Button("Cancel") { finish(saved ?? original) }.keyboardShortcut(.cancelAction)
                Button("Done", action: { save() }).buttonStyle(ActionStyle(primary: true)).keyboardShortcut("s")
            }
            .header()
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        adaptiveStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Set name").font(.caption).foregroundStyle(Palette.textSecondary)
                                TextField("Set name", text: $draft.title)
                                    .font(.system(size: 20, weight: .bold)).textFieldStyle(.plain)
                                    .focused($focus, equals: .title)
                                    .onSubmit { focus = draft.cards.first.map { .front($0.id) } }
                                    .padding(.horizontal, 14).frame(height: 44)
                                    .panel(radius: 10, border: focus == .title ? Palette.accent : Palette.border)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Kind").font(.caption).foregroundStyle(Palette.textSecondary)
                                Picker("Kind", selection: $draft.kind) {
                                    ForEach(SetKind.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                                }
                                .labelsHidden().pickerStyle(.segmented).controlSize(.large).frame(width: 210, height: 44)
                            }
                        }
                        adaptiveStack {
                            Text("Cards").fontWeight(.semibold)
                            Spacer()
                            Toggle("Include in Review", isOn: $include)
                            Button("Paste many cards") {
                                do {
                                    let rows = try CardImport.delimited(Clipboard.text)
                                    draft.cards.insert(contentsOf: rows, at: draft.cards.count - 1)
                                } catch { self.error = error.localizedDescription }
                            }.buttonStyle(ActionStyle())
                        }
                        LazyVStack(spacing: 0) {
                            #if os(macOS)
                            HStack(spacing: 12) {
                                Color.clear.frame(width: 36, height: 1)
                                Text("Term").frame(maxWidth: .infinity, alignment: .leading)
                                Text("Definition").frame(maxWidth: .infinity, alignment: .leading)
                                if draft.kind == .vocabulary {
                                    Text("Example").frame(maxWidth: .infinity, alignment: .leading)
                                }
                                Color.clear.frame(width: draft.kind == .vocabulary ? 68 : 28, height: 1)
                            }
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                            .padding(12)
                            #endif
                            ForEach(draft.cards.enumerated(), id: \.element.id) { index, card in
                                VStack(alignment: .leading, spacing: 0) {
                                    row(index, card: $draft.cards[index])
                                    if draft.kind == .vocabulary && expanded.contains(card.id) {
                                        extraFields($draft.cards[index])
                                    }
                                }.id(card.id)
                            }
                        }
                        .panel()
                        #if os(macOS)
                        Text("Press Tab to go to the next field. Press Return in the last field to add the card.")
                            .foregroundStyle(Palette.textSecondary)
                        #endif
                    }
                    .padding(.horizontal, compact ? 16 : 32).padding(.vertical, 28).frame(maxWidth: 1080)
                }
                .onAppear {
                    if addCards, let last = draft.cards.last {
                        reader.scrollTo(last.id)
                        focus = .front(last.id)
                    } else if !compact || original == nil { focus = .title }
                }
                .onChange(of: draft.cards.last?.id) { _, id in
                    if let id { reader.scrollTo(id, anchor: .bottom) }
                }
            }
        }
        .disabled(saving)
        .alert("Delete “\((saved ?? original)?.set.title ?? "")”?", isPresented: $confirmingDelete) {
            Button("Keep set", role: .cancel) {}
            Button("Delete", role: .destructive) {
                guard let entry = saved ?? original else { return }
                saving = true
                Task {
                    defer { saving = false }
                    do {
                        try await library.delete(entry)
                        finish(nil)
                    } catch { self.error = error.localizedDescription }
                }
            }
        } message: {
            Text("This removes the set from this vault on all synced devices. Kept saves a backup first. Unsaved edits are discarded.")
        }
        .fileAlert($error)
        .duplicateWarning($duplicate) { save(allowRepeatedTerms: true) }
    }

    private func row(_ index: Int, card: Binding<Card>) -> some View {
        let id = card.wrappedValue.id
        let last = index == draft.cards.count - 1
        return adaptiveStack {
            Text(last ? "New" : "\(index + 1)").foregroundStyle(Palette.textSecondary).frame(width: 36)
            TextField("Term", text: card.front).fontWeight(.semibold)
                .focused($focus, equals: .front(id)).onSubmit { focus = .back(id) }
            TextField("Definition", text: card.back)
                .focused($focus, equals: .back(id)).onSubmit {
                    if draft.kind == .vocabulary { focus = .example(id) } else { advance(index) }
                }
            if draft.kind == .vocabulary {
                TextField("Example", text: Binding(get: { card.wrappedValue.example ?? "" },
                                                   set: { card.wrappedValue.example = $0.isEmpty ? nil : $0 }))
                    .focused($focus, equals: .example(id)).onSubmit { advance(index) }
            }
            HStack(spacing: 12) {
                if draft.kind == .vocabulary {
                    Button {
                        if !expanded.insert(id).inserted { expanded.remove(id) }
                    } label: {
                        Label("Answers and examples", systemImage: expanded.contains(id) ? "chevron.up" : "text.badge.plus")
                            .frame(minHeight: compact ? 44 : 28).contentShape(Rectangle())
                    }
                    .accessibilityLabel("More answers and examples")
                    #if os(macOS)
                    .labelStyle(.iconOnly).frame(width: 28, height: 28)
                    #endif
                    .help("More answers and examples")
                    .foregroundStyle(Palette.accentText)
                }
                Button {
                    if last { advance(index) } else { draft.cards.remove(at: index) }
                } label: {
                    Label(last ? "Add card" : "Delete card", systemImage: last ? "plus" : "xmark")
                        .frame(minHeight: compact ? 44 : 28).contentShape(Rectangle())
                }
                #if os(macOS)
                .labelStyle(.iconOnly).frame(width: 28, height: 28)
                #endif
                .foregroundStyle(Palette.accentText)
            }
            #if os(iOS)
            .font(.subheadline)
            #endif
        }
        #if os(macOS)
        .textFieldStyle(.plain)
        #else
        .textFieldStyle(.roundedBorder)
        #endif
        .padding(.horizontal, 12).padding(.vertical, 9)
        .overlay(alignment: .top) { Palette.fill.frame(height: 1) }
    }

    private func extraFields(_ card: Binding<Card>) -> some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 12) {
            extraList(card.alternatives, field: "Alternative answer", action: "Add answer")
            extraList(card.examples, field: "Additional example", action: "Add example")
        }
        .padding(.horizontal, compact ? 12 : 60).padding(.bottom, 16)
    }

    @ViewBuilder private func extraList(_ values: Binding<[String]>, field: String, action: String) -> some View {
        ForEach(values.indices, id: \.self) { i in
            HStack {
                TextField(field, text: values[i], axis: .vertical)
                    .accessibilityIdentifier(field)
                    .textFieldStyle(.roundedBorder)
                Button {
                    values.wrappedValue.remove(at: i)
                } label: {
                    Label("Remove \(field.lowercased())", systemImage: "minus.circle")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: compact ? 44 : 20, minHeight: compact ? 44 : 20)
                        .contentShape(Rectangle())
                }
            }
        }
        Button {
            values.wrappedValue.append("")
        } label: {
            Label(action, systemImage: "plus.circle")
                .frame(minHeight: compact ? 44 : 20).contentShape(Rectangle())
        }
        .foregroundStyle(Palette.accentText)
    }

    private func advance(_ index: Int) {
        if index == draft.cards.count - 1 {
            let card = draft.cards[index]
            guard !card.front.allSatisfy(\.isWhitespace), !card.back.allSatisfy(\.isWhitespace) else { return }
            draft.cards.append(Card(id: .random(), front: "", back: ""))
        }
        focus = .front(draft.cards[index + 1].id)
    }

    private func save(allowRepeatedTerms: Bool = false) {
        var set = draft
        if let last = set.cards.last, last.front.isEmpty, last.back.isEmpty, last.example == nil,
           (last.examples + last.alternatives).allSatisfy({ $0.allSatisfy(\.isWhitespace) }) {
            set.cards.removeLast()
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                let entry = try await library.save(set, replacing: saved ?? original, allowRepeatedTerms: allowRepeatedTerms)
                saved = entry
                try await library.configure(entry, include: include)
                finish(entry)
            } catch let Vault.LibraryError.duplicateTerm(term, title) {
                duplicate = Vault.LibraryError.duplicateTerm(term, title).localizedDescription
            } catch SetFileError.emptyTitle {
                error = "Enter a set name."
                focus = .title
            } catch SetFileError.emptyFront(let index), SetFileError.emptyBack(let index) {
                error = "Enter both a term and a definition for card \(index + 1)."
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
