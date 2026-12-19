import KeptCore
import KeptUI
import SwiftUI

@Observable @MainActor
final class SortSession {
    let entry: Vault.Entry
    private let library: Library
    private let cards: [Card]
    private var index = 0
    private(set) var counts: [ProgressEvent.Kind: Int] = [:]
    private(set) var pending: ProgressEvent?
    private(set) var saving = false

    init(library: Library, entry: Vault.Entry) {
        self.entry = entry
        self.library = library
        var counts: [ProgressEvent.Kind: Int] = [:]
        cards = entry.set.cards.filter { card in
            if let placement = library.progress.placements[card.id] {
                counts[placement, default: 0] += 1
                return false
            }
            return true
        }
        self.counts = counts
    }

    var current: Card? { cards.indices.contains(index) ? cards[index] : nil }
    var sorted: Int { entry.set.cards.count - cards.count + index }

    func undo() {
        guard let kind = pending?.kind, !saving else { return }
        counts[kind, default: 0] -= 1
        pending = nil
        index -= 1
    }

    func step(_ choice: ProgressEvent.Kind?) async throws {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        if let pending {
            try await library.record(pending)
            self.pending = nil
        }
        if let choice, let current {
            let event = ProgressEvent(at: .now, card: current.id, kind: choice)
            if index + 1 == cards.count { try await library.record(event) }
            else { pending = event }
            counts[choice, default: 0] += 1
            index += 1
        }
        if current == nil {
            var next = library.settings
            next.sorting.remove(entry.id)
            try await library.update(next)
        }
    }
}

struct SortView: View {
    let session: SortSession
    let finish: () -> Void
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            SessionHeader(title: session.entry.set.title, mode: "Sort the imported cards",
                          back: "Stop and continue later", finish: { step(nil) }) {
                Text("\(min(session.sorted + 1, session.entry.set.cards.count)) of \(session.entry.set.cards.count)")
            }
            ProgressView(value: Double(session.sorted), total: Double(session.entry.set.cards.count))
            ScrollView {
                VStack(spacing: compact ? 14 : 24) {
                    if compact {
                        Text("**Sort the cards**  \(session.entry.set.title)")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let card = session.current {
                        VStack(spacing: 18) {
                            Text(card.front).font(.system(size: 40, weight: .bold))
                            Text(card.back).font(.system(size: 24, weight: .medium))
                            if let example = card.example { Text(example).italic().foregroundStyle(Palette.textSecondary) }
                        }
                        .multilineTextAlignment(.center).padding(32)
                        .frame(maxWidth: .infinity, minHeight: 320).panel(radius: 24)
                        adaptiveStack {
                            option("New to me", "Stays New", .sort(.new), "1")
                            option("I know it a little", "Starts at Familiar", .sort(.familiar), "2")
                            option("I know it well", "Set aside", .aside, "3")
                        }
                        HStack(spacing: compact ? 8 : 20) {
                            Text("\(session.counts[.sort(.new), default: 0]) New")
                            Text("\(session.counts[.sort(.familiar), default: 0]) Familiar")
                            Text("\(session.counts[.aside, default: 0]) Set aside")
                            Spacer(minLength: 0)
                            Button(compact ? "Undo" : "Undo the last card", action: session.undo)
                                .buttonStyle(ActionStyle()).keyboardShortcut("z")
                                .disabled(session.pending == nil).opacity(session.pending == nil ? 0.5 : 1)
                        }.font(compact ? .footnote : .body).monospacedDigit()
                    } else {
                        Button("Done") { step(nil) }.buttonStyle(ActionStyle(primary: true))
                    }
                }.frame(maxWidth: 720).padding(.horizontal, compact ? 16 : 0).padding(.vertical, compact ? 12 : 56).frame(maxWidth: .infinity)
            }
        }
        .background(Palette.inset.ignoresSafeArea()).disabled(session.saving).fileAlert($error)
    }

    private func option(_ title: String, _ detail: String, _ kind: ProgressEvent.Kind, _ key: Character) -> some View {
        Button { step(kind) } label: {
            let layout = compact ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout(spacing: 6))
            layout {
                Text(title).font(.headline)
                if compact { Spacer(minLength: 0) }
                Text(compact ? detail : "\(detail) - key \(String(key))")
                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
            }
            .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: compact ? 58 : 70).panel()
        }.keyboardShortcut(KeyEquivalent(key), modifiers: [])
    }

    private func step(_ choice: ProgressEvent.Kind?) {
        Task {
            do {
                try await session.step(choice)
                if choice == nil || session.current == nil { finish() }
            } catch { self.error = error.localizedDescription }
        }
    }
}
