import Foundation

public struct ReviewSettings: Codable, Equatable, Sendable {
    public enum Questions: String, Codable, Sendable, CaseIterable {
        case automatic, flashcards, typing
    }

    public var dailyReviewGoal: Int?
    public var weeklyDayGoal: Int?
    public var reviews = 40
    public var newCards = 10
    public var target = 90
    public var mixed = true
    public var questions = Questions.automatic
    public var included: Set<String> = []
    public var bringsBack = true
    public var reminder = false
    private var dailyBackup: Bool?
    public var backupsEnabled: Bool {
        get { dailyBackup ?? true }
        set { dailyBackup = newValue }
    }
    public var minuteOfDay = 510
    public var sorting: Set<String> = []

    public init() {}

    public mutating func include(_ id: String, _ enabled: Bool) {
        if enabled { included.insert(id) }
        else { included.remove(id) }
    }

    public var scheduler: FSRS { FSRS(desiredRetention: Double(target) / 100) }

    fileprivate var valid: Bool {
        (dailyReviewGoal ?? 1) > 0 && (1...7).contains(weeklyDayGoal ?? 1)
            && reviews >= 0 && newCards >= 0 && [85, 90, 95].contains(target) && (0..<1440).contains(minuteOfDay)
    }
}

extension Vault {
    public enum SettingsError: LocalizedError {
        case invalid, changed

        public var errorDescription: String? {
            switch self {
            case .invalid: "Could not read the compressed settings in vault.json."
            case .changed: "Settings changed on disk. Reopen this vault to load the latest settings."
            }
        }
    }

    private func decodeSettings(_ header: [String: Any]) throws -> ReviewSettings {
        guard let value = header["settings"] else { return ReviewSettings() }
        guard let string = value as? String, let data = Data(base64Encoded: string),
              let plain = try? (data as NSData).decompressed(using: .zlib),
              let settings = try? JSONDecoder().decode(ReviewSettings.self, from: plain as Data),
              settings.valid else { throw SettingsError.invalid }
        return settings
    }

    public func readSettings() throws -> ReviewSettings { try decodeSettings(validateHeader()) }

    public func saveSettings(_ settings: ReviewSettings, replacing original: ReviewSettings) throws {
        try coordinated { try writeSettings(settings, replacing: original) }
    }

    func writeSettings(_ settings: ReviewSettings, replacing original: ReviewSettings) throws {
        var header = try validateHeader()
        guard try decodeSettings(header) == original else { throw SettingsError.changed }
        guard settings.valid else { throw SettingsError.invalid }
        let plain = try JSONEncoder().encode(settings)
        let compressed = try (plain as NSData).compressed(using: .zlib)
        header["settings"] = (compressed as Data).base64EncodedString()
        let data = try JSONSerialization.data(withJSONObject: header, options: [.sortedKeys, .withoutEscapingSlashes])
        try (data + Data([10])).write(to: vaultFile, options: .atomic)
    }
}

/// All derived state can be rebuilt in merge order or updated after a successful local append.
public struct StudyProgress: Sendable {
    public private(set) var schedules: [CardID: CardSchedule] = [:]
    public private(set) var aside = SetAside(events: [])
    public private(set) var bestTimes: [String: Int] = [:]
    public private(set) var placements: [CardID: ProgressEvent.Kind] = [:]
    /// Unresolved difficulties since the last independent recall, rebuilt from both devices.
    public struct Difficulty: Sendable {
        public fileprivate(set) var misses = 0
        public fileprivate(set) var spelling = 0
        public fileprivate(set) var confusions: [CardID: Int] = [:]
        public fileprivate(set) var lastMiss = Date.distantPast
    }
    public private(set) var difficulties: [CardID: Difficulty] = [:]

    private mutating func trackDifficulty(_ event: ProgressEvent) {
        guard let id = event.card else { return }
        let attempt = event.attempt
        guard attempt?.retry != true, attempt?.hint != true else { return }
        // Dictation supplies the term, so it cannot resolve a meaning mix-up.
        if attempt?.mode == .spelling && attempt?.outcome == .correct {
            difficulties[id]?.spelling = 0
            return
        }
        let missed: Bool
        if case .review(let grade) = event.kind {
            missed = grade == .again || grade == .hard || attempt?.outcome == .acceptedTypo
        } else if let attempt {
            missed = [.blank, .typo, .wrong, .acceptedTypo].contains(attempt.outcome)
        } else { return }
        if missed {
            difficulties[id, default: Difficulty()].misses += 1
            difficulties[id]?.lastMiss = event.at
            if attempt?.mode == .spelling || attempt?.outcome == .typo || attempt?.outcome == .acceptedTypo {
                difficulties[id]?.spelling += 1
            }
            if let other = attempt?.confusedWith {
                difficulties[id]?.confusions[other, default: 0] += 1
            }
        } else if attempt == nil || (attempt?.outcome == .correct &&
            (attempt?.prompt == .typing || attempt?.prompt == .cloze || attempt?.prompt == .selfGrade)) {
            difficulties.removeValue(forKey: id)
        }
    }

