import KeptCore
import KeptUI
import SwiftUI

extension ReviewPlan {
    var stats: SetStats { SetStats(counts: levels, active: levels.values.reduce(0, +)) }
}

@MainActor final class ReviewSummary {
    let before: SetStats
    let vocabulary: Set<CardID>
    let started = ContinuousClock.now
    private(set) var correct = 0
    private(set) var missed: [Card] = []

    init(plan: ReviewPlan, entries: [Vault.Entry]) {
        before = plan.stats
        vocabulary = Set(entries.lazy.filter { $0.set.kind == .vocabulary }.flatMap { $0.set.cards.lazy.map(\.id) })
    }

    func answered(_ card: Card, passed: Bool) {
        if passed { correct += 1 }
        else { missed.append(card) }
    }
}

struct ReviewView: View {
    let library: Library
    let plan: ReviewPlan
    let settings: () -> Void
    let start: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Review").font(compact ? .largeTitle.bold() : .headline)
                Spacer()
                Button("Review settings", systemImage: "gearshape", action: settings).buttonStyle(ActionStyle())
            }
            .header()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    adaptiveStack(spacing: compact ? 12 : 18) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("\(plan.cards.count)").font(.system(size: 54, weight: .bold)).foregroundStyle(Palette.textPrimary)
                                Text(plan.cards.count == 1 ? "card ready today" : "cards ready today")
                                    .font(compact ? .headline : .title2.bold())
                            }
                            if compact {
                                Text("From ^[\(plan.counts.count) sets](inflect: true)").foregroundStyle(Palette.textSecondary)
                            } else {
                                Text("Review takes cards from each set marked In Review.")
                                    .foregroundStyle(Palette.textSecondary)
                            }
                        }
                        if !compact { Spacer() }
                        Button(action: start) {
                            Text("Start review").frame(maxWidth: compact ? .infinity : nil, minHeight: compact ? 54 : 36)
                        }
                        .buttonStyle(ActionStyle(primary: true))
                        .disabled(plan.cards.isEmpty).opacity(plan.cards.isEmpty ? 0.45 : 1)
                    }
                    .padding(compact ? 20 : 24).panel(radius: 18)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 270 : 360), spacing: 18)], spacing: 18) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Today from ^[\(plan.counts.count) sets](inflect: true)").fontWeight(.semibold)
                            let highest = plan.counts.values.max() ?? 1
                            ForEach(library.entries) { entry in
                                if let count = plan.counts[entry.id] {
                                    VStack(spacing: 4) {
                                        HStack { Text(entry.set.title); Spacer(); Text("\(count)").bold() }
                                        if !compact {
                                            ProgressView(value: Double(count), total: Double(highest)).tint(Palette.warnStrong)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: compact ? nil : 160, alignment: .topLeading).padding(20).panel()
                        VStack(alignment: .leading, spacing: 18) {
                            Text("Next 7 days").fontWeight(.semibold)
                            HStack(alignment: .bottom, spacing: 10) {
                                let largest = max(1, plan.forecast.max() ?? 1)
                                ForEach(plan.days.indices, id: \.self) { i in
                                    VStack {
                                        Text("\(plan.forecast[i])").fontWeight(.medium)
                                        RoundedRectangle(cornerRadius: 5)
                                            .fill(i == 0 ? Palette.accentText : Palette.accentSoftBorder)
                                            .frame(height: max(2, 82 * CGFloat(plan.forecast[i]) / CGFloat(largest)))
                                        Text(!compact && i == 0 ? "Today" : plan.days[i].formatted(.dateTime.weekday(.abbreviated)))
                                            .font(.caption).foregroundStyle(Palette.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            }
                            .frame(height: 126, alignment: .bottom)
                        }
                        .padding(20).panel()
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Long-term memory   ^[\(plan.stats.active) cards](inflect: true) in Review").fontWeight(.semibold)
                        StrengthBar(stats: plan.stats)
                        StrengthLegend(stats: plan.stats)
                    }
                    .padding(20).panel()
                    adaptiveStack(spacing: 18) {
                        Text("^[\(library.settings.reviews) reviews](inflect: true) each day")
                        Text("^[\(library.settings.newCards) new cards](inflect: true) each day")
                        Text(library.settings.mixed ? "Sets are mixed" : "Set by set")
                    }
                    .foregroundStyle(Palette.textSecondary)
                }
                .padding(compact ? 14 : 32).frame(maxWidth: 1080)
            }
        }
    }
}

struct SummaryView: View {
    let summary: ReviewSummary
    let after: SetStats
    let done: () -> Void
    let study: () -> Void
    @State private var duration: Duration

    init(summary: ReviewSummary, after: SetStats, done: @escaping () -> Void, study: @escaping () -> Void) {
        self.summary = summary
        self.after = after
        self.done = done
        self.study = study
        _duration = State(initialValue: summary.started.duration(to: .now))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Review complete").font(.system(size: 32, weight: .bold))
                Text("^[\(summary.correct + summary.missed.count) cards](inflect: true) in \(duration.formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))")
                if !compact { actions }
                HStack {
                    Text("\(summary.correct) correct at the first try")
                    Spacer()
                    Text("\(summary.missed.count) missed").foregroundStyle(Palette.warnText)
                }
                .font(.title3.bold()).padding(20).panel()
                VStack(alignment: .leading, spacing: 14) {
                    Text("Long-term memory").fontWeight(.semibold)
                    Text("Before")
                    StrengthBar(stats: summary.before)
                    Text("Now")
                    StrengthBar(stats: after)
                    StrengthLegend(stats: after)
                }
                .padding(22).panel()
                if !summary.missed.isEmpty {
                    Text("Cards to watch").fontWeight(.semibold)
                    ForEach(summary.missed) { card in
                        HStack { Text(card.front).bold(); Spacer(); Text(card.back) }
                    }
                }
            }
            .frame(maxWidth: 760).padding(compact ? 16 : 40).frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            if compact { actions.padding(16).background(Palette.inset) }
        }
        .background(Palette.inset.ignoresSafeArea())
    }

    private var actions: some View {
        adaptiveStack {
            if !summary.missed.isEmpty {
                Button(action: study) {
                    Text("Study the missed cards").frame(maxWidth: compact ? .infinity : nil, minHeight: compact ? 54 : nil)
                }.buttonStyle(ActionStyle())
            }
            if !compact { Spacer() }
            Button(action: done) {
                Text("Done").frame(maxWidth: compact ? .infinity : nil, minHeight: compact ? 54 : nil)
            }.buttonStyle(ActionStyle(primary: true)).keyboardShortcut(.defaultAction)
        }
    }
}
