import Foundation

/// The user's answer to a card. See docs/scheduler.md.
public enum Grade: Int, Hashable, Sendable, CaseIterable {
    case again = 1, hard, good, easy
}

public enum Level: Hashable, Sendable, CaseIterable {
    case new, learning, familiar, mastered
}

/// What the scheduler knows about a card that has at least one review.
public struct CardSchedule: Hashable, Sendable {
    public enum Phase: Hashable, Sendable {
        case learning(step: Int)
        case review
        case relearning(step: Int)
    }

    public var phase: Phase
    /// Days until the chance to remember the card falls to 90%.
    public var stability: Double
    /// 1 (easy) to 10 (hard).
    public var difficulty: Double
    public var lastReview: Date
    public var due: Date

    /// A card with no schedule is `.new`.
    public var level: Level {
        switch phase {
        case .learning, .relearning: .learning
        case .review: stability < FSRS.masteredStability ? .familiar : .mastered
        }
    }
}

/// FSRS-6 with its default weights, ported from py-fsrs (open-spaced-repetition).
public struct FSRS: Sendable {
    static let weights: [Double] = [
        0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001, 1.8722, 0.1666, 0.796,
        1.4835, 0.0614, 0.2629, 1.6483, 0.6014, 1.8729, 0.5425, 0.0912, 0.0658, 0.1542,
    ]
    /// Anki's "mature": 21 days.
    static let masteredStability = 21.0

    private static let learningSteps: [TimeInterval] = [60, 600]
    private static let relearningSteps: [TimeInterval] = [600]
    private static let maximumInterval = 36500
    private static let minimumStability = 0.001
    private static let day: TimeInterval = 86400
    private static let decay = -weights[20]
    private static let factor = pow(0.9, 1 / decay) - 1

    /// The memory target: the chance to remember a card when it comes back.
    public var desiredRetention: Double

    public init(desiredRetention: Double) {
        self.desiredRetention = desiredRetention
    }

    /// Every reviewed card's schedule, from the merged log. Cards with no review are not in the result.
    public func schedules(in events: [LoggedEvent]) -> [CardID: CardSchedule] {
        var schedules: [CardID: CardSchedule] = [:]
        for logged in events {
            apply(logged.event, to: &schedules)
        }
        return schedules
    }

    public func apply(_ event: ProgressEvent, to schedules: inout [CardID: CardSchedule]) {
        guard case let .card(at, id, kind, _) = event else { return }
        switch kind {
        case .review(let grade):
            schedules[id] = schedule(for: id, from: schedules[id], grade: grade, at: at)
        case .sort(.familiar) where schedules[id] == nil:
            let card = schedule(for: id, from: nil, grade: .good, at: at)
            schedules[id] = graduate(card, at: at, fuzz: Self.unitRandom(card: id, at: at))
        default:
            break
        }
    }

    /// The same calculation drives the answer buttons, live grades and log replay.
    public func schedule(for card: CardID, from previous: CardSchedule?, grade: Grade, at time: Date) -> CardSchedule {
        review(previous, grade: grade, at: time, fuzz: Self.unitRandom(card: card, at: time))
    }

    /// - Parameter fuzz: a number in [0, 1) that picks the interval inside the fuzz range.
    func review(_ schedule: CardSchedule?, grade: Grade, at now: Date, fuzz: Double) -> CardSchedule {
        let w = Self.weights
        guard var card = schedule else {
            let first = CardSchedule(
                phase: .learning(step: 0),
                stability: max(w[grade.rawValue - 1], Self.minimumStability),
                difficulty: Self.clampDifficulty(initialDifficulty(grade)),
                lastReview: now, due: now)
            return advance(first, grade: grade, at: now, fuzz: fuzz)
        }

        // Whole days, rounded down, as py-fsrs counts them. A clock that went back counts as the same day.
        let elapsedDays = (now.timeIntervalSince(card.lastReview) / Self.day).rounded(.down)
        if elapsedDays < 1 {
            card.stability = shortTermStability(card.stability, grade: grade)
        } else {
            let retrievability = pow(1 + Self.factor * elapsedDays / card.stability, Self.decay)
            card.stability = grade == .again
                ? forgetStability(card, retrievability: retrievability)
                : recallStability(card, retrievability: retrievability, grade: grade)
            card.stability = max(card.stability, Self.minimumStability)
        }
        card.difficulty = nextDifficulty(card.difficulty, grade: grade)
        return advance(card, grade: grade, at: now, fuzz: fuzz)
    }

