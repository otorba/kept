import Foundation

/// A read-only view of the merged history at a point in time. Shared by Statistics and chat.
public struct StudyReport: Sendable {
    public struct Score: Sendable {
        public private(set) var eligible = 0
        public private(set) var remembered = 0
        public var rate: Double? { eligible == 0 ? nil : Double(remembered) / Double(eligible) }

        mutating func record(_ success: Bool) {
            eligible += 1
            if success { remembered += 1 }
        }
    }

    public struct Performance: Sendable {
        public private(set) var attempts = 0, correct = 0, timed = 0
        public private(set) var totalMS = 0.0
        public private(set) var outcomes: [String: Int] = [:]
        public var rate: Double? { attempts == 0 ? nil : Double(correct) / Double(attempts) }

        public init() {}

        public mutating func record(_ answer: StudyAttempt) {
            attempts += 1
            outcomes[answer.outcome.rawValue, default: 0] += 1
            if answer.outcome == .correct { correct += 1 }
            if let ms = answer.ms, ms >= 0 {
                totalMS += Double(ms)
                timed += 1
            }
        }
    }

    public struct Day: Sendable {
        public let start: Date
        public fileprivate(set) var reviews = 0, practice = 0, matches = 0, sorts = 0
        public fileprivate(set) var terms = 0
        public fileprivate(set) var retention = Score()
        public var activity: Int { reviews + practice + matches + sorts }
    }

    public struct Evidence: Sendable {
        public fileprivate(set) var missed = 0, hard = 0, graded = 0
    }

    public let events: ArraySlice<LoggedEvent>
    public let progress: StudyProgress
    public let cards: [CardID: (card: Card, entry: Vault.Entry)]
    public let aside: Set<CardID>
    public let start: Date
    public private(set) var daily: [Day]
    public private(set) var activeDays = 0, weeklyDays = 0, streak = 0, cardsReviewed = 0, termsAdded = 0
    public private(set) var current = Score(), previous = Score()
    public private(set) var recognition = Performance(), production = Performance()
    public private(set) var evidence: [CardID: Evidence] = [:]
    private let scheduler: FSRS

    public init(entries: [Vault.Entry], settings: ReviewSettings, log: [LoggedEvent],
                now: Date, calendar: Calendar = .current, days: Int) {
        precondition(days > 0)
        let today = calendar.studyDay(containing: now)
        let first = calendar.date(byAdding: .day, value: 1 - days, to: today)!
        start = first
        daily = (0..<days).map { Day(start: calendar.date(byAdding: .day, value: $0, to: first)!) }
        let scheduler = settings.scheduler
        self.scheduler = scheduler
        events = log.prefix { $0.event.at <= now }
        var state = StudyProgress(events: [], scheduler: scheduler)
        for item in events { state.apply(item.event, scheduler: scheduler) }
        progress = state
        var index: [CardID: (Card, Vault.Entry)] = [:]
        var hidden = Set<CardID>()
        for entry in entries {
            for card in entry.set.cards {
                index[card.id] = (card, entry)
                if state.aside.mark(for: card.id, at: now, bringsBack: settings.bringsBack) != nil {
                    hidden.insert(card.id)
                }
            }
        }
        cards = index
        aside = hidden
        summarize(calendar: calendar)
    }

    private mutating func summarize(calendar: Calendar) {
        let days = daily.count
        let priorStart = calendar.date(byAdding: .day, value: -days, to: start)!
        var index = -days - 1
        var boundary = priorStart
        var seen: [CardID: Int] = [:]
        var terms = Set<String>()
        var baseline = 0
        for item in events {
            let event = item.event
            while event.at >= boundary {
                index += 1
                boundary = calendar.date(byAdding: .day, value: 1, to: boundary)!
            }
            if case .review(let grade) = event.kind, let id = event.card, cards[id] != nil {
                let prior = seen.updateValue(index, forKey: id)
                if prior == nil, !aside.contains(id), let item = cards[id], item.entry.set.kind == .vocabulary,
                   terms.insert(Card.normalized(item.card.front)).inserted {
                    if index < 0 { baseline += 1 }
                    else { daily[index].terms += 1 }
                }
                if let prior, prior != index, index >= -days {
                    if index < 0 { previous.record(grade != .again) }
                    else {
                        current.record(grade != .again)
                        daily[index].retention.record(grade != .again)
                    }
                }
            }
            guard index >= 0 else { continue }
            switch event {
            case .match: daily[index].matches += 1
            case .practice: daily[index].practice += 1
            case .card(_, let id, .review(let grade), _):
                daily[index].reviews += 1
                if evidence[id]?.graded ?? 0 == 0 { cardsReviewed += 1 }
                evidence[id, default: Evidence()].graded += 1
                if grade == .again { evidence[id]?.missed += 1 }
                if grade == .hard { evidence[id]?.hard += 1 }
            case .card(_, _, .sort, _): daily[index].sorts += 1
            default: break
            }
            guard let id = event.card, let a = event.attempt, cards[id] != nil,
                  a.retry != true, a.hint != true else { continue }
            switch a.prompt {
            case .choice, .trueFalse: recognition.record(a)
            case .typing, .cloze:
                if a.mode != .spelling { production.record(a) }
            case .selfGrade, .pair: break
            }
            if event.kind == nil, a.prompt != .pair, [.wrong, .typo, .blank].contains(a.outcome) {
                evidence[id, default: Evidence()].missed += 1
            }
        }
        termsAdded = terms.count - baseline
        let weekday = calendar.component(.weekday, from: daily[days - 1].start)
        let monday = days - 1 - (weekday + 5) % 7
        for i in daily.indices {
            baseline += daily[i].terms
            daily[i].terms = baseline
            if daily[i].activity > 0 {
                if i >= monday { weeklyDays += 1 }
                activeDays += 1
                streak += 1
            } else { streak = 0 }
        }
    }

    public func words(mastered: Bool) -> [CardID] {
        cards.keys.filter { id in
            guard cards[id]?.entry.set.kind == .vocabulary, !aside.contains(id) else { return false }
            if mastered { return progress.schedules[id]?.level == .mastered }
            guard let counts = evidence[id] else { return false }
            return counts.missed + counts.hard > 0
        }.sorted { a, b in
            if !mastered, let x = evidence[a], let y = evidence[b] {
                if x.missed != y.missed { return x.missed > y.missed }
                if x.hard != y.hard { return x.hard > y.hard }
            }
            let lhs = progress.schedules[a]?.lastReview ?? .distantPast
            let rhs = progress.schedules[b]?.lastReview ?? .distantPast
            return lhs == rhs ? a < b : lhs > rhs
        }
    }

    /// Replay from the beginning even when only the last few levels will be displayed.
    public func history(for id: CardID, limit: Int = .max) -> [(event: ProgressEvent, level: Level)] {
        var schedules: [CardID: CardSchedule] = [:]
        var rows: [(ProgressEvent, Level)] = []
        var first = events.startIndex
        if limit < events.count {
            var count = 0
            for index in events.indices.reversed() where events[index].event.card == id {
                first = index
                count += 1
                if count == limit { break }
            }
        }
        for index in events.indices where events[index].event.card == id {
            let event = events[index].event
            scheduler.apply(event, to: &schedules)
            if index >= first { rows.append((event, schedules[id]?.level ?? .new)) }
        }
        return rows
    }
}
