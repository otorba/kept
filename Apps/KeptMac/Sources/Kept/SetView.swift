import KeptCore
import KeptUI
import SwiftUI

struct SetView: View {
    let library: Library
    let entry: Vault.Entry
    let due: Int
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
                VStack(alignment: .leading, spacing: compact ? 14 : 28) {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(entry.set.title).font(.system(size: 26, weight: .bold))
                            HStack(spacing: 5) {
                                Text("^[\(stats.active) cards](inflect: true).")
                                if !compact { Text("\(entry.set.kind.rawValue.capitalized).") }
                                if library.settings.included.contains(entry.id) {
                                    Text("\(due) due today.").fontWeight(.semibold).foregroundStyle(Palette.warnText)
                                }
                            }.font(compact ? .subheadline : .body).foregroundStyle(Palette.textSecondary)
                        }
                        Spacer()
                        if !compact { membership }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        StrengthBar(stats: stats)
                        StrengthLegend(stats: stats)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14).panel(radius: compact ? 18 : 12)
                    if showingAside {
                        Text("These cards stay in the set. They do not appear in study sessions or count as due.")
                            .foregroundStyle(Palette.textSecondary)
                    } else if stats.active > 0 {
                        modeSection("Study this set", modes: [.study, .flashcards])
                        modeSection("Choose one mode", modes: singleModes)
                    }
                    if compact { membership }
                    HStack {
                        if !compact { Text(showingAside ? "Set aside" : "Cards").fontWeight(.semibold); Spacer() }
                        if showingAside && stats.active < entry.set.cards.count {
                            Button("Restore all") { restore(entry.set.cards) }.buttonStyle(ActionStyle())
                        }
                        Picker("Cards", selection: $showingAside) {
                            Text("Active \(stats.active)").tag(false)
                            Text("Set aside \(entry.set.cards.count - stats.active)").tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize(horizontal: !compact, vertical: true)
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

    @ViewBuilder private func modeSection(_ title: String, modes: [StudyMode]) -> some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            Text(title).fontWeight(.semibold)
            if compact {
                VStack(spacing: 0) {
                    ForEach(modes, id: \.self) { mode in
                        if mode != modes.first { Divider().padding(.leading, 16) }
                        modeButton(mode)
                    }
                }.panel(radius: 18)
            } else {
                // Two main modes share the row. The rest wrap.
                let columns = modes.count == 2 ? Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)
                    : [GridItem(.adaptive(minimum: 170), spacing: 12)]
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(modes, id: \.self) { mode in modeButton(mode) }
                }
            }
        }
    }

    private var singleModes: [StudyMode] {
        StudyMode.allCases.filter { mode in
            if mode == .study || mode == .flashcards { return false }
            if !mode.practiceOnly { return true }
            guard entry.set.kind == .vocabulary else { return false }
            return mode == .spelling || entry.set.cards.contains {
                library.progress.difficulties[$0.id] != nil && library.mark(for: $0.id, at: .now) == nil
            }
        }
    }

    private var membership: some View {
        Toggle(isOn: Binding(get: { library.settings.included.contains(entry.id) }, set: updateMembership)) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Include in Review").fontWeight(.semibold)
                Text("Cards go to the long-term queue").font(.caption).foregroundStyle(Palette.textSecondary)
            }
        }.padding(12).panel(radius: compact ? 18 : 10)
    }

    private func modeButton(_ mode: StudyMode) -> some View {
        let primary = mode == .study
        let layout = compact ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
        return Button { study(mode) } label: {
            layout {
                Image(systemName: mode.details.icon)
                    .foregroundStyle(primary ? Color.white : Palette.accentText)
                    .frame(width: 34, height: 34)
                    .background(primary ? Palette.accent : Palette.sidebar, in: .rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 3) {
                    Text(mode.rawValue).font(compact ? .body.weight(.semibold) : .system(size: 14, weight: .semibold))
                    Text(mode.details.description).font(compact ? .footnote : .system(size: 12))
                        .foregroundStyle(Palette.textEmphasis).fixedSize(horizontal: false, vertical: true)
                }
                if compact {
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(Palette.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: compact ? 40 : 98, alignment: compact ? .leading : .topLeading)
            .padding(.horizontal, 14).padding(.vertical, compact ? 10 : 14)
            .panel(border: compact ? .clear : primary ? Palette.accent : Palette.border,
                   fill: compact ? .clear : primary ? Palette.accentSoft : Palette.surface)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("mode.\(mode.rawValue)")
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
            HStack {
                Text(card.front).fontWeight(.semibold)
                if entry.set.kind == .vocabulary { HearWord(card: card) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text(card.back).frame(maxWidth: .infinity, alignment: .leading)
            if let mark {
                let check = mark.returnsAt?.formatted(date: .abbreviated, time: .omitted) ?? "—"
                if compact {
                    HStack {
                        Text("One check on \(check)").font(.subheadline).foregroundStyle(Palette.textSecondary)
                        Spacer(minLength: 0)
                        Button { restore([card]) } label: {
                            Text("Restore").frame(minWidth: 68)
                        }.buttonStyle(ActionStyle()).fixedSize()
                    }
                } else {
                    Text(mark.since.formatted(date: .abbreviated, time: .omitted)).frame(width: 95, alignment: .leading)
                    Text(check).frame(width: 95, alignment: .leading)
                    Button("Restore") { restore([card]) }.buttonStyle(ActionStyle()).frame(width: 76)
                }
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
