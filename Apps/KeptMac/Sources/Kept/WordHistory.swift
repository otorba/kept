import KeptCore
import KeptUI
import SwiftUI

struct WeakWords: View {
    let report: StudyReport
    let select: (CardID) -> Void

    var body: some View {
        let ids = report.words(mastered: false).prefix(10)
        VStack(alignment: .leading, spacing: 12) {
            Text("Frequently forgotten words").font(.headline)
            if ids.isEmpty {
                Text("Words you miss or grade Hard will appear here.").statCaption()
            } else {
                Text("Ranked by misses, then Hard grades. Choose a word to see its history or practice it.").statCaption()
                ForEach(ids, id: \.self) { id in
                    Divider()
                    if let counts = report.evidence[id] {
                        WordRow(report: report, id: id, select: select) {
                            VStack(alignment: .trailing, spacing: 4) {
                                Text("^[\(counts.missed) misses](inflect: true)").foregroundStyle(Palette.warnText)
                                Text("\(counts.hard) Hard").statCaption()
                            }
                        }
                    }
                }
            }
        }.statPanel()
    }
}

struct WordDirectory: View {
    let report: StudyReport
    let select: (CardID) -> Void
    @State private var query = ""

    var body: some View {
        let ids = report.cards.keys.filter { id in
            guard let item = report.cards[id], item.entry.set.kind == .vocabulary else { return false }
            return query.isEmpty || item.card.containsText { $0.localizedStandardContains(query) }
        }.sorted { a, b in
            let order = report.cards[a]!.card.front.localizedStandardCompare(report.cards[b]!.card.front)
            return order == .orderedSame ? a < b : order == .orderedAscending
        }
        VStack(spacing: 16) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.textSecondary)
                TextField("Search vocabulary", text: $query).textFieldStyle(.plain)
            }.padding(.horizontal, 14).frame(height: 44).panel()
            if ids.isEmpty {
                ContentUnavailableView(query.isEmpty ? "No vocabulary yet" : "No matching words",
                                       systemImage: "text.magnifyingglass")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(ids, id: \.self) { id in
                            WordRow(report: report, id: id, select: select) {
                                Text(report.aside.contains(id) ? "Set aside" : (report.progress.schedules[id]?.level ?? .new).name)
                                    .statCaption()
                            }.padding(14).overlay(alignment: .bottom) { Divider() }
                        }
                    }.panel(radius: 16)
                }
            }
        }.padding(compact ? 16 : 28).frame(maxWidth: 850).frame(maxWidth: .infinity)
    }
}

private struct WordRow<Trailing: View>: View {
    let report: StudyReport
    let id: CardID
    let select: (CardID) -> Void
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        if let item = report.cards[id] {
            Button { select(id) } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.card.front).fontWeight(.semibold)
                        Text(item.entry.set.title).statCaption()
                    }
                    Spacer()
                    trailing()
                    Image(systemName: "chevron.right").foregroundStyle(Palette.textSecondary).font(.footnote)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
}

struct WordHistory: View {
    let report: StudyReport
    let card: Card
    let title: String
    let practice: () -> Void

    var body: some View {
        let history = report.history(for: card.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(title).statCaption()
                    HStack {
                        Text(card.front).font(.title.bold())
                        HearWord(card: card)
                    }
                    Text(card.back)
                    VocabularyNotes(card: card)
                    if report.aside.contains(card.id) {
                        Text("Set aside").statCaption()
                    } else {
                        if let schedule = report.progress.schedules[card.id] {
                            Text("\(schedule.level.name) · Due \(schedule.due.formatted(date: .abbreviated, time: .shortened))")
                                .statCaption()
                        }
                        Button("Practice this word", systemImage: "scope", action: practice)
                            .buttonStyle(ActionStyle(primary: true))
                    }
                }.statPanel()
                Text("Learning history").font(.headline)
                if history.isEmpty {
                    Text("No attempts recorded yet.").statCaption()
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(history.indices.reversed(), id: \.self) { index in
                            let row = history[index]
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(description(row.event)).fontWeight(.medium)
                                    Text(row.event.at.formatted(date: .abbreviated, time: .shortened)).statCaption()
                                }
                                Spacer()
                                Text(row.level.name).statCaption()
                            }.padding(14).overlay(alignment: .bottom) { Divider() }
                        }
                    }.panel(radius: 16)
                }
            }.padding(compact ? 16 : 28).frame(maxWidth: 800).frame(maxWidth: .infinity)
        }
    }

    private func description(_ event: ProgressEvent) -> String {
        var parts: [String] = []
        if let attempt = event.attempt {
            parts.append(attempt.mode.rawValue.capitalized)
            let outcome = switch attempt.outcome {
            case .acceptedTypo: "Typo accepted"
            case .blank: "Skipped"
            case .overridden: "Marked correct"
            default: attempt.outcome.rawValue.capitalized
            }
            if attempt.prompt != .selfGrade { parts.append(outcome) }
            if attempt.retry == true { parts.append("Retry") }
            if attempt.hint == true { parts.append("Hint") }
            if let other = attempt.confusedWith, let term = report.cards[other]?.card.front {
                parts.append("Mixed up with \(term)")
            }
        }
        switch event.kind {
        case .review(let grade): parts.append(String(describing: grade).capitalized)
        case .sort(let placement): parts.append("Sorted as \(placement.rawValue)")
        case .aside: parts.append("Set aside")
        case .restore: parts.append("Restored")
        case nil: break
        }
        return parts.joined(separator: " · ")
    }
}
