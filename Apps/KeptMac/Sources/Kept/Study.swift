import Foundation
import KeptCore
import Observation

extension Duration {
    var milliseconds: Int {
        let parts = components
        return Int(parts.seconds) * 1000 + Int(parts.attoseconds / 1_000_000_000_000_000)
    }
}

enum StudyMode: String, CaseIterable {
    case study = "Study", flashcards = "Flashcards", learn = "Learn", write = "Write", match = "Match", test = "Test"

    case spelling = "Spelling", focus = "Focus practice"

    var practiceOnly: Bool { self == .focus || self == .spelling }

    /// Study and Learn introduce new words, then lead from recognition to recall.
    var staged: Bool { self == .study || self == .learn }

    var details: (icon: String, description: String) {
        switch self {
        case .study: ("sparkles", "Mixed questions that adapt to how well you know each card")
        case .flashcards: ("rectangle.on.rectangle", "Flip the card and grade yourself")
        case .learn: ("graduationcap", "Rounds that go from choice to typing")
        case .write: ("pencil", "Type each answer from memory")
        case .spelling: ("speaker.wave.2", "Listen and type the exact term")
        case .focus: ("scope", "Practice recent misses and mix-ups")
        case .test: ("checklist", "Mixed questions with a score")
        case .match: ("square.grid.2x2", "Pair terms and definitions on time")
        }
    }
}

@Observable @MainActor
final class Practice {
    let library: Library
    let title: String
    let mode: StudyMode
    private let vocabulary: Bool
    let review: ReviewSummary?
    private var bank: QuestionBank
    private var byID: [CardID: Card]
    private var cards: [Card]
    private(set) var contrast: Card?
    private var index = 0
    private var next: [Card] = []
    private var typing: Set<CardID> = []
    private var misses: [CardID: Int] = [:]
    private static let groupSize = 5
    private(set) var introductions: ArraySlice<Card> = []
    private(set) var context: String?
    private(set) var statement: TestQuestion?
    private(set) var dictation = false
    private(set) var known = 0
    private(set) var round = 1
    private(set) var options: [String] = []
    private(set) var response: String?
    private(set) var correct = false
    private(set) var saving = false
    private var started = ContinuousClock.now
    private var answerMS = 0
    private var usedHint = false
    private var answeredAt = Date.now

    convenience init(library: Library, entry: Vault.Entry, mode: StudyMode) {
        let cards = library.activeCards(in: entry)
        let queue: [Card]
        let issues = library.progress.difficulties
        if mode.practiceOnly {
            let ranked = cards.filter { mode == .spelling || issues[$0.id] != nil }.sorted { a, b in
                let lhs = issues[a.id], rhs = issues[b.id]
                let x = mode == .spelling ? lhs?.spelling : lhs?.misses
                let y = mode == .spelling ? rhs?.spelling : rhs?.misses
                if (x ?? 0) != (y ?? 0) { return (x ?? 0) > (y ?? 0) }
                let first = lhs?.lastMiss ?? .distantPast, second = rhs?.lastMiss ?? .distantPast
                return first == second ? a.id < b.id : first > second
            }
            queue = mode == .focus ? Array(ranked.prefix(10)) : ranked
        } else if mode == .study {
            queue = library.progress.studyQueue(from: cards, at: .now)
        } else { queue = cards }
        self.init(library: library, cards: queue, title: entry.set.title,
                  vocabulary: entry.set.kind == .vocabulary, mode: mode, optionsFrom: cards)
    }

    /// An explicit queue (Review or a selected word) is already filtered.
    init(library: Library, cards: [Card], title: String, vocabulary: Bool, mode: StudyMode,
         review: ReviewSummary? = nil, optionsFrom pool: [Card]? = nil) {
        self.library = library
        self.mode = mode
        self.title = title
        self.vocabulary = vocabulary
        self.review = review
        self.cards = cards
        let candidates = pool ?? cards
        byID = Dictionary(uniqueKeysWithValues: candidates.lazy.map { ($0.id, $0) })
        bank = QuestionBank(cards: candidates)
        prepare()
    }

