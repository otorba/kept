import Foundation
import KeptCore
import MCP

func cardDetails(_ card: Card, in entry: Vault.Entry) -> Arguments {
    var fields: Arguments = ["set_id": .string(entry.id), "title": .string(entry.set.title),
                             "card_id": .string(card.id.rawValue), "front": .string(card.front), "back": .string(card.back)]
    fields["example"] = card.example.map(Value.string)
    if !card.alternatives.isEmpty { fields["alternatives"] = .array(card.alternatives.map(Value.string)) }
    if !card.examples.isEmpty { fields["examples"] = .array(card.examples.map(Value.string)) }
    return fields
}

/// A read-only snapshot of the selected vault. No file paths or device IDs leave this helper.
struct Analytics {
    let events: ArraySlice<LoggedEvent>
    let settings: ReviewSettings
    let progress: StudyProgress
    let plan: ReviewPlan
    let cards: [CardID: (card: Card, entry: Vault.Entry)]
    let aside: Set<CardID>
    let days: Int
    let limit: Int
    let calendar: Calendar
    let start: Date

    init(vault: Vault, arguments: Arguments, now: Date = .now, calendar: Calendar = .current) throws {
        func count(_ name: String, default fallback: Int, maximum: Int) throws -> Int {
            guard let input = arguments[name] else { return fallback }
            guard let n = input.intValue, (1...maximum).contains(n) else {
                throw KeptError("Use an integer from 1 to \(maximum) for \(name).")
            }
            return n
        }
        days = try count("days", default: 30, maximum: 365)
        limit = try count("limit", default: 10, maximum: 50)
        self.calendar = calendar
        let folder = vault.progressFolder
        if FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) {
            guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
                throw KeptError("Choose a vault with a local progress folder.")
            }
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
            for file in files where file.pathExtension == "log" {
                guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw KeptError("Kept cannot analyze linked progress logs.")
                }
            }
        }
        let entries = try vault.readSets(persistAssignedIDs: false)
        settings = try vault.readSettings()
        let log = try vault.readProgress()
        events = log.prefix { $0.event.at <= now }
        var state = StudyProgress(events: [], scheduler: settings.scheduler)
        for item in events { state.apply(item.event, scheduler: settings.scheduler) }
        progress = state
        plan = state.plan(entries: entries, settings: settings, at: now, calendar: calendar)
        start = calendar.date(byAdding: .day, value: 1 - days, to: plan.days[0])!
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
    }

    private func level(_ id: CardID) -> Level { progress.schedules[id]?.level ?? .new }

    func summary() -> Arguments {
        var levels = Dictionary(uniqueKeysWithValues: Level.allCases.map { (String(describing: $0), 0) })
        var vocabulary = levels
        var terms = Set<String>()
        for (id, item) in cards where !aside.contains(id) {
            let key = String(describing: level(id))
            levels[key, default: 0] += 1
            if item.entry.set.kind == .vocabulary {
                terms.insert(Card.normalized(item.card.front))
                vocabulary[key, default: 0] += 1
            }
        }
        return ["active_cards": .int(cards.count - aside.count), "levels": .object(levels.mapValues(Value.int)),
                "vocabulary_terms": .int(terms.count), "vocabulary_cards_by_level": .object(vocabulary.mapValues(Value.int)),
                "ready_now": .int(plan.cards.count)]
    }

    func forecast() -> Arguments {
        let dates: [Value] = zip(plan.days, plan.forecast).map { day, count in
            ["start": .string(day.ISO8601Format()), "count": .int(count)]
        }
        return ["days": .array(dates), "daily_reviews": .int(settings.reviews), "daily_new": .int(settings.newCards),
                "basis": "First day is ready now after limits. Later days count scheduled cards in included sets before limits."]
    }

    func words(mastered: Bool) -> Arguments {
        struct Evidence { var missed = 0, hard = 0, graded = 0 }
        var counts: [CardID: Evidence] = [:]
        if !mastered {
            for item in events.reversed() {
                let event = item.event
                if event.at < start { break }
                guard let id = event.card else { continue }
                if case .review(let grade) = event.kind {
                    counts[id, default: Evidence()].graded += 1
                    if grade == .again { counts[id, default: Evidence()].missed += 1 }
                    if grade == .hard { counts[id, default: Evidence()].hard += 1 }
                } else if let a = event.attempt, a.retry != true, a.prompt != .pair,
                          [.wrong, .typo, .blank].contains(a.outcome) {
                    counts[id, default: Evidence()].missed += 1
                }
            }
        }
        let ranked = cards.keys.filter { id in
            guard cards[id]?.entry.set.kind == .vocabulary, !aside.contains(id) else { return false }
            if mastered { return level(id) == .mastered }
            guard let evidence = counts[id] else { return false }
            return evidence.missed + evidence.hard > 0
        }.sorted { a, b in
            if let x = counts[a], let y = counts[b] {
                if x.missed != y.missed { return x.missed > y.missed }
                if x.hard != y.hard { return x.hard > y.hard }
            }
            let lhs = progress.schedules[a]?.lastReview ?? .distantPast
            let rhs = progress.schedules[b]?.lastReview ?? .distantPast
            return lhs == rhs ? a < b : lhs > rhs
        }
        let rows: [Value] = ranked.prefix(limit).map { id in
            let item = cards[id]!
            var fields = cardDetails(item.card, in: item.entry)
            fields["level"] = .string(String(describing: level(id)))
            if let evidence = counts[id] {
                fields["misses"] = .int(evidence.missed)
                fields["hard"] = .int(evidence.hard)
                fields["reviews"] = .int(evidence.graded)
            }
            return .object(fields)
        }
        var result: Arguments = ["words": .array(rows), "total": .int(ranked.count)]
        if !mastered { result["since"] = .string(start.ISO8601Format()) }
        return result
    }

    func history(_ input: Value?) throws -> Arguments {
        guard let id = input?.stringValue.flatMap(CardID.init), let item = cards[id] else {
            throw KeptError("Unknown card. Use search_cards for a saved card_id.")
        }
        var result = cardDetails(item.card, in: item.entry)
        var schedules: [CardID: CardSchedule] = [:]
        // Replay the complete history for levels but encode only the requested tail.
        var first = events.endIndex
        var count = 0
        for index in events.indices.reversed() where events[index].event.card == id {
            count += 1
            if count > limit { break }
            first = index
        }
        var rows: [Value] = []
        let scheduler = settings.scheduler
        for index in events.indices where events[index].event.card == id {
            let event = events[index].event
            scheduler.apply(event, to: &schedules)
            guard index >= first else { continue }
            var row: Arguments = ["at": .string(event.at.ISO8601Format()),
                                  "level": .string(String(describing: schedules[id]?.level ?? .new))]
            switch event.kind {
            case .review(let grade): row["grade"] = .string(String(describing: grade))
            case .sort(let placement): row["sort"] = .string(placement.rawValue)
            case .aside: row["action"] = "aside"
            case .restore: row["action"] = "restore"
            case nil: row["action"] = "practice"
            }
            if let attempt = event.attempt { row["attempt"] = try Value(encoding: attempt) }
            rows.append(.object(row))
        }
        result["events"] = .array(rows)
        result["more"] = .bool(count > limit)
        result["set_aside"] = .bool(aside.contains(id))
        result["next_due"] = progress.schedules[id].map { .string($0.due.ISO8601Format()) }
        return result
    }
}

