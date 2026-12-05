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
}