    var current: Card? { cards.indices.contains(index) ? cards[index] : nil }
    var progress: String { "\(index + 1) of \(cards.count)" }
    var unseen: Int { round == 1 ? max(0, cards.count - index - 1) : 0 }
    var typingCount: Int { typing.count }
    var choiceCount: Int { cards.count - index + next.count - unseen - typingCount }

    func isVocabulary(_ card: Card) -> Bool {
        review?.vocabulary.contains(card.id) ?? vocabulary
    }

    var spelling: Bool { mode == .spelling || dictation }

    var movesToTyping: Bool {
        guard let current else { return false }
        return dictation || !options.isEmpty && (review == nil || isVocabulary(current))
    }

    var hint: Character? {
        guard let current, options.isEmpty, !dictation, response == nil,
              misses[current.id, default: 0] >= 2,
              let initial = current.front.first, initial.isLetter,
              current.front.dropFirst().contains(where: \.isLetter) else { return nil }
        return initial
    }

    func nextWord() {
        introductions = introductions.dropFirst()
        if introductions.isEmpty { prepareQuestion() }
    }

    private func prepare() {
        response = nil
        correct = false
        context = nil
        contrast = nil
        statement = nil
        dictation = false
        options = []
        if mode.staged, round == 1, index.isMultiple(of: Self.groupSize) {
            let now = Date.now
            introductions = cards[index...].prefix(Self.groupSize).filter { card in
                isVocabulary(card) && library.schedules[card.id] == nil
                    && !library.aside.needsCheck(card.id, at: now)
            }[...]
            if !introductions.isEmpty { return }
        }
        prepareQuestion()
    }

    private func prepareQuestion() {
        started = .now
        guard let current, mode.staged || mode == .focus else { return }
        let word = isVocabulary(current)
        if typing.contains(current.id) {
            // Vary the first recall. After a miss, ask from the definition.
            if mode == .study, word, misses[current.id] == nil, Bool.random() { hideTerm(in: current) }
            return
        }
        let level = library.schedules[current.id]?.level
        let strong = level == .familiar || level == .mastered
        let returning = word && library.aside.needsCheck(current.id, at: .now)
        let issues = word ? library.progress.difficulties[current.id] : nil
        if !returning {
            if !strong || mode == .focus, let issues,
               let pair = issues.confusions.filter({ byID[$0.key] != nil && $0.value >= (mode == .focus ? 1 : 2) })
                    .max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }),
               let other = byID[pair.key], let choices = bank.contrast(for: current, with: other) {
                contrast = other
                options = choices
            } else if mode == .study, let issues, issues.spelling > 0 {
                dictation = true
            } else if strong && (word || review != nil || mode == .study) {
                if word, mode.staged, level == .mastered || (mode == .study && Bool.random()) {
                    hideTerm(in: current)
                }
            } else if mode == .study, Bool.random(), let question = bank.trueFalse(for: current, vocabulary: word) {
                statement = question
                options = ["True", "False"]
            } else if mode.staged {
                options = bank.choices(for: current)
            }
        }
        if options.isEmpty && !dictation { typing.insert(current.id) }
    }

    private func hideTerm(in card: Card) {
        context = card.missingTerm(startingAt: Int.random(in: 0...card.examples.count))
    }

    /// Ignores a slot that the current question does not have.
    func choose(_ index: Int) {
        guard options.indices.contains(index) else { return }
        check(options[index])
    }

    func check(_ text: String) {
        guard introductions.isEmpty, let current, response == nil else { return }
        answerMS = started.duration(to: .now).milliseconds
        usedHint = hint != nil
        answeredAt = .now
        response = text
        if spelling {
            correct = Card.normalized(text) == Card.normalized(current.spokenTerm)
            return
        }
        if let statement {
            correct = statement.accepts(text)
        } else if !options.isEmpty {
            correct = current.front == text
        } else if mode == .write && review == nil {
            correct = bank.acceptsWrite(text, for: current, vocabulary: isVocabulary(current))
        } else {
            correct = current.accepts(text, vocabulary: isVocabulary(current), allowTypo: false)
        }
    }

    func advance(override: Bool = false, setAside: Bool = false) async throws {
        guard !saving, let current, response != nil || setAside else { return }
        saving = true
        defer { saving = false }
        let passed = correct || override
        // A choice can reveal a miss, but only recall can earn Good. Dictation gives the term away either way.
        let needsRecall = movesToTyping && (passed || dictation)
        let adaptive = mode == .study || ((mode == .learn || mode == .focus) && isVocabulary(current))
        let shouldGrade = !mode.practiceOnly && (adaptive ? !needsRecall && misses[current.id] == nil : round == 1)
        let event: ProgressEvent
        if setAside {
            event = .init(at: .now, card: current.id, kind: .aside)
        } else if let response {
            let source: StudyAttempt.Mode = switch mode {
            case .focus: .focus
            case .spelling: .spelling
            case .study where dictation: .spelling
            case .study, .learn: .learn
            default: .write
            }
            let attempt = bank.attempt(for: current, response: response, vocabulary: isVocabulary(current),
                                       correct: correct, mode: review != nil ? .review : source,
                                       prompt: statement != nil ? .trueFalse : !options.isEmpty ? .choice : context == nil ? .typing : .cloze,
                                       ms: answerMS, overridden: override && !correct,
                                       retry: misses[current.id] != nil || (round > 1 && !adaptive), hint: usedHint)
            event = shouldGrade
                ? library.gradeEvent(current.id, passed ? .good : .again, at: answeredAt, attempt: attempt)
                : .practice(at: answeredAt, id: current.id, attempt: attempt)
        } else { return }
        try await library.record(event)
        if !setAside && shouldGrade { review?.answered(current, passed: passed) }
        if event.kind == .aside {
            typing.remove(current.id)
            bank.remove(current.id)
            byID.removeValue(forKey: current.id)
        } else if passed && !needsRecall {
            known += 1
            typing.remove(current.id)
        } else {
            if adaptive && !passed && !dictation { misses[current.id, default: 0] += 1 }
            if needsRecall { typing.insert(current.id) }
            next.append(current)
        }
        index += 1
        if index == cards.count, !next.isEmpty {
            cards = next
            next = []
            round += 1
            index = 0
        }
        prepare()
    }
}

