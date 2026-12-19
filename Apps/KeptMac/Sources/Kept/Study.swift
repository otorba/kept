import Foundation
import KeptCore
import Observation

enum StudyMode: String, CaseIterable {
    case flashcards = "Flashcards", learn = "Learn", write = "Write", match = "Match", test = "Test"

    var details: (icon: String, description: String) {
        switch self {
        case .flashcards: ("rectangle.on.rectangle", "Flip the card and grade yourself")
        case .learn: ("graduationcap", "Rounds that go from choice to typing")
        case .write: ("pencil", "Type each answer from memory")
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
    private var cards: [Card]
    private var index = 0
    private var next: [Card] = []
    private var typing: Set<CardID> = []
    private var graded: Set<CardID> = []
    private(set) var known = 0
    private(set) var round = 1
    private(set) var options: [String] = []
    private(set) var response: String?
    private(set) var correct = false
    private(set) var saving = false
    private var answeredAt = Date.now

    convenience init(library: Library, entry: Vault.Entry, mode: StudyMode) {
        self.init(library: library, cards: library.activeCards(in: entry), title: entry.set.title,
                  vocabulary: entry.set.kind == .vocabulary, mode: mode)
    }

    init(library: Library, cards: [Card], title: String, vocabulary: Bool, mode: StudyMode, review: ReviewSummary? = nil) {
        self.library = library
        self.mode = mode
        self.title = title
        self.vocabulary = vocabulary
        self.review = review
        self.cards = cards
        bank = QuestionBank(cards: cards)
        prepare()
    }

    var current: Card? { cards.indices.contains(index) ? cards[index] : nil }
    var progress: String { "\(index + 1) of \(cards.count)" }
    var unseen: Int { round == 1 ? max(0, cards.count - index - 1) : 0 }
    var typingCount: Int { typing.count }
    var choiceCount: Int { cards.count - index + next.count - unseen - typingCount }

    private func isVocabulary(_ card: Card) -> Bool {
        review?.vocabulary.contains(card.id) ?? vocabulary
    }

    var movesToTyping: Bool {
        guard let current else { return false }
        return !options.isEmpty && (review == nil || isVocabulary(current))
    }

    private func prepare() {
        response = nil
        correct = false
        guard let current, mode == .learn, !typing.contains(current.id) else {
            options = []
            return
        }
        if review != nil, let level = library.schedules[current.id]?.level, level == .familiar || level == .mastered {
            options = []
            return
        }
        options = bank.choices(for: current)
        if options.isEmpty { typing.insert(current.id) }
    }

    func check(_ text: String) {
        guard let current, response == nil else { return }
        answeredAt = .now
        response = text
        correct = options.isEmpty
            ? current.accepts(text, vocabulary: isVocabulary(current), allowTypo: mode == .write && review == nil)
            : current.front == text
    }

    func advance(override: Bool = false, setAside: Bool = false) async throws {
        guard !saving, let current, response != nil || setAside else { return }
        saving = true
        defer { saving = false }
        let passed = correct || override
        // A vocabulary choice can reveal a miss, but only typing can earn Good.
        let needsRecall = passed && movesToTyping
        let event: ProgressEvent?
        if setAside {
            event = .init(at: .now, card: current.id, kind: .aside)
        } else if !graded.contains(current.id) && !(needsRecall && isVocabulary(current)) {
            event = library.gradeEvent(current.id, passed ? .good : .again, at: answeredAt)
        } else {
            event = nil
        }
        if let event {
            try await library.record(event)
            if !setAside { review?.answered(current, passed: passed) }
        }
        if event?.kind == .aside {
            typing.remove(current.id)
            bank.remove(current.id)
        } else if passed && !needsRecall {
            known += 1
            typing.remove(current.id)
        } else {
            if event != nil { graded.insert(current.id) }
            if passed { typing.insert(current.id) }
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
    private(set) var penalty = 0
    private(set) var result: Int?

    init(cards: [Card]) {
        tiles = QuestionBank(cards: cards).matchPairs().flatMap {
            [Tile(card: $0, front: true), Tile(card: $0, front: false)]
        }.shuffled()
    }

    var milliseconds: Int {
        if let result { return result }
        let elapsed = start.duration(to: .now).components
        return (Int(elapsed.seconds) + penalty) * 1000 + Int(elapsed.attoseconds / 1_000_000_000_000_000)
    }

    func pick(_ tile: Tile) {
        guard !matched.contains(tile.card.id) else { return }
        guard let first = selected else { selected = tile; return }
        selected = nil
        if first.id == tile.id { return }
        if first.card.id == tile.card.id {
            matched.insert(tile.card.id)
            if matched.count * 2 == tiles.count { result = milliseconds }
        } else {
            penalty += 1
            selected = tile
        }
    }
}
