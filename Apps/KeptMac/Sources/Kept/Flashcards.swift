import Foundation
import KeptCore
import Observation

@MainActor @Observable
final class Flashcards {
    private let library: Library
    let title: String
    let total: Int
    private var remaining: ArraySlice<Card>
    private(set) var revealedAt: Date?
    private(set) var saving = false

    convenience init(library: Library, entry: Vault.Entry, now: Date = .now) {
        self.init(library: library, title: entry.set.title, cards: library.activeCards(in: entry, at: now))
    }

    init(library: Library, title: String, cards: [Card]) {
        self.library = library
        self.title = title
        total = cards.count
        remaining = cards[...]
    }

    var current: Card? { remaining.first }
    var position: Int { total - remaining.count + 1 }

    func flip(at now: Date = .now) {
        revealedAt = revealedAt == nil ? now : nil
    }

    func interval(for grade: Grade, card: Card, at time: Date) -> TimeInterval {
        let next = library.scheduler.schedule(for: card.id, from: library.schedules[card.id], grade: grade, at: time)
        return next.due.timeIntervalSince(time)
    }

    /// Keep the reveal timestamp so the seeded FSRS interval agrees with the button.
    func answer(_ grade: Grade?) async throws {
        guard !saving, let current else { return }
        let event: ProgressEvent
        if let grade {
            guard let revealedAt else { return }
            event = ProgressEvent(at: revealedAt, card: current.id, kind: .review(grade))
        } else {
            event = ProgressEvent(at: .now, card: current.id, kind: .aside)
        }
        saving = true
        defer { saving = false }
        try await library.record(event)
        remaining.removeFirst()
        revealedAt = nil
    }
}
