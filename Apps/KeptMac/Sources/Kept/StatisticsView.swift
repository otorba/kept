import Charts
import KeptCore
import KeptUI
import SwiftUI

struct StatisticsView: View {
    let library: Library
    let today: Date
    let practice: (Card, Vault.Entry) -> Void
    @State private var days = 28
    @State private var report: StudyReport?
    @State private var error: String?
    @State private var editingGoals = false
    @State private var browsingWords = false
    @State private var selected: CardID?
    @State private var retry = 0

    private struct Request: Equatable {
        let revision: Int, days: Int, retry: Int
        let today: Date
    }

    var body: some View {
        let request = Request(revision: library.revision, days: days, retry: retry, today: today)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if selected != nil || browsingWords {
                    Button(browsingWords && selected != nil ? "Word history" : "Statistics", systemImage: "chevron.left") {
                        if selected != nil { selected = nil } else { browsingWords = false }
                    }.buttonStyle(ActionStyle())
                    Spacer()
                    Text(selected == nil ? "Word history" : "Card details").fontWeight(.semibold)
                } else {
                    Text("Statistics").font(.headline)
                    Spacer()
                    Button(compact ? "History" : "Word history", systemImage: "clock.arrow.circlepath") { browsingWords = true }
                        .accessibilityLabel("Word history")
                        .buttonStyle(ActionStyle())
                    Button(compact ? "Goals" : "Edit goals", systemImage: "target") { editingGoals = true }
                        .accessibilityLabel("Edit goals")
                        .buttonStyle(ActionStyle())
                        .help("Edit goals")
                }
            }
            .header()
            .font(compact ? .subheadline : .body)
            if let error {
                ContentUnavailableView {
                    Label("Couldn’t load statistics", systemImage: "chart.bar.xaxis")
                } description: { Text(error) } actions: {
                    Button("Try again") { retry += 1 }.buttonStyle(ActionStyle())
                }
            } else if let report {
                if let selected, let item = report.cards[selected] {
                    WordHistory(report: report, card: item.card, title: item.entry.set.title) {
                        practice(item.card, item.entry)
                    }.id(selected)
                } else if browsingWords {
                    WordDirectory(report: report) { selected = $0 }
                } else {
                    dashboard(report)
                }
            } else {
                ProgressView("Loading statistics").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: request) {
            do {
                let fresh = try await library.statistics(days: days)
                try Task.checkCancellation()
                if let selected, fresh.cards[selected] == nil { self.selected = nil }
                report = fresh
                error = nil
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
        .sheet(isPresented: $editingGoals) { StudyGoals(library: library) }
    }

    private func dashboard(_ stats: StudyReport) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: compact ? 14 : 20) {
                HStack {
                    Text("Your progress").font(.system(size: compact ? 22 : 28, weight: .bold))
                    Spacer()
                    Picker("Period", selection: $days) {
                        Text("4 weeks").tag(28)
                        Text("12 weeks").tag(84)
                    }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 180)
                }
                let reviews = stats.daily.last?.reviews ?? 0
                HStack(alignment: .top, spacing: 16) {
                    goal("Today", "checkmark.circle", reviews, library.settings.dailyReviewGoal) {
                        Text("^[\($0) reviews](inflect: true)")
                    }
                    Divider()
                    goal("This week", "calendar", stats.weeklyDays, library.settings.weeklyDayGoal) {
                        Text("^[\($0) active days](inflect: true)")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(compact ? 16 : 20).panel(radius: 18)
                ActivityPanel(stats: stats)
                adaptiveStack(spacing: compact ? 14 : 20) {
                    growth(stats)
                    retention(stats)
                }
                recall(stats)
                WeakWords(report: stats) { selected = $0 }
                Text("Study days start at 4 am. Weeks start on Monday. Statistics use the history in this vault.")
                    .font(.footnote).foregroundStyle(Palette.textSecondary)
            }
            .padding(compact ? 16 : 28).frame(maxWidth: 1080).frame(maxWidth: .infinity)
        }
    }

    private func goal(_ title: String, _ symbol: String, _ value: Int, _ target: Int?,
                      label: (Int) -> Text) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.accentText)
            if let target {
                Text("\(value) of \(label(target))").font(.headline).monospacedDigit()
                ProgressView(value: Double(min(value, target)), total: Double(target)).tint(Palette.accent)
            } else {
                label(value)
                    .font(.headline).monospacedDigit()
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func growth(_ stats: StudyReport) -> some View {
        let total = stats.daily.last?.terms ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            Text("Vocabulary growth").font(.headline)
            HStack {
                Text("^[\(total) words](inflect: true)").font(.title2.bold())
                Spacer()
                Text("+\(stats.termsAdded) new").fontWeight(.semibold).foregroundStyle(Palette.accentText)
            }
            Chart(stats.daily, id: \.start) { day in
                AreaMark(x: .value("Day", day.start), y: .value("Words", day.terms))
                    .foregroundStyle(.linearGradient(colors: [Palette.accent.opacity(0.26), Palette.accent.opacity(0.02)],
                                                     startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Day", day.start), y: .value("Words", day.terms))
                    .foregroundStyle(Palette.accent).lineStyle(StrokeStyle(lineWidth: 2.5))
            }
            .chartYScale(domain: 0...max(1, total))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
            .frame(height: 110)
            Text("Distinct active terms since their first grade.").statCaption()
        }.statPanel()
    }

    private func retention(_ stats: StudyReport) -> some View {
        let weeks = stats.daily.count / 7
        return VStack(alignment: .leading, spacing: 14) {
            Text("Retention").font(.headline)
            comparison("Last \(weeks) weeks", stats.current.remembered, stats.current.eligible, Palette.accent)
            comparison("Previous \(weeks) weeks", stats.previous.remembered, stats.previous.eligible, LevelPalette.familiar)
            if stats.current.eligible > 0 {
                Chart(stats.daily, id: \.start) { day in
                    if let rate = day.retention.rate {
                        BarMark(x: .value("Day", day.start, unit: .day), y: .value("Remembered", rate * 100))
                            .foregroundStyle(Palette.accent)
                            .cornerRadius(2)
                    }
                }
                .chartXScale(domain: stats.start...today.addingTimeInterval(86400))
                .chartYScale(domain: 0...100)
                .chartXAxis(.hidden).chartYAxis(.hidden)
                .frame(height: 32)
                .accessibilityLabel("Daily retention, percent")
            }
            Text("First grade each day after a card’s first study day. Hard, Good and Easy count as remembered.").statCaption()
        }.statPanel()
    }

    private func recall(_ stats: StudyReport) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Recognition and recall").font(.headline)
            comparison("Recognition", stats.recognition.correct, stats.recognition.attempts, Palette.accent)
            comparison("Productive recall", stats.production.correct, stats.production.attempts, LevelPalette.familiar)
            Text("Choosing an answer compared with typing it from memory. Only exact, unaided first answers count as correct. Spelling is separate.").statCaption()
        }.statPanel()
    }

    private func comparison(_ title: String, _ hits: Int, _ count: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                if count > 0 {
                    Text("\(hits)/\(count)").statCaption()
                    Text(Double(hits) / Double(count), format: .percent.precision(.fractionLength(0))).fontWeight(.semibold)
                } else { Text("No data yet").statCaption() }
            }
            .monospacedDigit()
            ProgressView(value: Double(hits), total: Double(max(1, count))).tint(color)
        }.accessibilityElement(children: .combine)
    }
}

