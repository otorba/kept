import KeptCore
import KeptUI
import SwiftUI

struct SetView: View {
    let library: Library
    let entry: Vault.Entry
    let back: () -> Void
    let study: (StudyMode) -> Void
    let edit: (Bool) -> Void
    @State private var showingAside = false
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        let now = Date.now
        let stats = library.stats(for: entry, at: now)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button("Library", action: back).foregroundStyle(Palette.textSecondary)
                if !compact { Text("/").foregroundStyle(Palette.textSecondary) }
                if !compact { Text(entry.set.title).fontWeight(.semibold).lineLimit(1) }
                Spacer()
                Button("Edit set") { edit(false) }.buttonStyle(ActionStyle())
                Button("Add cards", systemImage: "plus") { edit(true) }.buttonStyle(ActionStyle(primary: true))
            }
            .header()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    adaptiveStack {
                        VStack(alignment: .leading, spacing: 6) {
                        Text(entry.set.title).font(.system(size: 26, weight: .bold))
                        Text("\(stats.active) \(stats.active == 1 ? "card" : "cards"). \(entry.set.kind.rawValue.capitalized).")
                            .foregroundStyle(Palette.textSecondary)
                        }
                        Spacer()
                        Toggle("Include in Review", isOn: Binding(get: { library.settings.included.contains(entry.id) },
                                                                 set: { updateMembership($0) }))
                            .padding(12).panel(radius: 10)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        StrengthBar(stats: stats)
                        StrengthLegend(stats: stats)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 16).panel()
                    if showingAside {
                        Text("These cards stay in the set. They do not appear in study sessions or count as due.")
                            .foregroundStyle(Palette.textSecondary)
                    } else if stats.active > 0 {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Study this set").fontWeight(.semibold)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 150 : 170), spacing: 12)], spacing: 12) {
                                ForEach(StudyMode.allCases, id: \.self) { mode in
                                    Button { study(mode) } label: {
                                        let primary = mode == .flashcards
                                        VStack(alignment: .leading, spacing: 7) {
                                            Image(systemName: mode.details.icon)
                                                .foregroundStyle(primary ? Color.white : Palette.accentText)
                                                .frame(width: 32, height: 32)
                                                .background(primary ? Palette.accent : Palette.sidebar, in: .rect(cornerRadius: 8))
                                            Text(mode.rawValue).font(.system(size: 14, weight: .semibold))
                                            Text(mode.details.description).font(.system(size: 12))
                                                .foregroundStyle(Palette.textEmphasis).fixedSize(horizontal: false, vertical: true)
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                                        .padding(14).panel(border: primary ? Palette.accent : Palette.border,
                                                           fill: primary ? Palette.accentSoft : Palette.surface)
                                    }
                                }
                            }
                        }
                    }
                    adaptiveStack {
                        Text(showingAside ? "Set aside" : "Cards").fontWeight(.semibold)
                        Spacer()
                        if showingAside && stats.active < entry.set.cards.count {
                            Button("Restore all") { restore(entry.set.cards) }.buttonStyle(ActionStyle())
                        }
                        Picker("Cards", selection: $showingAside) {
                            Text("Active \(stats.active)").tag(false)
                            Text("Set aside \(entry.set.cards.count - stats.active)").tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    LazyVStack(spacing: 0) {
                        #if os(macOS)
                        HStack(spacing: 14) {
                            Text("Term").frame(maxWidth: .infinity, alignment: .leading)
                            Text("Definition").frame(maxWidth: .infinity, alignment: .leading)
                            if showingAside {
                                Text("Set aside on").frame(width: 95, alignment: .leading)
                                Text("One check on").frame(width: 95, alignment: .leading)
                                Text("Action").frame(width: 76)
                            } else {
                                Text("Strength").frame(width: 98, alignment: .leading)
                                Text("Next review").frame(width: 110, alignment: .leading)
                            }
                        }
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        #endif
                        ForEach(entry.set.cards) { card in
                            let mark = library.mark(for: card.id, at: now)
                            if (mark != nil) == showingAside {
                                cardRow(card, mark: mark)
                            }
                        }
                    }
                    .panel()
                }
                .padding(.horizontal, compact ? 16 : 32).padding(.vertical, 28).frame(maxWidth: 1080)
            }
        }
        .disabled(saving)
        .fileAlert($error)
    }

    private func updateMembership(_ enabled: Bool) {
        saving = true
        Task {
            defer { saving = false }
            do {
                try await library.configure(entry, include: enabled)
            } catch { self.error = error.localizedDescription }
        }
    }

    private func restore(_ cards: [Card]) {
        saving = true
        Task {
            defer { saving = false }
            do {
                let now = Date.now
                for card in cards where library.mark(for: card.id, at: now) != nil {
                    try await library.record(ProgressEvent(at: now, card: card.id, kind: .restore))
                }
                if library.stats(for: entry, at: now).active == entry.set.cards.count { showingAside = false }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func cardRow(_ card: Card, mark: SetAside.Mark?) -> some View {
        let schedule = library.schedules[card.id]
        let level = schedule?.level ?? .new
        return adaptiveStack(spacing: 8) {
            Text(card.front).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)
            Text(card.back).frame(maxWidth: .infinity, alignment: .leading)
            if let mark {
                if compact { Text("Set aside on").font(.caption) }
                Text(mark.since, style: .date).frame(width: 95, alignment: .leading)
                if compact { Text("One check on").font(.caption) }
                Text(mark.returnsAt?.formatted(date: .abbreviated, time: .omitted) ?? "—")
                    .frame(width: 95, alignment: .leading)
                Button("Restore") { restore([card]) }.buttonStyle(ActionStyle()).frame(width: 76)
            } else {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(level.color).frame(width: 8, height: 8)
                    Text(level.name)
                }
                .frame(width: 98, alignment: .leading)
                Text(schedule.map { $0.due <= .now ? "Due now" : $0.due.formatted(.relative(presentation: .named)) } ?? "Not started")
                    .foregroundStyle(Palette.textSecondary).frame(width: 110, alignment: .leading)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .overlay(alignment: .top) { Palette.fill.frame(height: 1) }
    }
}