    private var introduced: [CardID: Date] = [:]
    private var reviewed: Set<CardID> = []

    public init(events: [LoggedEvent], scheduler: FSRS) {
        for logged in events { apply(logged.event, scheduler: scheduler) }
    }

    public mutating func apply(_ event: ProgressEvent, scheduler: FSRS) {
        trackDifficulty(event)
        switch event {
        case let .match(_, name, ms):
            bestTimes[name] = min(bestTimes[name] ?? .max, ms)
        case .practice: return
        case let .card(at, id, kind, _):
            switch kind {
            case .review:
                if schedules[id] == nil { introduced[id] = at }
                reviewed.insert(id)
            case .sort, .aside:
                if placements[id] == nil { placements[id] = kind }
            case .restore:
                break
            }
            scheduler.apply(event, to: &schedules)
            aside.apply(event)
        }
    }

    /// One Study session. Due cards come first, then unresolved misses, new cards and the next ones due.
    public func studyQueue(from cards: [Card], at now: Date, limit: Int = 20) -> [Card] {
        let ranked = cards.enumerated().map { index, card in
            let rank: (tier: Int, order: Double)
            let schedule = schedules[card.id]
            if aside.needsCheck(card.id, at: now) {
                rank = (0, 0)
            } else if let schedule, schedule.due <= now {
                rank = (0, schedule.due.timeIntervalSince(now))
            } else if let issue = difficulties[card.id] {
                rank = (1, -Double(issue.misses))
            } else if let schedule {
                rank = (3, schedule.due.timeIntervalSince(now))
            } else {
                rank = (2, 0)
            }
            return (tier: rank.tier, order: rank.order, index: index, card: card)
        }
        return ranked.sorted { ($0.tier, $0.order, $0.index) < ($1.tier, $1.order, $1.index) }
            .prefix(limit).map(\.card)
    }

    public func plan(entries: [Vault.Entry], settings: ReviewSettings, at now: Date,
                     calendar: Calendar = .current) -> ReviewPlan {
        let today = calendar.studyDay(containing: now)
        let days = (0...7).map { calendar.date(byAdding: .day, value: $0, to: today)! }
        var plan = ReviewPlan(days: Array(days.prefix(7)))
        var reviews = settings.reviews
        var fresh = settings.newCards
        var candidates: [(card: Card, set: String, isNew: Bool, counted: Bool)] = []
        for entry in entries where settings.included.contains(entry.id) {
            for card in entry.set.cards {
                let id = card.id
                if aside.mark(for: id, at: now, bringsBack: settings.bringsBack) != nil { continue }
                let schedule = schedules[id]
                plan.levels[schedule?.level ?? .new, default: 0] += 1
                if aside.needsCheck(id, at: now) {
                    candidates.append((card, entry.id, isNew: false, counted: false))
                } else if let schedule {
                    let seenToday = reviewed.contains(id) && schedule.lastReview >= today
                    if seenToday {
                        if let first = introduced[id], first >= today { fresh = max(0, fresh - 1) }
                        else { reviews = max(0, reviews - 1) }
                    }
                    if schedule.due >= days[1] {
                        if let day = (1...6).first(where: { schedule.due < days[$0 + 1] }) {
                            plan.forecast[day] += 1
                        }
                    } else if schedule.level == .learning ? schedule.due <= now : !seenToday {
                        candidates.append((card, entry.id, isNew: false, counted: seenToday))
                    }
                } else {
                    candidates.append((card, entry.id, isNew: true, counted: false))
                }
            }
        }
        // Today's usage is known only after seeing every included card.
        for item in candidates {
            if item.isNew {
                guard fresh > 0 else { continue }
                fresh -= 1
            } else if !item.counted {
                guard reviews > 0 else { continue }
                reviews -= 1
            }
            plan.counts[item.set, default: 0] += 1
            plan.cards.append(item.card)
        }
        if settings.mixed {
            // Fisher-Yates with the same stable card/time seed used for FSRS fuzz.
            for i in plan.cards.indices.reversed() where i > 0 {
                let fraction = FSRS.unitRandom(card: plan.cards[i].id, at: today)
                plan.cards.swapAt(i, Int(fraction * Double(i + 1)))
            }
        }
        plan.forecast[0] = plan.cards.count
        return plan
    }
}

extension Calendar {
    public func studyDay(containing now: Date) -> Date {
        let start = date(bySettingHour: 4, minute: 0, second: 0, of: now)!
        return now < start ? date(byAdding: .day, value: -1, to: start)! : start
    }
}

public struct ReviewPlan: Sendable {
    public let days: [Date]
    public fileprivate(set) var cards: [Card] = []
    public fileprivate(set) var counts: [String: Int] = [:]
    public fileprivate(set) var levels: [Level: Int] = [:]
    public fileprivate(set) var forecast = Array(repeating: 0, count: 7)
}
