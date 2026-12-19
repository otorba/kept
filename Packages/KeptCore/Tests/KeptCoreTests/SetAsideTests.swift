import Foundation
import Testing
@testable import KeptCore

@Suite struct SetAsideTests {
    private func aside(_ id: String, at iso: String, on dev: String = "mac") -> LoggedEvent {
        LoggedEvent(device: device(dev), event: ProgressEvent(at: date(iso), card: card(id), kind: .aside))
    }

    @Test func asideUntilSixCalendarMonthsLater() {
        let events = [aside("a", at: "2026-01-31T12:00:00.000Z")]
        // Jan 31 + 6 months clamps to Jul 31.
        #expect(SetAside.cards(in: events, at: date("2026-07-31T11:59:59.999Z"), bringsBack: true) == [card("a")])
        #expect(SetAside.cards(in: events, at: date("2026-07-31T12:00:00.000Z"), bringsBack: true).isEmpty)
    }

    @Test func staysAsideWhenSettingIsOff() {
        let events = [aside("a", at: "2026-01-01T00:00:00.000Z")]
        #expect(SetAside.cards(in: events, at: date("2030-01-01T00:00:00.000Z"), bringsBack: false) == [card("a")])
    }

    @Test func comesBackOnlyOnce() {
        let events = [
            aside("a", at: "2026-01-01T00:00:00.000Z"),
            aside("a", at: "2026-08-01T00:00:00.000Z"),
        ]
        #expect(SetAside.cards(in: events, at: date("2027-06-01T00:00:00.000Z"), bringsBack: true) == [card("a")])
    }

    @Test func secondAsideBeforeReturnChangesNothing() {
        // Two devices set the same card aside before their logs synced.
        let events = ProgressLog.merge([
            device("mac"): [ProgressEvent(at: date("2026-01-01T00:00:00.000Z"), card: card("a"), kind: .aside)],
            device("phone"): [ProgressEvent(at: date("2026-01-02T00:00:00.000Z"), card: card("a"), kind: .aside)],
        ])
        #expect(SetAside.cards(in: events, at: date("2026-07-01T00:00:00.000Z"), bringsBack: true).isEmpty)
    }

    @Test func cardsAreIndependent() {
        let events = [
            aside("a", at: "2026-01-01T00:00:00.000Z"),
            aside("b", at: "2026-05-01T00:00:00.000Z"),
        ]
        #expect(SetAside.cards(in: events, at: date("2026-08-01T00:00:00.000Z"), bringsBack: true) == [card("b")])
    }

    @Test func restoreOnAnotherDevicePreservesScheduleAndResetsReturn() throws {
        let start = date("2026-01-01T10:00:00.000Z")
        let answer = ProgressEvent(at: start, card: card("x"), kind: .review(.easy))
        let mark = ProgressEvent(at: start + 1, card: answer.card, kind: .aside)
        let restore = ProgressEvent(at: start + 2, card: answer.card, kind: .restore)
        let events = ProgressLog.merge([
            device("mac"): [answer, mark],
            device("phone"): ProgressLog.parse(ProgressLog.line(for: restore)),
        ])
        var index = SetAside(events: events)
        #expect(index.mark(for: answer.card, at: restore.at, bringsBack: true) == nil)
        let fsrs = FSRS(desiredRetention: 0.9)
        let preview = fsrs.schedule(for: answer.card, from: nil, grade: .easy, at: start)
        #expect(fsrs.schedules(in: events)[answer.card] == preview)

        let later = date("2026-03-01T10:00:00.000Z")
        index.apply(ProgressEvent(at: later, card: answer.card, kind: .aside))
        let next = try #require(index.mark(for: answer.card, at: later, bringsBack: true))
        #expect(next.returnsAt == date("2026-09-01T10:00:00.000Z"))
    }
}
