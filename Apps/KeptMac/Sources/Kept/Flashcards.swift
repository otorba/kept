import Foundation
import KeptCore
import Observation

@MainActor @Observable
final class Flashcards {
    private let library: Library
    let title: String
    let total: Int
    let review: ReviewSummary?
    private var remaining: ArraySlice<Card>
    private(set) var revealedAt: Date?
    private(set) var saving = false

    convenience init(library: Library, entry: Vault.Entry, now: Date = .now) {
        self.init(library: library, title: entry.set.title, cards: library.activeCards(in: entry, at: now))
    }

    init(library: Library, title: String, cards: [Card], review: ReviewSummary? = nil) {
        self.library = library
        self.title = title
        self.review = review
        total = cards.count
        remaining = cards[...]
    }

    var current: Card? { remaining.first }
    var position: Int { total - remaining.count + 1 }

    func flip(at now: Date = .now) {
        revealedAt = revealedAt == nil ? now : nil
    }

    func interval(for grade: Grade, card: Card, at time: Date) -> TimeInterval? {
        guard library.gradeEvent(card.id, grade, at: time).kind != .aside else { return nil }
        let next = library.scheduler.schedule(for: card.id, from: library.schedules[card.id], grade: grade, at: time)
        return next.due.timeIntervalSince(time)
    }

    /// Keep the reveal timestamp so the seeded FSRS interval agrees with the button.
    func answer(_ grade: Grade?) async throws {
        guard !saving, let current else { return }
        saving = true
        defer { saving = false }
        if let grade {
            guard let revealedAt else { return }
            try await library.record(library.gradeEvent(current.id, grade, at: revealedAt))
            review?.answered(current, passed: grade != .again)
        } else {
            try await library.record(.init(at: .now, card: current.id, kind: .aside))
        }
        remaining.removeFirst()
        revealedAt = nil
    }
}
