import CryptoKit
import Foundation
import KeptCore
import MCP

func cardText(_ card: Card) -> Arguments {
    var fields: Arguments = ["front": .string(card.front), "back": .string(card.back)]
    fields["example"] = card.example.map(Value.string)
    if !card.alternatives.isEmpty { fields["alternatives"] = .array(card.alternatives.map(Value.string)) }
    if !card.examples.isEmpty { fields["examples"] = .array(card.examples.map(Value.string)) }
    return fields
}

func revision(_ card: Card, in entry: Vault.Entry) -> Value {
    let single = CardSet(title: entry.set.title, kind: entry.set.kind, cards: [card])
    return .string(Data(SHA256.hash(data: SetFile.encode(single))).base64EncodedString())
}

func cardDetails(_ card: Card, in entry: Vault.Entry) -> Arguments {
    var fields = cardText(card)
    fields["set_id"] = .string(entry.id)
    fields["title"] = .string(entry.set.title)
    fields["card_id"] = .string(card.id.rawValue)
    fields["revision"] = revision(card, in: entry)
    return fields
}

/// A read-only snapshot of the selected vault. No file paths or device IDs leave this helper.
struct Analytics {
    let report: StudyReport
    let settings: ReviewSettings
    let plan: ReviewPlan
    let limit: Int

    init(vault: Vault, arguments: Arguments, now: Date = .now, calendar: Calendar = .current) throws {
        func count(_ name: String, default fallback: Int, maximum: Int) throws -> Int {
            guard let input = arguments[name] else { return fallback }
            guard let n = input.intValue, (1...maximum).contains(n) else {
                throw KeptError("Use an integer from 1 to \(maximum) for \(name).")
            }
            return n
        }
        let days = try count("days", default: 30, maximum: 365)
        limit = try count("limit", default: 10, maximum: 50)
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
        report = try StudyReport(entries: entries, settings: settings, log: vault.readProgress(),
                                 now: now, calendar: calendar, days: days)
        plan = report.progress.plan(entries: entries, settings: settings, at: now, calendar: calendar)
    }

    private func level(_ id: CardID) -> Level { report.progress.schedules[id]?.level ?? .new }

    func summary() -> Arguments {
        var levels = Dictionary(uniqueKeysWithValues: Level.allCases.map { (String(describing: $0), 0) })
        var vocabulary = levels
        var terms = Set<String>()
        for (id, item) in report.cards where !report.aside.contains(id) {
            let key = String(describing: level(id))
            levels[key, default: 0] += 1
            if item.entry.set.kind == .vocabulary {
                terms.insert(Card.normalized(item.card.front))
                vocabulary[key, default: 0] += 1
            }
        }
        return ["active_cards": .int(report.cards.count - report.aside.count), "levels": .object(levels.mapValues(Value.int)),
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
        let ranked = report.words(mastered: mastered)
        let rows: [Value] = ranked.prefix(limit).map { id in
            let item = report.cards[id]!
            var fields = cardDetails(item.card, in: item.entry)
            fields["level"] = .string(String(describing: level(id)))
            if !mastered, let evidence = report.evidence[id] {
                fields["misses"] = .int(evidence.missed)
                fields["hard"] = .int(evidence.hard)
                fields["reviews"] = .int(evidence.graded)
            }
            return .object(fields)
        }
        var result: Arguments = ["words": .array(rows), "total": .int(ranked.count)]
        if !mastered { result["since"] = .string(report.start.ISO8601Format()) }
        return result
    }

    func history(_ input: Value?) throws -> Arguments {
        guard let id = input?.stringValue.flatMap(CardID.init), let item = report.cards[id] else {
            throw KeptError("Unknown card. Use search_cards for a saved card_id.")
        }
        var result = cardDetails(item.card, in: item.entry)
        let history = report.history(for: id, limit: limit + 1)
        let rows: [Value] = try history.suffix(limit).map { event, level in
            var row: Arguments = ["at": .string(event.at.ISO8601Format()),
                                  "level": .string(String(describing: level))]
            switch event.kind {
            case .review(let grade): row["grade"] = .string(String(describing: grade))
            case .sort(let placement): row["sort"] = .string(placement.rawValue)
            case .aside: row["action"] = "aside"
            case .restore: row["action"] = "restore"
            case nil: row["action"] = "practice"
            }
            if let attempt = event.attempt { row["attempt"] = try Value(encoding: attempt) }
            return .object(row)
        }
        result["events"] = .array(rows)
        result["more"] = .bool(history.count > limit)
        result["set_aside"] = .bool(report.aside.contains(id))
        result["next_due"] = report.progress.schedules[id].map { .string($0.due.ISO8601Format()) }
        return result
    }

    func retention() -> Arguments {
        func value(_ score: StudyReport.Score) -> Value {
            ["eligible": .int(score.eligible), "remembered": .int(score.remembered),
             "rate": score.rate.map(Value.double) ?? .null]
        }
        return ["current": value(report.current), "previous": value(report.previous), "days": .int(report.daily.count),
                "since": .string(report.start.ISO8601Format()),
                "basis": "First grade per card per study day after its first graded day. Hard, Good and Easy count as remembered."]
    }

    func activity() -> Arguments {
        var total = 0
        let rows: [Value] = report.daily.map { day in
            total += day.reviews
            return ["start": .string(day.start.ISO8601Format()), "reviews": .int(day.reviews), "practice": .int(day.practice),
                    "matches": .int(day.matches), "sorts": .int(day.sorts)]
        }
        return ["active_days": .int(report.activeDays), "streak_through_today": .int(report.streak), "reviews": .int(total),
                "cards_reviewed": .int(report.cardsReviewed), "days": .array(rows)]
    }
}