@Observable @MainActor
final class MatchRound {
    struct Tile: Identifiable {
        let card: Card
        let front: Bool
        var id: String { card.id.rawValue + (front ? ":front" : ":back") }
        var text: String { front ? card.front : card.back }
    }

    let tiles: [Tile]
    private let start = ContinuousClock.now
    private(set) var selected: Tile?
    private(set) var matched: Set<CardID> = []
    private var attempts: [ProgressEvent] = []
    private(set) var penalty = 0
    private(set) var result: Int?

    init(cards: [Card]) {
        tiles = QuestionBank(cards: cards).matchPairs().flatMap {
            [Tile(card: $0, front: true), Tile(card: $0, front: false)]
        }.shuffled()
    }

    var milliseconds: Int {
        if let result { return result }
        return start.duration(to: .now).milliseconds + penalty * 1000
    }

    func save(to library: Library, set: String) async throws {
        guard let result else { return }
        try await library.record(attempts + [.match(at: .now, set: set, ms: result)])
    }

    /// Whether the tile completed a right or wrong pair. Nil when it only changed the selection.
    @discardableResult
    func pick(_ tile: Tile) -> Bool? {
        guard !matched.contains(tile.card.id) else { return nil }
        guard let first = selected else { selected = tile; return nil }
        selected = nil
        if first.id == tile.id { return nil }
        let correct = first.card.id == tile.card.id
        let attempt = StudyAttempt(mode: .match, prompt: .pair, outcome: correct ? .correct : .wrong,
                                   confusedWith: correct || first.front == tile.front ? nil : tile.card.id)
        attempts.append(.practice(at: .now, id: first.card.id, attempt: attempt))
        if correct {
            matched.insert(tile.card.id)
            if matched.count * 2 == tiles.count { result = milliseconds }
        } else {
            penalty += 1
            selected = tile
        }
        return correct
    }
}