    /// Moves the card to its next phase and due time. Stability and difficulty are already updated.
    private func advance(_ schedule: CardSchedule, grade: Grade, at now: Date, fuzz: Double) -> CardSchedule {
        var card = schedule
        card.lastReview = now

        let steps: [TimeInterval]
        let step: Int
        switch card.phase {
        case .review:
            if grade == .again {
                card.phase = .relearning(step: 0)
                card.due = now + Self.relearningSteps[0]
            } else {
                return graduate(card, at: now, fuzz: fuzz)
            }
            return card
        case .learning(let current):
            (steps, step) = (Self.learningSteps, current)
        case .relearning(let current):
            (steps, step) = (Self.relearningSteps, current)
        }

        let nextStep: Int? = switch grade {
        case .again: 0
        case .hard: step
        case .good: step + 1 < steps.count ? step + 1 : nil
        case .easy: nil
        }
        guard let nextStep else {
            return graduate(card, at: now, fuzz: fuzz)
        }

        card.phase = if case .learning = card.phase { .learning(step: nextStep) } else { .relearning(step: nextStep) }
        let wait: TimeInterval = switch (grade, step) {
        case (.hard, 0) where steps.count == 1: steps[0] * 1.5
        case (.hard, 0): (steps[0] + steps[1]) / 2
        default: steps[nextStep]
        }
        card.due = now + wait
        return card
    }

    private func graduate(_ schedule: CardSchedule, at now: Date, fuzz: Double) -> CardSchedule {
        var card = schedule
        card.phase = .review
        card.due = now + Double(intervalDays(card.stability, fuzz: fuzz)) * Self.day
        return card
    }

    // MARK: Formulas

    private func initialDifficulty(_ grade: Grade) -> Double {
        let w = Self.weights
        return w[4] - exp(w[5] * Double(grade.rawValue - 1)) + 1
    }

    private func nextDifficulty(_ difficulty: Double, grade: Grade) -> Double {
        let w = Self.weights
        let delta = -w[6] * Double(grade.rawValue - 3)
        let damped = difficulty + (10 - difficulty) * delta / 9
        // Mean reversion toward the unclamped initial difficulty of Easy.
        return Self.clampDifficulty(w[7] * initialDifficulty(.easy) + (1 - w[7]) * damped)
    }

    private func recallStability(_ card: CardSchedule, retrievability: Double, grade: Grade) -> Double {
        let w = Self.weights
        let hardPenalty = grade == .hard ? w[15] : 1
        let easyBonus = grade == .easy ? w[16] : 1
        return card.stability * (1 + exp(w[8]) * (11 - card.difficulty) * pow(card.stability, -w[9])
            * (exp((1 - retrievability) * w[10]) - 1) * hardPenalty * easyBonus)
    }

    private func forgetStability(_ card: CardSchedule, retrievability: Double) -> Double {
        let w = Self.weights
        let longTerm = w[11] * pow(card.difficulty, -w[12]) * (pow(card.stability + 1, w[13]) - 1)
            * exp((1 - retrievability) * w[14])
        let shortTerm = card.stability / exp(w[17] * w[18])
        return min(longTerm, shortTerm)
    }

    private func shortTermStability(_ stability: Double, grade: Grade) -> Double {
        let w = Self.weights
        var increase = exp(w[17] * (Double(grade.rawValue) - 3 + w[18])) * pow(stability, -w[19])
        if grade != .again { increase = max(increase, 1) }
        return max(stability * increase, Self.minimumStability)
    }

    /// Whole days until the chance to remember falls to the memory target, with fuzz from 2.5 days up.
    func intervalDays(_ stability: Double, fuzz: Double) -> Int {
        let exact = stability / Self.factor * (pow(desiredRetention, 1 / Self.decay) - 1)
        // Python's round(), which py-fsrs uses, rounds halves to even.
        let days = min(max(Int(exact.rounded(.toNearestOrEven)), 1), Self.maximumInterval)
        guard Double(days) >= 2.5 else { return days }

        var delta = 1.0
        for (start, end, factor) in [(2.5, 7.0, 0.15), (7.0, 20.0, 0.1), (20.0, Double.infinity, 0.05)] {
            delta += factor * max(min(Double(days), end) - start, 0)
        }
        let upper = min(Int((Double(days) + delta).rounded(.toNearestOrEven)), Self.maximumInterval)
        let lower = min(max(2, Int((Double(days) - delta).rounded(.toNearestOrEven))), upper)
        return min(lower + Int((fuzz * Double(upper - lower + 1)).rounded(.down)), Self.maximumInterval)
    }

    private static func clampDifficulty(_ value: Double) -> Double { min(max(value, 1), 10) }

    /// A number in [0, 1) that every device computes alike for the same review.
    /// FNV-1a over the card id and the time, then one SplitMix64 round.
    static func unitRandom(card: CardID, at date: Date) -> Double {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in card.rawValue.utf8 + [0] + Timestamp.format(date).utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
        }
        var z = hash &+ 0x9e37_79b9_7f4a_7c15
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        z ^= z >> 31
        return Double(z >> 11) * 0x1p-53
    }
}
