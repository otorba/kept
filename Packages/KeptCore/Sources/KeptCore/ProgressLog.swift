import Foundation

/// One line of a progress log. See docs/format.md.
public struct ProgressEvent: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case aside
        case restore
        case review(Grade)
    }

    public var at: Date
    public var card: CardID
    public var kind: Kind

    public init(at: Date, card: CardID, kind: Kind) {
        self.at = at
        self.card = card
        self.kind = kind
    }
}

/// An event with the device whose log it came from.
public struct LoggedEvent: Hashable, Sendable {
    public var device: DeviceID
    public var event: ProgressEvent
}

public enum ProgressLog {
    /// The events of one log file, in file order. Lines that are not complete, valid events are skipped.
    public static func parse(_ data: Data) -> [ProgressEvent] {
        var events: [ProgressEvent] = []
        let decoder = JSONDecoder()
        for line in data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true) {
            guard let raw = try? decoder.decode(RawEvent.self, from: line),
                  let at = raw.at.flatMap(Timestamp.parse),
                  let card = raw.card.flatMap(CardID.init),
                  let kind = raw.kind
            else { continue }
            events.append(ProgressEvent(at: at, card: card, kind: kind))
        }
        return events
    }

    /// One complete line, ending with `\n`.
    public static func line(for event: ProgressEvent) -> Data {
        // Card ids hold only characters that need no JSON escaping.
        let fields = switch event.kind {
        case .restore: #""type":"restore""#
        case .aside: #""type":"aside""#
        case .review(let grade): #""type":"review","grade":\#(grade.rawValue)"#
        }
        return Data("{\"at\":\"\(Timestamp.format(event.at))\",\"card\":\"\(event.card.rawValue)\",\(fields)}\n".utf8)
    }

    /// All devices' events in one order that every device computes alike:
    /// by time, then device id, then position in the device's file.
    public static func merge(_ logs: [DeviceID: [ProgressEvent]]) -> [LoggedEvent] {
        var keyed: [(event: LoggedEvent, index: Int)] = []
        keyed.reserveCapacity(logs.values.reduce(0) { $0 + $1.count })
        for (device, events) in logs {
            for (index, event) in events.enumerated() {
                keyed.append((LoggedEvent(device: device, event: event), index))
            }
        }
        keyed.sort { lhs, rhs in
            if lhs.event.event.at != rhs.event.event.at { return lhs.event.event.at < rhs.event.event.at }
            if lhs.event.device != rhs.event.device { return lhs.event.device < rhs.event.device }
            return lhs.index < rhs.index
        }
        return keyed.map(\.event)
    }
}

private struct RawEvent: Decodable {
    var at: String?
    var card: String?
    var type: String?
    var grade: Int?

    var kind: ProgressEvent.Kind? {
        switch type {
        case "restore": .restore
        case "aside": .aside
        case "review": grade.flatMap(Grade.init(rawValue:)).map(ProgressEvent.Kind.review)
        default: nil
        }
    }
}

/// ISO 8601, UTC, milliseconds: `2026-12-05T09:14:03.120Z`.
enum Timestamp {
    private static let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .gmt)

    static func format(_ date: Date) -> String { date.formatted(style) }
    static func parse(_ string: String) -> Date? { try? style.parse(string) }
}
