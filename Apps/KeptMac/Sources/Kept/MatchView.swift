import KeptCore
import KeptUI
import SwiftUI

struct MatchView: View {
    let library: Library
    let entry: Vault.Entry
    let completed: () -> Void
    let finish: () -> Void
    @State private var round: MatchRound
    @State private var saving = false
    @State private var unsaved = false
    @State private var error: String?

    init(library: Library, entry: Vault.Entry, completed: @escaping () -> Void, finish: @escaping () -> Void) {
        self.library = library
        self.entry = entry
        self.completed = completed
        self.finish = finish
        _round = State(initialValue: MatchRound(cards: library.activeCards(in: entry)))
    }

    var body: some View {
        VStack(spacing: 0) {
            SessionHeader(title: entry.set.title, mode: "Match", finish: finish) {
                if compact { timer }
                Text("\(round.matched.count) of ^[\(round.tiles.count / 2) pairs](inflect: true)")
            }
            ScrollView {
                VStack(spacing: 22) {
                    if !compact {
                        HStack {
                            timer
                            Spacer()
                            bestTime
                        }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 134 : 220), spacing: compact ? 10 : 14)],
                              spacing: compact ? 10 : 14) {
                        ForEach(round.tiles) { tile in
                            let done = round.matched.contains(tile.card.id)
                            let active = round.selected?.id == tile.id
                            Button {
                                let correct = round.pick(tile)
                                if round.result != nil { save() }
                                else if let correct { StudyAudio.shared.play(correct ? .correct : .wrong) }
                            } label: {
                                let shape = RoundedRectangle(cornerRadius: 18)
                                VStack(spacing: 5) {
                                    Text(tile.text)
                                        .font(.system(size: tile.front ? (compact ? 17 : 20) : (compact ? 14 : 15),
                                                      weight: tile.front ? .bold : .medium))
                                        .fixedSize(horizontal: false, vertical: true)
                                    if done { Image(systemName: "checkmark").font(.caption.bold()) }
                                }
                                .multilineTextAlignment(.center)
                                .foregroundStyle(done ? Palette.textSecondary : Palette.textPrimary)
                                .padding(compact ? 8 : 18)
                                .frame(maxWidth: .infinity, minHeight: compact ? 94 : 140)
                                .background(active ? Palette.accentSoft : done ? Palette.inset : Palette.surface, in: shape)
                                .overlay(shape.strokeBorder(active ? Palette.accent : done ? Palette.muted : Palette.border,
                                                            style: StrokeStyle(lineWidth: active ? 2 : 1, dash: done ? [4, 3] : [])))
                                .contentShape(shape)
                            }
                            .accessibilityLabel(tile.text)
                            .disabled(done)
                        }
                    }
                    if compact { bestTime }
                    HStack {
                        Text("Pair terms and definitions. A wrong pair adds 1 second.").foregroundStyle(Palette.textSecondary)
                        Spacer()
                        if unsaved { Button("Retry", action: save).buttonStyle(ActionStyle(primary: true)) }
                        Button("Start again") { round = MatchRound(cards: library.activeCards(in: entry)); unsaved = false }
                            .buttonStyle(ActionStyle())
                    }
                }
                .frame(maxWidth: 1040).padding(compact ? 14 : 24).frame(maxWidth: .infinity)
            }
        }
        .background(Palette.inset.ignoresSafeArea()).disabled(saving).fileAlert($error)
    }

    private var timer: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            Text(clock(round.milliseconds)).monospacedDigit().font(.system(size: compact ? 28 : 32, weight: .bold))
        }
    }

    @ViewBuilder private var bestTime: some View {
        if let best = library.bestTimes[entry.id] {
            Text("Your best time for this set \(clock(best))").foregroundStyle(Palette.textSecondary)
        }
    }

    private func save() {
        saving = true
        Task {
            defer { saving = false }
            do {
                try await round.save(to: library, set: entry.id)
                unsaved = false
                completed()
            } catch {
                unsaved = true
                self.error = error.localizedDescription
            }
        }
    }

    private func clock(_ ms: Int) -> String { String(format: "%d:%02d", ms / 60000, ms / 1000 % 60) }
}
