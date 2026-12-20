import Foundation

public struct ReviewSettings: Codable, Equatable, Sendable {
    public enum Questions: String, Codable, Sendable, CaseIterable {
        case automatic, flashcards, typing
    }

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
        reviews >= 0 && newCards >= 0 && [85, 90, 95].contains(target) && (0..<1440).contains(minuteOfDay)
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
    private var introduced: [CardID: Date] = [:]
    private var reviewed: Set<CardID> = []

    public init(events: [LoggedEvent], scheduler: FSRS) {
        for logged in events { apply(logged.event, scheduler: scheduler) }
    }

    public mutating func apply(_ event: ProgressEvent, scheduler: FSRS) {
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

    public func plan(entries: [Vault.Entry], settings: ReviewSettings, at now: Date,
                     calendar: Calendar = .current) -> ReviewPlan {
        let start = calendar.date(bySettingHour: 4, minute: 0, second: 0, of: now)!
        let today = now < start ? calendar.date(byAdding: .day, value: -1, to: start)! : start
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

public struct ReviewPlan: Sendable {
    public let days: [Date]
    public fileprivate(set) var cards: [Card] = []
    public fileprivate(set) var counts: [String: Int] = [:]
    public fileprivate(set) var levels: [Level: Int] = [:]
    public fileprivate(set) var forecast = Array(repeating: 0, count: 7)
}
