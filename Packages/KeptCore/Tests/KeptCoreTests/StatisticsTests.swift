import Foundation
import Testing
@testable import KeptCore

@Suite struct StatisticsTests {
    private let a = card("a"), b = card("b"), c = card("c")
    private let now = date("2026-03-30T12:00:00.000Z") // Monday after daylight saving starts in Warsaw.
    private func report(_ mac: [ProgressEvent], _ phone: [ProgressEvent] = []) -> StudyReport {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        let words = [
            Card(id: a, front: "put off", back: "delay"),
            Card(id: b, front: " PUT   OFF ", back: "discourage"),
            Card(id: c, front: "join", back: "connect")
        ]
        let entry = Vault.Entry(id: "work", set: CardSet(title: "Work", kind: .vocabulary, cards: words))
        return StudyReport(entries: [entry], settings: ReviewSettings(),
                           log: ProgressLog.merge([device("mac"): mac, device("phone"): phone]),
                           now: now, calendar: calendar, days: 7)
    }

    @Test func growthCountsDistinctStudiedTermsAndKeepsTheBaseline() {
        let early = now - 20 * 86400
        let stats = report([
            .init(at: early, card: a, kind: .review(.good)),
            .init(at: now, card: b, kind: .review(.again)),
            .init(at: now + 1, card: c, kind: .review(.easy))
        ], [.init(at: now - 86400, card: c, kind: .sort(.familiar))])
        #expect(stats.daily.map(\.terms) == Array(repeating: 1, count: 7))
        #expect(stats.daily.last?.reviews == 1)
        #expect(stats.termsAdded == 0)
        #expect(stats.weeklyDays == 1)
        #expect(stats.activeDays == 2)
        #expect(stats.words(mastered: false) == [b])
        #expect(stats.history(for: c).count == 1)
    }

    @Test func retentionAndActivityFollowLocalStudyDaysAcrossDST() {
        let stats = report([
            .init(at: now - 21 * 86400, card: a, kind: .review(.again)),
            .init(at: now - 9 * 86400, card: a, kind: .review(.good)),
            .init(at: date("2026-03-29T01:59:59.000Z"), card: a, kind: .review(.hard)),
            .init(at: date("2026-03-29T02:00:00.000Z"), card: a, kind: .review(.again)),
            .init(at: now, card: b, kind: .review(.good))
        ], [.init(at: now - 86400, card: a, kind: .review(.easy))])
        #expect(stats.daily.suffix(3).map(\.reviews) == [1, 2, 1])
        #expect(stats.previous.rate == 1)
        #expect(stats.current.rate == 0.5)
        #expect(stats.daily.suffix(3).map(\.retention.rate) == [1, 0, nil])
        #expect(stats.streak == 3)
        #expect(stats.history(for: a, limit: 1).first?.level == stats.progress.schedules[a]?.level)
    }

    @Test func separatesRecognitionRecallAndFocusEvidence() {
        let stats = report([
            .practice(at: now, id: a, attempt: .init(mode: .learn, prompt: .choice, outcome: .correct)),
            .practice(at: now, id: a, attempt: .init(mode: .test, prompt: .typing, outcome: .wrong)),
            .practice(at: now, id: a, attempt: .init(mode: .focus, prompt: .typing, outcome: .correct, retry: true)),
            .practice(at: now, id: a, attempt: .init(mode: .spelling, prompt: .typing, outcome: .correct)),
            .practice(at: now, id: a, attempt: .init(mode: .learn, prompt: .typing, outcome: .correct, hint: true)),
            .init(at: now, card: b, kind: .review(.hard)),
            .init(at: now, card: c, kind: .review(.again)),
            .init(at: now, card: c, kind: .aside)
        ])
        #expect(stats.recognition.rate == 1)
        #expect(stats.production.rate == 0)
        #expect(stats.production.attempts == 1)
        #expect(stats.words(mastered: false) == [a, b])
        #expect(stats.daily.last?.practice == 5)
        #expect(stats.termsAdded == 1)
        #expect(stats.history(for: a).count == 5)
    }

    @Test func emptyVaultShowsNoRates() {
        let stats = report([])
        #expect(stats.current.rate == nil && stats.previous.rate == nil)
        #expect(stats.recognition.rate == nil && stats.production.rate == nil)
        #expect(stats.activeDays == 0 && stats.streak == 0)
        #expect(stats.words(mastered: false).isEmpty)
    }
}
