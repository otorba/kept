import Foundation

public enum SetKind: String, Codable, Sendable, CaseIterable {
    case vocabulary
    case general
}

public struct Card: Identifiable, Hashable, Sendable {
    public var id: CardID
    public var front: String
    public var back: String
    /// `nil` when the file has no example or an empty one.
    public var example: String?

    public var alternatives: [String]
    public var examples: [String]
    public var allExamples: [String] { (example.map { [$0] } ?? []) + examples }

    public func containsText(where matches: (String) -> Bool) -> Bool {
        matches(front) || matches(back) || example.map(matches) == true
            || alternatives.contains(where: matches) || examples.contains(where: matches)
    }

    public init(id: CardID, front: String, back: String, example: String? = nil,
                alternatives: [String] = [], examples: [String] = []) {
        self.id = id
        self.front = front
        self.back = back
        self.example = example
        self.alternatives = alternatives
        self.examples = examples
    }
}

/// One set file, format `flashcards/1`. See docs/format.md.
public struct CardSet: Hashable, Sendable {
    public static let format = "flashcards/1"

    public var title: String
    public var kind: SetKind
    public var cards: [Card]

    public init(title: String, kind: SetKind, cards: [Card]) {
        self.title = title
        self.kind = kind
        self.cards = cards
    }
}

public enum SetFileError: Error, Equatable, Sendable {
    case notJSON
    case unknownFormat(String?)
    case missingField(String)
    case invalidKind(String)
    case emptyTitle
    case emptyFront(cardIndex: Int)
    case emptyBack(cardIndex: Int)
    case invalidCardID(cardIndex: Int)
    case duplicateCardID(CardID)
}

public enum SetFile {
    public struct Decoded: Sendable {
        public var set: CardSet
        /// True when cards had no id and got new ones. The caller writes the set back.
        public var assignedIDs: Bool
    }

    public static func decode(_ data: Data) throws(SetFileError) -> Decoded {
        var generator = SystemRandomNumberGenerator()
        return try decode(data, using: &generator)
    }

    public static func decode<G: RandomNumberGenerator>(_ data: Data, using generator: inout G) throws(SetFileError) -> Decoded {
        let raw: RawSet
        do {
            raw = try JSONDecoder().decode(RawSet.self, from: data)
        } catch {
            throw SetFileError.notJSON
        }

        guard raw.format == CardSet.format else { throw .unknownFormat(raw.format) }
        guard let title = raw.title else { throw .missingField("title") }
        guard let kindName = raw.kind else { throw .missingField("kind") }
        guard let rawCards = raw.cards else { throw .missingField("cards") }
        guard let kind = SetKind(rawValue: kindName) else { throw .invalidKind(kindName) }
        guard !title.isBlank else { throw .emptyTitle }

        // Explicit ids first, so a new id can be checked against every id in the file.
        var seen = Set<CardID>()
        var ids: [CardID?] = []
        ids.reserveCapacity(rawCards.count)
        for (index, rawCard) in rawCards.enumerated() {
            guard let front = rawCard.front, !front.isBlank else { throw .emptyFront(cardIndex: index) }
            guard let back = rawCard.back, !back.isBlank else { throw .emptyBack(cardIndex: index) }
            guard let rawID = rawCard.id else {
                ids.append(nil)
                continue
            }
            guard let id = CardID(rawID) else { throw .invalidCardID(cardIndex: index) }
            guard seen.insert(id).inserted else { throw .duplicateCardID(id) }
            ids.append(id)
        }

        func additions(_ values: [String]?, excluding first: String?) -> [String] {
            var seen = Set([Card.normalized(first ?? "")])
            return (values ?? []).compactMap { value in
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                return !trimmed.isEmpty && seen.insert(Card.normalized(trimmed)).inserted ? trimmed : nil
            }
        }

        var assignedIDs = false
        var cards: [Card] = []
        cards.reserveCapacity(rawCards.count)
        for (rawCard, explicitID) in zip(rawCards, ids) {
            let id: CardID
            if let explicitID {
                id = explicitID
            } else {
                var fresh: CardID
                repeat { fresh = CardID.random(using: &generator) } while !seen.insert(fresh).inserted
                id = fresh
                assignedIDs = true
            }
            // front and back were checked non-nil above.
            let example = rawCard.example.flatMap { $0.isBlank ? nil : $0 }
            let extra = additions(rawCard.examples, excluding: example)
            cards.append(Card(id: id, front: rawCard.front!, back: rawCard.back!, example: example ?? extra.first,
                              alternatives: additions(rawCard.alternatives, excluding: rawCard.front),
                              examples: example == nil ? Array(extra.dropFirst()) : extra))
        }
        return Decoded(set: CardSet(title: title, kind: kind, cards: cards), assignedIDs: assignedIDs)
    }

    /// JSON in the layout of docs/format.md: keys in spec order, one card per line, ending with a newline.
    /// Written by hand because `JSONEncoder` does not keep key order.
    public static func encode(_ set: CardSet) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        // Encoding a String cannot fail.
        func quoted(_ value: String) -> String { String(decoding: try! encoder.encode(value), as: UTF8.self) }

        var text = "{\n"
        text += "  \"format\": \(quoted(CardSet.format)),\n"
        text += "  \"title\": \(quoted(set.title)),\n"
        text += "  \"kind\": \(quoted(set.kind.rawValue)),\n"
        if set.cards.isEmpty {
            text += "  \"cards\": []\n"
        } else {
            text += "  \"cards\": [\n"
            for (index, card) in set.cards.enumerated() {
                text += "    { \"id\": \(quoted(card.id.rawValue)), \"front\": \(quoted(card.front)), \"back\": \(quoted(card.back))"
                if let example = card.example { text += ", \"example\": \(quoted(example))" }
                if !card.alternatives.isEmpty {
                    text += ", \"alternatives\": [\(card.alternatives.map(quoted).joined(separator: ", "))]"
                }
                if !card.examples.isEmpty {
                    text += ", \"examples\": [\(card.examples.map(quoted).joined(separator: ", "))]"
                }
                text += index == set.cards.count - 1 ? " }\n" : " },\n"
            }
            text += "  ]\n"
        }
        text += "}\n"
        return Data(text.utf8)
    }
}

private struct RawSet: Decodable {
    var format: String?
    var title: String?
    var kind: String?
    var cards: [RawCard]?
}

private struct RawCard: Decodable {
    var id: String?
    var front: String?
    var back: String?
    var example: String?
    var alternatives: [String]?
    var examples: [String]?
}

extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
}
