import Foundation
import KeptCore
import Observation

extension DeviceID {
    // The SwiftPM executable and Finder bundle must append to the same device log.
    static func local(in defaults: UserDefaults = UserDefaults(suiteName: "app.kept.Kept.device")!) -> DeviceID {
        let key = "Kept.deviceID"
        if let value = defaults.string(forKey: key), let id = DeviceID(value) { return id }
        let value = UUID().uuidString.lowercased()
        defaults.set(value, forKey: key)
        return DeviceID(value)!
    }
}

struct SetStats {
    var counts: [Level: Int] = [:]
    var active = 0
    var lastStudy: Date?
}

@MainActor @Observable
final class Library {
    let vault: Vault
    private(set) var entries: [Vault.Entry]
    private(set) var schedules: [CardID: CardSchedule]
    private(set) var aside: SetAside
    private(set) var bestTimes: [String: Int] = [:]
    let scheduler: FSRS

    private init(vault: Vault, entries: [Vault.Entry], schedules: [CardID: CardSchedule],
                 aside: SetAside, scheduler: FSRS, events: [LoggedEvent]) {
        self.vault = vault
        self.entries = entries
        self.schedules = schedules
        self.aside = aside
        self.scheduler = scheduler
        for logged in events { index(logged.event) }
    }

    enum FolderError: LocalizedError {
        case notEmpty

        var errorDescription: String? {
            "Choose an empty folder for a new vault. For an existing vault, use Open a vault."
        }
    }

    @concurrent static func load(_ folder: URL, creating: Bool, device: DeviceID) async throws -> Library {
        let vault: Vault
        if creating {
            let contents = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            guard contents.allSatisfy({ $0 == ".DS_Store" }) else { throw FolderError.notEmpty }
            vault = try Vault(creating: folder, device: device)
        } else {
            vault = try Vault(opening: folder, device: device)
        }
        let entries = try vault.readSets()
        let events = try vault.readProgress()
        let scheduler = FSRS(desiredRetention: 0.9)
        let schedules = scheduler.schedules(in: events)
        let aside = SetAside(events: events)
        return await Library(vault: vault, entries: entries, schedules: schedules, aside: aside, scheduler: scheduler, events: events)
    }

    func save(_ set: CardSet, replacing original: Vault.Entry?) async throws -> Vault.Entry {
        let vault = vault
        let saved = try await Task.detached { try vault.save(set, replacing: original) }.value
        if let index = entries.firstIndex(where: { $0.id == saved.id }) {
            entries[index] = saved
        } else {
            entries.append(saved)
        }
        return saved
    }

    func record(_ event: ProgressEvent) async throws {
        let vault = vault
        try await Task.detached { try vault.append(event) }.value
        scheduler.apply(event, to: &schedules)
        aside.apply(event)
        index(event)
    }

    private func index(_ event: ProgressEvent) {
        if case let .match(_, name, ms) = event {
            bestTimes[name] = min(bestTimes[name] ?? .max, ms)
        }
    }

    func activeCards(in entry: Vault.Entry, at now: Date = .now) -> [Card] {
        entry.set.cards.filter { aside.mark(for: $0.id, at: now, bringsBack: true) == nil }
    }

    func stats(for entry: Vault.Entry, at now: Date) -> SetStats {
        var stats = SetStats()
        for card in entry.set.cards where aside.mark(for: card.id, at: now, bringsBack: true) == nil {
            let schedule = schedules[card.id]
            stats.active += 1
            stats.counts[schedule?.level ?? .new, default: 0] += 1
            if let date = schedule?.lastReview, date > stats.lastStudy ?? .distantPast {
                stats.lastStudy = date
            }
        }
        return stats
    }
}

extension Vault.Entry {
    func matches(_ text: String) -> Bool {
        text.isEmpty || set.title.localizedStandardContains(text) || set.cards.contains { card in
            card.front.localizedStandardContains(text) || card.back.localizedStandardContains(text)
                || card.example?.localizedStandardContains(text) == true
        }
    }
}
