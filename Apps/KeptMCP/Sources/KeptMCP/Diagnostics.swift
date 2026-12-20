import Foundation
import KeptCore
import MCP

private struct Performance {
    var attempts = 0, correct = 0, timed = 0
    var totalMS = 0.0
    var outcomes: [String: Int] = [:]

    mutating func record(_ answer: StudyAttempt) {
        attempts += 1
        outcomes[answer.outcome.rawValue, default: 0] += 1
        if answer.outcome == .correct { correct += 1 }
        if let ms = answer.ms, ms >= 0 {
            totalMS += Double(ms)
            timed += 1
        }
    }

    var value: Value {
        ["attempts": .int(attempts), "correct": .int(correct), "outcomes": .object(outcomes.mapValues(Value.int)),
         "timed": .int(timed), "mean_ms": timed == 0 ? .null : .double(totalMS / Double(timed))]
    }
}

extension Analytics {
    func diagnostics() -> Arguments {
        struct Pair: Hashable { let expected: CardID, answered: CardID }
        var recognition = Performance(), production = Performance()
        var modes: [String: Performance] = [:]
        struct Evidence { var spelling = 0, recognized = 0, missed = 0 }
        var evidence: [CardID: Evidence] = [:]
        var confusions: [Pair: Int] = [:]
        var legacy = 0, retries = 0, hinted = 0
        for item in events.reversed() {
            let event = item.event
            if event.at < start { break }
            guard let id = event.card, cards[id] != nil else { continue }
            guard let attempt = event.attempt else {
                if case .review = event.kind { legacy += 1 }
                continue
            }
            if attempt.hint == true { hinted += 1 }
            if attempt.retry == true { retries += 1 }
            if attempt.retry == true || attempt.hint == true { continue }
            modes[attempt.mode.rawValue, default: Performance()].record(attempt)
            switch attempt.prompt {
            case .choice, .trueFalse: recognition.record(attempt)
            case .typing, .cloze:
                if attempt.mode != .spelling { production.record(attempt) }
            case .selfGrade, .pair: break
            }
            guard !aside.contains(id) else { continue }
            switch attempt.prompt {
            case .choice, .trueFalse:
                if attempt.outcome == .correct { evidence[id, default: Evidence()].recognized += 1 }
            case .typing, .cloze:
                if [.wrong, .blank, .typo].contains(attempt.outcome) {
                    if attempt.mode == .spelling { evidence[id, default: Evidence()].spelling += 1 }
                    else { evidence[id, default: Evidence()].missed += 1 }
                }
            case .pair, .selfGrade: break
            }
            if attempt.mode != .spelling && (attempt.outcome == .typo || attempt.outcome == .acceptedTypo) {
                evidence[id, default: Evidence()].spelling += 1
            }
            if let other = attempt.confusedWith, cards[other] != nil, !aside.contains(other) {
                confusions[Pair(expected: id, answered: other), default: 0] += 1
            }
        }
        let pairs: [Value] = confusions.sorted { a, b in
            if a.value != b.value { return a.value > b.value }
            if a.key.expected != b.key.expected { return a.key.expected < b.key.expected }
            return a.key.answered < b.key.answered
        }.prefix(limit).map { pair, count in
            ["expected": .string(cards[pair.expected]!.card.front), "answered": .string(cards[pair.answered]!.card.front),
             "card_id": .string(pair.expected.rawValue), "answered_id": .string(pair.answered.rawValue), "count": .int(count)]
        }
        func examples(by count: (Evidence) -> Int) -> Value {
            let ranked = evidence.filter { count($0.value) > 0 }.sorted { a, b in
                let lhs = count(a.value), rhs = count(b.value)
                return lhs == rhs ? a.key < b.key : lhs > rhs
            }
            return .array(ranked.prefix(limit).map { id, stats in
                ["front": .string(cards[id]!.card.front), "card_id": .string(id.rawValue),
                 "count": .int(count(stats)), "recognized": .int(stats.recognized), "missed_typing": .int(stats.missed)]
            })
        }
        return ["since": .string(start.ISO8601Format()), "recognition": recognition.value, "production": production.value,
                "modes": .object(modes.mapValues(\.value)), "legacy_reviews": .int(legacy), "retries": .int(retries),
                "hinted": .int(hinted), "confusions": .array(pairs), "spelling": examples { $0.spelling },
                "recall_gaps": examples { $0.recognized > 0 ? $0.missed : 0 },
                "basis": "Unassisted first attempts. Correct excludes accepted typos and overrides. Times include pauses. Confusions are possible matches."]
    }
}
