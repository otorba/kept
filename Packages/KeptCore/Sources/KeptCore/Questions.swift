import Foundation

extension Card {
    /// Parentheses in a vocabulary term mark an optional part, as in "push back (on)".
    private var shortTerm: String {
        front.replacing(/\([^()]*\)/, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var termForms: [String] {
        guard front.contains("(") else { return [front] }
        return [front.replacing(/[()]/, with: ""), shortTerm].filter { !$0.isEmpty }
    }

    public static func normalized(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public func accepts(_ response: String, vocabulary: Bool, allowTypo: Bool) -> Bool {
        let typed = Self.normalized(response)
        guard !typed.isEmpty else { return false }
        guard vocabulary else { return typed == Self.normalized(front) }
        let answer = Self.normalized(response.replacing(/[()]/, with: ""))
        for form in termForms {
            let expected = Self.normalized(form)
            guard !expected.isEmpty else { continue }
            if expected == answer { return true }
            if allowTypo, expected.count >= 5, !expected.contains(where: \.isNumber),
               Self.oneTypo(Array(expected), Array(answer)) { return true }
        }
        return false
    }

    /// One insertion, deletion, substitution or transposition. Only scan the unmatched suffix once.
    private static func oneTypo(_ a: [Character], _ b: [Character]) -> Bool {
        guard abs(a.count - b.count) <= 1 else { return false }
        var i = 0
        while i < min(a.count, b.count), a[i] == b[i] { i += 1 }
        if a.count > b.count { return a.dropFirst(i + 1) == b.dropFirst(i) }
        if b.count > a.count { return b.dropFirst(i + 1) == a.dropFirst(i) }
        if a.dropFirst(i + 1) == b.dropFirst(i + 1) { return true }
        return i + 1 < a.count && a[i] == b[i + 1] && a[i + 1] == b[i]
            && a.dropFirst(i + 2) == b.dropFirst(i + 2)
    }

    /// Reuse the spelling variants accepted by typing, including optional parts.
    public var missingTerm: String? {
        guard let example else { return nil }
        var forms = termForms
        if front.contains("(") { forms.insert(front, at: 0) }
        let alternatives = forms.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        let pattern = #"(?i)(?<![\p{L}\p{M}\p{N}])(?:\#(alternatives))(?![\p{L}\p{M}\p{N}])"#
        let cue = example.replacingOccurrences(of: pattern, with: "______", options: .regularExpression)
        guard cue != example, cue.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        return cue
    }
}

/// Distinct terms and definitions prevent ambiguous pairs and multiple right options.
public struct QuestionBank: Sendable {
    private var pairs: [Card]
    private var answers: [String: CardID?] = [:]
    private var indices: [CardID: Int] = [:]

    public init(cards: [Card]) {
        var fronts: Set<String> = []
        var backs: Set<String> = []
        var pairs: [Card] = []
        for card in cards.shuffled() {
            let key = Card.normalized(card.front)
            // An ambiguous term is never evidence of confusing two specific cards.
            answers.updateValue(answers[key] == nil ? card.id : nil, forKey: key)
            let front = card.front.lowercased()
            let back = card.back.lowercased()
            guard !fronts.contains(front), !backs.contains(back) else { continue }
            fronts.insert(front)
            backs.insert(back)
            indices[card.id] = pairs.count
            pairs.append(card)
        }
        self.pairs = pairs
    }

    public mutating func remove(_ id: CardID) {
        guard let index = indices.removeValue(forKey: id) else { return }
        let last = pairs.removeLast()
        if index < pairs.count {
            pairs[index] = last
            indices[last.id] = index
        }
    }

    public func attempt(for card: Card, response: String, vocabulary: Bool, correct: Bool,
                        mode: StudyAttempt.Mode, prompt: StudyAttempt.Prompt, ms: Int? = nil,
                        overridden: Bool = false, retry: Bool = false, hint: Bool = false) -> StudyAttempt {
        let term = Card.normalized(response)
        let outcome: StudyAttempt.Outcome
        let typed = prompt == .typing || prompt == .cloze
        if overridden { outcome = .overridden }
        else if term.isEmpty { outcome = .blank }
        else if typed && vocabulary && !card.accepts(response, vocabulary: true, allowTypo: false)
                    && card.accepts(response, vocabulary: true, allowTypo: true) {
            outcome = correct ? .acceptedTypo : .typo
        } else { outcome = correct ? .correct : .wrong }
        let other = !correct && !overridden && prompt != .trueFalse ? answers[term] ?? nil : nil
        return StudyAttempt(mode: mode, prompt: prompt, outcome: outcome, ms: ms,
                            confusedWith: other == card.id ? nil : other, retry: retry, hint: hint)
    }

    public func matchPairs() -> [Card] { Array(pairs.prefix(6)) }

    private func alternatives(for card: Card) -> [Card] {
        guard !pairs.isEmpty else { return [] }
        let start = Int.random(in: pairs.indices)
        var choices: [Card] = []
        // At most one candidate shares the term and one shares the definition.
        for offset in 0..<min(5, pairs.count) {
            let other = pairs[(start + offset) % pairs.count]
            if other.front.caseInsensitiveCompare(card.front) != .orderedSame,
               other.back.caseInsensitiveCompare(card.back) != .orderedSame {
                choices.append(other)
                if choices.count == 3 { break }
            }
        }
        return choices
    }

    public func choices(for card: Card) -> [String] {
        let others = alternatives(for: card)
        return others.isEmpty ? [] : ([card.front] + others.map(\.front)).shuffled()
    }

    public func test(cards: [Card], vocabulary: Bool) -> [TestQuestion] {
        cards.shuffled().prefix(10).enumerated().map { index, card in
            let kind: TestQuestion.Kind
            switch index % 4 {
            case 0:
                let options = choices(for: card)
                kind = options.isEmpty ? .written : .choice(options)
            case 1:
                if let other = alternatives(for: card).first {
                    kind = .trueFalse(Bool.random() ? card.back : other.back)
                } else {
                    kind = .written
                }
            case 3 where vocabulary:
                kind = card.missingTerm.map(TestQuestion.Kind.example) ?? .written
            default:
                kind = .written
            }
            return TestQuestion(card: card, kind: kind, vocabulary: vocabulary)
        }
    }
}

public struct TestQuestion: Identifiable, Sendable {
    public enum Kind: Sendable {
        case choice([String]), trueFalse(String), written, example(String)
    }

    public let card: Card
    public let kind: Kind
    public let vocabulary: Bool
    public var id: CardID { card.id }

    public var answer: String {
        if case .trueFalse(let definition) = kind { return card.back == definition ? "True" : "False" }
        return card.front
    }

    public func accepts(_ response: String) -> Bool {
        switch kind {
        case .choice, .trueFalse: response == answer
        case .example, .written: card.accepts(response, vocabulary: vocabulary, allowTypo: false)
        }
    }
}
