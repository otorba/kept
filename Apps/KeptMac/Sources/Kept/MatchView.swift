import KeptCore
import KeptUI
import SwiftUI

struct MatchView: View {
    let library: Library
    let entry: Vault.Entry
    let finish: () -> Void
    @State private var round: MatchRound
    @State private var saving = false
    @State private var unsaved = false
    @State private var error: String?

    init(library: Library, entry: Vault.Entry, finish: @escaping () -> Void) {
        self.library = library
        self.entry = entry
        self.finish = finish
        _round = State(initialValue: MatchRound(cards: library.activeCards(in: entry)))
    }

    var body: some View {
        VStack(spacing: 0) {
            SessionHeader(title: entry.set.title, mode: "Match", finish: finish) {
                Text("\(round.matched.count) of ^[\(round.tiles.count / 2) pairs](inflect: true)")
            }
            ScrollView {
                VStack(spacing: 22) {
                    HStack {
                        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                            Text(clock(round.milliseconds)).monospacedDigit().font(.system(size: 32, weight: .bold))
                        }
                        Spacer()
                        if let best = library.bestTimes[entry.id] {
                            Text("Your best time for this set \(clock(best))").foregroundStyle(Palette.textSecondary)
                        }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 134 : 220), spacing: 14)], spacing: 14) {
                        ForEach(round.tiles) { tile in
                            let done = round.matched.contains(tile.card.id)
                            let active = round.selected?.id == tile.id
                            Button {
                                round.pick(tile)
                                if round.result != nil { save() }
                            } label: {
                                Group {
                                    if done { Image(systemName: "checkmark").foregroundStyle(Palette.accentText) }
                                    else { Text(tile.text).font(.system(size: tile.front ? 20 : 15, weight: tile.front ? .bold : .medium)) }
                                }
                                .multilineTextAlignment(.center).padding(18)
                                .frame(maxWidth: .infinity, minHeight: compact ? 100 : 140)
                                .panel(radius: 18, border: active ? Palette.accent : Palette.border,
                                       fill: active ? Palette.accentSoft : done ? Palette.inset : Palette.surface)
                            }
                            .disabled(done)
                        }
                    }
                    HStack {
                        Text("Pair terms and definitions. A wrong pair adds 1 second.").foregroundStyle(Palette.textSecondary)
                        Spacer()
                        if unsaved { Button("Retry", action: save).buttonStyle(ActionStyle(primary: true)) }
                        Button("Start again") { round = MatchRound(cards: library.activeCards(in: entry)); unsaved = false }
                            .buttonStyle(ActionStyle())
                    }
                }
                .frame(maxWidth: 1040).padding(24).frame(maxWidth: .infinity)
            }
        }
        .background(Palette.inset.ignoresSafeArea()).disabled(saving).fileAlert($error)
    }

    private func save() {
        guard let ms = round.result else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await library.record(.match(at: .now, set: entry.id, ms: ms))
                unsaved = false
            } catch {
                unsaved = true
                self.error = error.localizedDescription
            }
        }
    }

    private func clock(_ ms: Int) -> String { String(format: "%d:%02d", ms / 60000, ms / 1000 % 60) }
}
