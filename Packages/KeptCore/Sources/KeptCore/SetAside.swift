import Foundation

/// Which cards are set aside at a given time. See "Set aside" in docs/format.md.
public enum SetAside {
    public static let returnAfterMonths = 6

    /// - Parameters:
    ///   - events: the merged log, in merge order.
    ///   - bringsBack: the setting "bring back set-aside cards after 6 months".
    public static func cards(in events: [LoggedEvent], at now: Date, bringsBack: Bool) -> Set<CardID> {
        // Per card: the return time of its first aside, and whether it was set aside again at or after it.
        var state: [CardID: (returnsAt: Date, setAsideAgain: Bool)] = [:]
        for logged in events where logged.event.kind == .aside {
            let event = logged.event
            if let current = state[event.card] {
                if event.at >= current.returnsAt { state[event.card]?.setAsideAgain = true }
            } else {
                state[event.card] = (returnDate(after: event.at), false)
            }
        }

        var aside = Set<CardID>()
        for (card, entry) in state where !bringsBack || now < entry.returnsAt || entry.setAsideAgain {
            aside.insert(card)
        }
        return aside
    }

    static func returnDate(after date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        // Adding months to a valid date in the Gregorian calendar always succeeds.
        return calendar.date(byAdding: .month, value: returnAfterMonths, to: date)!
    }
}
