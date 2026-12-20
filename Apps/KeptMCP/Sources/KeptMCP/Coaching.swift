import Foundation
import KeptCore
import MCP

extension Analytics {
    func exercises() -> [Value] {
        let issues = report.progress.difficulties
        let queue = issues.keys.filter {
            !report.aside.contains($0) && report.cards[$0]?.entry.set.kind == .vocabulary &&
                issues[$0]!.lastMiss >= report.start
        }.sorted { lhs, rhs in
            let a = issues[lhs]!, b = issues[rhs]!
            if a.misses != b.misses { return a.misses > b.misses }
            return a.lastMiss == b.lastMiss ? lhs < rhs : a.lastMiss > b.lastMiss
        }.prefix(limit)
        let bank = QuestionBank(cards: queue.compactMap { report.cards[$0]?.card })
        return queue.map { id in
            let issue = issues[id]!, card = report.cards[id]!.card
            var row: Arguments = ["card_id": .string(id.rawValue), "answer": .string(card.front),
                                  "prompt": .string(card.back), "kind": "recall", "unresolved_misses": .int(issue.misses)]
            let confusion = issue.confusions.filter {
                !report.aside.contains($0.key) && report.cards[$0.key]?.entry.set.kind == .vocabulary
            }.max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }
            if let confusion, let other = report.cards[confusion.key]?.card,
               let choices = bank.contrast(for: card, with: other) {
                row["kind"] = "contrast"
                row["choices"] = .array(choices.map(Value.string))
                row["contrast_meaning"] = .string(other.back)
            } else if issue.spelling > 0 {
                row["kind"] = "spelling"
                row["answer"] = .string(card.spokenTerm)
            } else if let sentence = card.missingTerm {
                row["kind"] = "cloze"
                row["prompt"] = .string(sentence)
                row["meaning"] = .string(card.back)
            }
            if !card.alternatives.isEmpty { row["alternatives"] = .array(card.alternatives.map(Value.string)) }
            return .object(row)
        }
    }

    func weeklyReport() -> Arguments {
        let exercises = exercises()
        let advice: String
        if let first = exercises.first?.objectValue, let term = first["answer"]?.stringValue {
            advice = "Start with “\(term)” from your unresolved mistakes. Try recalling it before looking at the answer."
        } else if !plan.cards.isEmpty {
            advice = "Start with the cards ready in Review."
        } else if report.activeDays == 0 {
            advice = "Try one short session with a vocabulary set to establish a baseline."
        } else {
            advice = "Try typing a few terms from their definitions in Write to check recall."
        }
        let goals: Value = [
            "daily_reviews": settings.dailyReviewGoal.map(Value.int) ?? .null,
            "reviews_today": .int(report.daily.last?.reviews ?? 0),
            "weekly_active_days": settings.weeklyDayGoal.map(Value.int) ?? .null,
            "active_days_since_monday": .int(report.weeklyDays)
        ]
        return ["since": .string(report.start.ISO8601Format()), "activity": .object(activity()),
                "retention": .object(retention()), "terms_added": .int(report.termsAdded),
                "production": report.production.value, "recognition": report.recognition.value,
                "goals": goals, "forecast": .object(forecast()), "exercises": .array(exercises),
                "recommendation": .string(advice)]
    }
}
