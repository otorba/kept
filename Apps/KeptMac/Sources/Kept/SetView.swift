import KeptCore
import KeptUI
import SwiftUI

struct SetView: View {
    let library: Library
    let entry: Vault.Entry
    let back: () -> Void
    let edit: (Bool) -> Void

    var body: some View {
        let now = Date.now
        let stats = library.stats(for: entry, at: now)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button("Library", action: back).foregroundStyle(Palette.textSecondary)
                Text("/").foregroundStyle(Palette.textSecondary)
                Text(entry.set.title).fontWeight(.semibold).lineLimit(1)
                Spacer()
                Button("Edit set") { edit(false) }.buttonStyle(ActionStyle())
                Button("Add cards", systemImage: "plus") { edit(true) }.buttonStyle(ActionStyle(primary: true))
            }
            .header()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(entry.set.title).font(.system(size: 26, weight: .bold))
                        Text("\(stats.active) \(stats.active == 1 ? "card" : "cards"). \(entry.set.kind.rawValue.capitalized).")
                            .foregroundStyle(Palette.textSecondary)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        StrengthBar(stats: stats)
                        StrengthLegend(stats: stats)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 16).panel()
                    Text("Cards").fontWeight(.semibold)
                    LazyVStack(spacing: 0) {
                        HStack(spacing: 14) {
                            Text("Term").frame(maxWidth: .infinity, alignment: .leading)
                            Text("Definition").frame(maxWidth: .infinity, alignment: .leading)
                            Text("Strength").frame(width: 98, alignment: .leading)
                            Text("Next review").frame(width: 110, alignment: .leading)
                        }
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        ForEach(entry.set.cards) { card in
                            if library.aside.mark(for: card.id, at: now, bringsBack: true) == nil {
                                cardRow(card)
                            }
                        }
                    }
                    .panel()
                }
                .padding(.horizontal, 32).padding(.vertical, 28).frame(maxWidth: 1080)
            }
        }
    }

    private func cardRow(_ card: Card) -> some View {
        let schedule = library.schedules[card.id]
        let level = schedule?.level ?? .new
        return HStack(spacing: 14) {
            Text(card.front).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)
            Text(card.back).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(level.color).frame(width: 8, height: 8)
                Text(level.name)
            }
            .frame(width: 98, alignment: .leading)
            Text(schedule.map { $0.due <= .now ? "Due now" : $0.due.formatted(.relative(presentation: .named)) } ?? "Not started")
                .foregroundStyle(Palette.textSecondary).frame(width: 110, alignment: .leading)
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .overlay(alignment: .top) { Palette.fill.frame(height: 1) }
    }
}
