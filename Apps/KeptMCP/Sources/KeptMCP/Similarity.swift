import Foundation
import KeptCore
import MCP
import NaturalLanguage

func similarCards(_ args: Arguments, in vault: Vault) throws -> Arguments {
    guard let front = args["front"]?.stringValue.map(Card.normalized), !front.isEmpty,
          args["back"] == nil || args["back"]?.stringValue != nil,
          args["related_terms"] == nil || args["related_terms"]?.arrayValue != nil else {
        throw KeptError("Supply a term, optionally its definition and synonyms.")
    }
    let back = args["back"]?.stringValue.map(Card.normalized)
    let related = try (args["related_terms"]?.arrayValue ?? []).map { value in
        guard let term = value.stringValue, !Card.normalized(term).isEmpty else {
            throw KeptError("Related terms must be nonempty strings.")
        }
        return term
    }
    guard related.count <= 10 else { throw KeptError("Supply at most ten related terms.") }
    let sentence = NLEmbedding.sentenceEmbedding(for: .english)
    let word = NLEmbedding.wordEmbedding(for: .english)
    let wordQuery = word?.contains(front) == true

    // Exact evidence always outranks model suggestions. Distance is a ranking signal, not a probability.
    func match(_ card: Card) -> (Double, String)? {
        let term = Card.normalized(card.front)
        if term == front { return (-4, "same_term") }
        if card.accepts(front, vocabulary: true, allowTypo: false) { return (-3, "accepted_answer") }
        let definition = Card.normalized(card.back)
        if definition == back { return (-2, "same_definition") }
        if related.contains(where: { card.accepts($0, vocabulary: true, allowTypo: false) }) {
            return (-1, "related_term")
        }
        let model = wordQuery && word?.contains(term) == true ? word : sentence
        let distance = model?.distance(between: front, and: term) ?? 2
        if let sentence, let back, !back.isEmpty {
            let meaning = sentence.distance(between: back, and: definition)
            if meaning < min(0.95, distance) { return (meaning, "similar_definition") }
        }
        return distance < 0.95 ? (distance, "similar_term") : nil
    }

    var best: [(distance: Double, reason: String, card: Card, entry: Vault.Entry)] = []
    var more = false
    for entry in try vault.readSets(persistAssignedIDs: false) where entry.set.kind == .vocabulary {
        for card in entry.set.cards {
            guard let (distance, reason) = match(card) else { continue }
            let index = best.firstIndex { $0.distance > distance } ?? best.count
            best.insert((distance, reason, card, entry), at: index)
            if best.count > 10 { best.removeLast(); more = true }
        }
    }
    let matches: [Value] = best.map { candidate in
        var item = cardDetails(candidate.card, in: candidate.entry)
        item["reason"] = .string(candidate.reason)
        return .object(item)
    }
    return ["matches": .array(matches), "more": .bool(more),
            "english_word_model": .bool(word != nil), "english_sentence_model": .bool(sentence != nil)]
}
