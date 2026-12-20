import Foundation

/// A card's first mark starts a six-month period. A mark after the check lasts until restored.
public struct SetAside: Sendable {
    public static let returnAfterMonths = 6

    public struct Mark: Sendable {
        public let since: Date
        public let returnsAt: Date?
    }

    private var marks: [CardID: Mark] = [:]

    public init(events: [LoggedEvent]) {
        for logged in events { apply(logged.event) }
    }

    public mutating func apply(_ event: ProgressEvent) {
        guard case let .card(_, id, kind, _) = event else { return }
        switch kind {
        case .aside:
            if let previous = marks[id] {
                guard let check = previous.returnsAt, event.at >= check else { return }
                marks[id] = Mark(since: event.at, returnsAt: nil)
            } else {
                marks[id] = Mark(since: event.at, returnsAt: Self.returnDate(after: event.at))
            }
        case .restore:
            marks.removeValue(forKey: id)
        case .review where needsCheck(id, at: event.at):
            marks.removeValue(forKey: id)
        case .review, .sort:
            break
        }
    }

    public func mark(for card: CardID, at now: Date, bringsBack: Bool) -> Mark? {
        guard let mark = marks[card] else { return nil }
        if bringsBack, let check = mark.returnsAt, now >= check { return nil }
        return mark
    }

    public func needsCheck(_ card: CardID, at now: Date) -> Bool {
        guard let check = marks[card]?.returnsAt else { return false }
        return check <= now
    }

    public static func cards(in events: [LoggedEvent], at now: Date, bringsBack: Bool) -> Set<CardID> {
        let index = SetAside(events: events)
        return Set(index.marks.keys.lazy.filter { index.mark(for: $0, at: now, bringsBack: bringsBack) != nil })
    }

    static func returnDate(after date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        // Adding months to a valid date in the Gregorian calendar always succeeds.
        return calendar.date(byAdding: .month, value: returnAfterMonths, to: date)!
    }
}