private struct ActivityPanel: View {
    let stats: StudyReport
    @State private var selection: Date?

    var body: some View {
        let day = stats.daily.first(where: { $0.start == selection }) ?? stats.daily.last!
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Activity").font(.headline)
                Spacer()
                Text("^[\(stats.activeDays) active days](inflect: true)").foregroundStyle(Palette.textSecondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: compact ? 0 : 4), count: compact ? 7 : 14), spacing: compact ? 0 : 5) {
                ForEach(stats.daily, id: \.start) { item in
                    Button { selection = item.start } label: {
                        RoundedRectangle(cornerRadius: 4).fill(shade(item.activity))
                            .frame(height: compact ? 38 : 20)
                            .overlay {
                                if item.start == day.start {
                                    RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.textPrimary, lineWidth: 1.5)
                                }
                            }
                            .padding(compact ? 3 : 0).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.start.formatted(date: .abbreviated, time: .omitted))
                    .accessibilityValue("^[\(item.activity) study actions](inflect: true)")
                }
            }
            HStack {
                Text(stats.start, format: .dateTime.month(.abbreviated).day())
                Spacer()
                Text("Less")
                ForEach([0, 1, 5, 15, 30], id: \.self) { value in
                    RoundedRectangle(cornerRadius: 3).fill(shade(value)).frame(width: 11, height: 11)
                }
                Text("More")
                Spacer()
                Text("Today")
            }.font(.caption).foregroundStyle(Palette.textSecondary)
            Divider()
            Text(day.start, format: .dateTime.weekday(.wide).month().day()).fontWeight(.semibold)
            Text("^[\(day.reviews) reviews](inflect: true) · ^[\(day.practice) practice answers](inflect: true) · ^[\(day.matches) matches](inflect: true) · \(day.sorts) sorted").statCaption()
        }.statPanel()
    }

    private func shade(_ value: Int) -> Color {
        switch value {
        case 0: Palette.fill
        case 1..<5: Palette.accent.opacity(0.26)
        case 5..<15: Palette.accent.opacity(0.48)
        case 15..<30: Palette.accent.opacity(0.74)
        default: Palette.accent
        }
    }
}

extension View {
    func statPanel() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(compact ? 16 : 20).panel(radius: 18)
    }

    func statCaption() -> some View {
        font(.footnote).foregroundStyle(Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
    }
}