extension Analytics {
    /// Walk merged logs in order, advancing local 4 a.m. boundaries with the calendar, including DST.
    private func byDay(from first: Date, _ visit: (Int, ProgressEvent) -> Void) {
        var index = 0
        var end = calendar.date(byAdding: .day, value: 1, to: first)!
        for item in events.drop(while: { $0.event.at < first }) {
            let event = item.event
            while event.at >= end {
                index += 1
                end = calendar.date(byAdding: .day, value: 1, to: end)!
            }
            visit(index, event)
        }
    }

    func retention() -> Arguments {
        struct Period {
            var eligible = 0, remembered = 0
            var value: Value {
                ["eligible": .int(eligible), "remembered": .int(remembered),
                 "rate": eligible == 0 ? .null : .double(Double(remembered) / Double(eligible))]
            }
        }
        let previous = calendar.date(byAdding: .day, value: -days, to: start)!
        var periods = [Period(), Period()]
        var seen: [CardID: Int] = [:]
        for item in events.prefix(while: { $0.event.at < previous }) {
            if case .review = item.event.kind, let id = item.event.card { seen[id] = -1 }
        }
        byDay(from: previous) { index, event in
            guard case .review(let grade) = event.kind, let id = event.card, cards[id] != nil,
                  let prior = seen.updateValue(index, forKey: id), prior != index else { return }
            let period = index < days ? 0 : 1
            periods[period].eligible += 1
            if grade != .again { periods[period].remembered += 1 }
        }
        return ["current": periods[1].value, "previous": periods[0].value, "days": .int(days),
                "since": .string(start.ISO8601Format()),
                "basis": "First grade per card per study day after its first graded day. Hard, Good and Easy count as remembered."]
    }

    func activity() -> Arguments {
        struct Day { var reviews = 0, practice = 0, matches = 0, sorts = 0 }
        var daily = Array(repeating: Day(), count: days)
        var reviewed = Set<CardID>()
        byDay(from: start) { index, event in
            switch event {
            case .match: daily[index].matches += 1
            case .practice: daily[index].practice += 1
            case .card(_, let id, .review, _):
                daily[index].reviews += 1
                reviewed.insert(id)
            case .card(_, _, .sort, _): daily[index].sorts += 1
            default: break
            }
        }
        var active = 0, streak = 0, total = 0
        let rows: [Value] = daily.enumerated().map { index, day in
            total += day.reviews
            if day.reviews + day.practice + day.matches + day.sorts > 0 {
                active += 1
                streak += 1
            } else { streak = 0 }
            let date = calendar.date(byAdding: .day, value: index, to: start)!
            return ["start": .string(date.ISO8601Format()), "reviews": .int(day.reviews), "practice": .int(day.practice),
                    "matches": .int(day.matches), "sorts": .int(day.sorts)]
        }
        return ["active_days": .int(active), "streak_through_today": .int(streak), "reviews": .int(total),
                "cards_reviewed": .int(reviewed.count), "days": .array(rows)]
    }
}
