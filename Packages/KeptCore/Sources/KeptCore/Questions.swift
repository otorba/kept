import Foundation

extension Card {
    /// Parentheses in a vocabulary term mark an optional part, as in "push back (on)".
    private var termForms: [String] {
        var forms: [String] = []
        for term in [front] + alternatives {
            if term.contains("(") {
                let full = term.replacing(/[()]/, with: "")
                let short = term.replacing(/\([^()]*\)/, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !full.isEmpty { forms.append(full) }
                if !short.isEmpty { forms.append(short) }
            } else if !term.isEmpty { forms.append(term) }
        }
        return forms
    }

    var answerKeys: Set<String> { Set(termForms.map(Self.normalized)) }

    /// The spelling prompt reads the full expression, including optional words.
    public var spokenTerm: String { front.replacing(/[()]/, with: "") }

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
    public var missingTerm: String? { missingTerm(startingAt: 0) }

    public func missingTerm(startingAt offset: Int) -> String? {
        guard example != nil || !examples.isEmpty else { return nil }
        var forms = termForms
        if front.contains("(") { forms.insert(front, at: 0) }
        guard !forms.isEmpty else { return nil }
        let alternatives = forms.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        let pattern = #"(?i)(?<![\p{L}\p{M}\p{N}])(?:\#(alternatives))(?![\p{L}\p{M}\p{N}])"#
        let sentences = allExamples
        let start = sentences.indices.contains(offset) ? offset : 0
        for index in sentences.indices {
            let sentence = sentences[(start + index) % sentences.count]
            let cue = sentence.replacingOccurrences(of: pattern, with: "______", options: .regularExpression)
            if cue != sentence && cue.contains(where: { $0.isLetter || $0.isNumber }) { return cue }
        }
        return nil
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
            let keys = card.answerKeys
            for key in keys {
                // A shared answer cannot identify a specific confusion.
                answers.updateValue(answers[key] == nil ? card.id : nil, forKey: key)
            }
            let back = Card.normalized(card.back)
            guard fronts.isDisjoint(with: keys), !backs.contains(back) else { continue }
            fronts.formUnion(keys)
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

    /// An exact answer for a different card is evidence of a mix-up, even one letter away.
    public func acceptsWrite(_ response: String, for card: Card, vocabulary: Bool) -> Bool {
        card.accepts(response, vocabulary: vocabulary, allowTypo: answers[Self.answerKey(response)] == nil)
    }

    private static func answerKey(_ response: String) -> String {
        Card.normalized(response.replacing(/[()]/, with: ""))
    }

    public func attempt(for card: Card, response: String, vocabulary: Bool, correct: Bool,
                        mode: StudyAttempt.Mode, prompt: StudyAttempt.Prompt, ms: Int? = nil,
                        overridden: Bool = false, retry: Bool = false, hint: Bool = false) -> StudyAttempt {
        let term = Self.answerKey(response)
        let outcome: StudyAttempt.Outcome
        let typed = prompt == .typing || prompt == .cloze
        if overridden { outcome = .overridden }
        else if term.isEmpty { outcome = .blank }
        else if typed && vocabulary && answers[term] == nil && !card.accepts(response, vocabulary: true, allowTypo: false)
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
        let keys = card.answerKeys
        let definition = Card.normalized(card.back)
        // Each candidate owns disjoint keys, so at most keys.count + 1 can collide.
        for offset in 0..<min(keys.count + 4, pairs.count) {
            let other = pairs[(start + offset) % pairs.count]
            if keys.isDisjoint(with: other.answerKeys), Card.normalized(other.back) != definition {
                choices.append(other)
                if choices.count == 3 { break }
            }
        }
        return choices
    }

    public func contrast(for card: Card, with other: Card) -> [String]? {
        guard card.answerKeys.isDisjoint(with: other.answerKeys),
              Card.normalized(card.back) != Card.normalized(other.back) else { return nil }
        return [card.front, other.front].shuffled()
    }

    public func choices(for card: Card) -> [String] {
        let others = alternatives(for: card)
        return others.isEmpty ? [] : ([card.front] + others.map(\.front)).shuffled()
    }

    public func trueFalse(for card: Card, vocabulary: Bool) -> TestQuestion? {
        guard let other = alternatives(for: card).first else { return nil }
        return TestQuestion(card: card, kind: .trueFalse(Bool.random() ? card.back : other.back), vocabulary: vocabulary)
    }

    public func test(cards: [Card], vocabulary: Bool) -> [TestQuestion] {
        cards.shuffled().prefix(10).enumerated().map { index, card in
            let kind: TestQuestion.Kind
            switch index % 4 {
            case 0:
                let options = choices(for: card)
                kind = options.isEmpty ? .written : .choice(options)
            case 1:
                if let question = trueFalse(for: card, vocabulary: vocabulary) { return question }
                kind = .written
            case 3 where vocabulary:
                kind = card.missingTerm(startingAt: Int.random(in: 0...card.examples.count)).map(TestQuestion.Kind.example) ?? .written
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

    /// The sentence to judge in a true or false question.
    public var claim: String? {
        guard case .trueFalse(let definition) = kind else { return nil }
        return "“\(card.front)” means “\(definition)”."
    }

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
