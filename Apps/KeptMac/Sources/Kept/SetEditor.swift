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
    @State private var draft: CardSet
    @State private var saving = false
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
                Text("Library   /").foregroundStyle(Palette.textSecondary)
                Text(original == nil ? "New set" : "Edit set").fontWeight(.semibold)
                Spacer()
                Button("Cancel") { finish(saved ?? original) }.keyboardShortcut(.cancelAction)
                Button("Done", action: save).buttonStyle(ActionStyle(primary: true)).keyboardShortcut("s")
            }
            .header()
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack(alignment: .bottom, spacing: 24) {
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
                        HStack {
                            Text("Cards").fontWeight(.semibold)
                            Spacer()
                            Toggle("Include in Review", isOn: $include)
                            Button("Paste many cards") {
                                do {
                                    let rows = try CardImport.delimited(NSPasteboard.general.string(forType: .string) ?? "")
                                    draft.cards.insert(contentsOf: rows, at: draft.cards.count - 1)
                                } catch { self.error = error.localizedDescription }
                            }.buttonStyle(ActionStyle())
                        }
                        LazyVStack(spacing: 0) {
                            HStack(spacing: 12) {
                                Color.clear.frame(width: 36, height: 1)
                                Text("Term").frame(maxWidth: .infinity, alignment: .leading)
                                Text("Definition").frame(maxWidth: .infinity, alignment: .leading)
                                if draft.kind == .vocabulary {
                                    Text("Example").frame(maxWidth: .infinity, alignment: .leading)
                                }
                                Color.clear.frame(width: 28, height: 1)
                            }
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                            .padding(12)
                            ForEach(draft.cards.enumerated(), id: \.element.id) { index, card in
                                row(index, card: $draft.cards[index]).id(card.id)
                            }
                        }
                        .panel()
                        Text("Press Tab to go to the next field. Press Return in the last field to add the card.")
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .padding(.horizontal, 32).padding(.vertical, 28).frame(maxWidth: 1080)
                }
                .onAppear {
                    if addCards, let last = draft.cards.last {
                        reader.scrollTo(last.id)
                        focus = .front(last.id)
                    } else { focus = .title }
                }
                .onChange(of: draft.cards.last?.id) { _, id in
                    if let id { reader.scrollTo(id, anchor: .bottom) }
                }
            }
        }
        .disabled(saving)
        .fileAlert($error)
    }

    private func row(_ index: Int, card: Binding<Card>) -> some View {
        let id = card.wrappedValue.id
        let last = index == draft.cards.count - 1
        return HStack(spacing: 12) {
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
            Button(last ? "Add card" : "Delete card", systemImage: last ? "plus" : "xmark") {
                if last { advance(index) } else { draft.cards.remove(at: index) }
            }
            .labelStyle(.iconOnly).frame(width: 28, height: 28).foregroundStyle(Palette.accentText)
        }
        .textFieldStyle(.plain).padding(.horizontal, 12).padding(.vertical, 9)
        .overlay(alignment: .top) { Palette.fill.frame(height: 1) }
    }

    private func advance(_ index: Int) {
        if index == draft.cards.count - 1 {
            let card = draft.cards[index]
            guard !card.front.allSatisfy(\.isWhitespace), !card.back.allSatisfy(\.isWhitespace) else { return }
            draft.cards.append(Card(id: .random(), front: "", back: ""))
        }
        focus = .front(draft.cards[index + 1].id)
    }

    private func save() {
        var set = draft
        if let last = set.cards.last, last.front.isEmpty, last.back.isEmpty, last.example == nil {
            set.cards.removeLast()
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                let entry = try await library.save(set, replacing: saved ?? original)
                saved = entry
                try await library.configure(entry, include: include)
                finish(entry)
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
