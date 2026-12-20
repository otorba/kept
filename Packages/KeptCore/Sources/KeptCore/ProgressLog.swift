import Foundation

/// One line of a progress log. See docs/format.md.
public enum ProgressEvent: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case aside
        case restore
        case review(Grade)
        case sort(Placement)
    }

    public enum Placement: String, Sendable {
        case new, familiar
    }

    case card(at: Date, id: CardID, kind: Kind, attempt: StudyAttempt? = nil)
    case practice(at: Date, id: CardID, attempt: StudyAttempt)
    case match(at: Date, set: String, ms: Int)

    public init(at: Date, card: CardID, kind: Kind) {
        self = .card(at: at, id: card, kind: kind)
    }

    public var at: Date {
        switch self {
        case .card(let at, _, _, _), .practice(let at, _, _), .match(let at, _, _): at
        }
    }

    public var card: CardID? {
        switch self {
        case .card(_, let id, _, _), .practice(_, let id, _): id
        case .match: nil
        }
    }

    public var attempt: StudyAttempt? {
        switch self {
        case .card(_, _, _, let attempt): attempt
        case .practice(_, _, let attempt): attempt
        case .match: nil
        }
    }

    public var kind: Kind? {
        if case .card(_, _, let kind, _) = self { kind } else { nil }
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
                  let at = raw.at.flatMap(Timestamp.parse) else { continue }
            if raw.type == "match", let name = raw.set, !name.isEmpty, let ms = raw.ms, ms >= 0 {
                events.append(.match(at: at, set: name, ms: ms))
            } else if let card = raw.card.flatMap(CardID.init) {
                if let kind = raw.kind {
                    events.append(.card(at: at, id: card, kind: kind, attempt: raw.attempt?.value))
                } else if raw.type == "practice", let attempt = raw.attempt?.value {
                    events.append(.practice(at: at, id: card, attempt: attempt))
                }
            }
        }
        return events
    }

    /// One complete line, ending with `\n`.
    public static func line(for event: ProgressEvent) -> Data {
        let time = Timestamp.format(event.at)
        let fields: String
        let id: CardID
        switch event {
        case let .match(_, name, ms):
            let quoted = String(decoding: try! JSONEncoder().encode(name), as: UTF8.self)
            return Data("{\"at\":\"\(time)\",\"set\":\(quoted),\"type\":\"match\",\"ms\":\(ms)}\n".utf8)
        case let .practice(_, card, _):
            id = card
            fields = #""type":"practice""#
        case let .card(_, card, kind, _):
            id = card
            fields = switch kind {
            case .restore: #""type":"restore""#
            case .aside: #""type":"aside""#
            case .review(let grade): #""type":"review","grade":\#(grade.rawValue)"#
            case .sort(let result): #""type":"sort","result":"\#(result.rawValue)""#
            }
        }
        var line = Data("{\"at\":\"\(time)\",\"card\":\"\(id)\",\(fields)".utf8)
        if let attempt = event.attempt {
            line.append(contentsOf: #","attempt":"#.utf8)
            line.append(try! JSONEncoder().encode(attempt))
        }
        line.append(contentsOf: "}\n".utf8)
        return line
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
    var result: String?
    var set: String?
    var ms: Int?
    var attempt: OptionalAttempt?

    // Future diagnostics must never prevent an older client from replaying a grade.
    struct OptionalAttempt: Decodable {
        let value: StudyAttempt?
        init(from decoder: Decoder) { value = try? StudyAttempt(from: decoder) }
    }

    var kind: ProgressEvent.Kind? {
        switch type {
        case "restore": .restore
        case "aside": .aside
        case "sort": result.flatMap(ProgressEvent.Placement.init(rawValue:)).map(ProgressEvent.Kind.sort)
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
