import Foundation
import KeptCore
import Observation

extension DeviceID {
    static func local(in defaults: UserDefaults = .standard) -> DeviceID {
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
    let scheduler: FSRS

    private init(vault: Vault, entries: [Vault.Entry], schedules: [CardID: CardSchedule],
                 aside: SetAside, scheduler: FSRS) {
        self.vault = vault
        self.entries = entries
        self.schedules = schedules
        self.aside = aside
        self.scheduler = scheduler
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
        return await Library(vault: vault, entries: entries, schedules: schedules, aside: aside, scheduler: scheduler)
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
        try await Task.detached {
            // A disconnected drive must not become a new, partial vault.
            let open = try Vault(opening: vault.root, device: vault.device)
            try open.append(event)
        }.value
        if case .review(let grade) = event.kind {
            schedules[event.card] = scheduler.schedule(for: event.card, from: schedules[event.card],
                                                        grade: grade, at: event.at)
        } else {
            aside.apply(event)
        }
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
