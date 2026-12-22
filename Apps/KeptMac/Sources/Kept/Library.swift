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
    private(set) var revision = 0
    @ObservationIgnored private var writes = 0
    @ObservationIgnored private var backupDay: Date?
    @ObservationIgnored private var reminderDay: Date?
    @ObservationIgnored var reminders = Reminders.system
    @ObservationIgnored private var files: VaultFiles
    @ObservationIgnored private var hasOwnLog: Bool
    private(set) var entries: [Vault.Entry]
    private(set) var progress: StudyProgress
    private(set) var settings: ReviewSettings
    var scheduler: FSRS { settings.scheduler }
    var schedules: [CardID: CardSchedule] { progress.schedules }
    var aside: SetAside { progress.aside }
    var bestTimes: [String: Int] { progress.bestTimes }

    private init(vault: Vault, entries: [Vault.Entry], settings: ReviewSettings, progress: StudyProgress, files: VaultFiles) {
        self.files = files
        hasOwnLog = files.logs[vault.ownLog.lastPathComponent] != nil
        self.vault = vault
        self.entries = entries
        self.settings = settings
        self.progress = progress
    }

    enum FolderError: LocalizedError {
        case notEmpty, backup

        var errorDescription: String? {
            switch self {
            case .notEmpty: "Choose an empty folder for a new vault. For an existing vault, use Open a vault."
            case .backup: "This folder is a backup. Open the original vault and choose Backups to restore a copy."
            }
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
            if vault.isBackup { throw FolderError.backup }
        }
        let files = try VaultFiles(vault)
        let settings = try vault.readSettings()
        let entries = try vault.readSets()
        let progress = try StudyProgress(events: vault.readProgress(), scheduler: settings.scheduler)
        return await Library(vault: vault, entries: entries, settings: settings, progress: progress, files: files)
    }

    #if DEBUG
    static func uiTestVault() async throws -> Library? {
        guard let input = ProcessInfo.processInfo.environment["KEPT_UI_SET"] else { return nil }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            .appending(path: "Study Vault")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let library = try await load(folder, creating: true, device: DeviceID("uitest")!)
        let entry = try await library.save(SetFile.decode(Data(input.utf8)).set, replacing: nil)
        if let log = ProcessInfo.processInfo.environment["KEPT_UI_PROGRESS"] {
            for event in ProgressLog.parse(Data(log.utf8)) { try await library.record(event) }
        }
        try await library.configure(entry, include: true, sort: true)
        if ProcessInfo.processInfo.environment["KEPT_UI_OUTAGE"] == "1" {
            let header = library.vault.vaultFile
            let offline = folder.appending(path: "offline")
            try FileManager.default.moveItem(at: header, to: offline)
            Task {
                try? await Task.sleep(for: .seconds(6))
                do { try FileManager.default.moveItem(at: offline, to: header) }
                catch { assertionFailure(error.localizedDescription) }
            }
        }
        #if KEPT_NOTIFICATION_TESTS
        if ProcessInfo.processInfo.environment["KEPT_UI_NOTIFICATION"] == "1" {
            try await ReminderDeliveryTest().run(in: library)
        }
        #endif
        return library
    }
    #endif

    /// Rebuild only the parts that changed. Never install a snapshot taken across a local write.
    func refresh() async throws -> Bool {
        let version = revision
        guard writes == 0 else { return false }
        let vault = vault
        let before = files
        let previous = settings
        let requireOwnLog = hasOwnLog
        let changes = try await Task.detached {
            let after = try VaultFiles(vault, previous: before)
            if requireOwnLog && after.logs[vault.ownLog.lastPathComponent] == nil {
                throw CocoaError(.fileReadNoSuchFile)
            }
            let settings = after.header == before.header ? previous : try vault.readSettings()
            let entries = after.sets == before.sets ? nil : try vault.readSets()
            let progress = after.logs == before.logs && settings.target == previous.target ? nil :
                try StudyProgress(events: vault.readProgress(), scheduler: settings.scheduler)
            return (after, settings, entries, progress)
        }.value
        try Task.checkCancellation()
        guard writes == 0, version == revision else { return false }
        if settings != changes.1 || changes.2 != nil || changes.3 != nil {
            revision += 1
            reminderDay = nil
        }
        if settings.reminder && !changes.1.reminder { reminders?.cancel() }
        files = changes.0
        hasOwnLog = files.logs[vault.ownLog.lastPathComponent] != nil
        if settings != changes.1 { settings = changes.1 }
        if let updated = changes.2 { entries = updated }
        if let updated = changes.3 { progress = updated }
        return changes.2 != nil
    }

    func maintain(at now: Date = .now) async throws {
        let today = Calendar.current.startOfDay(for: now)
        var backupError: Error?
        if settings.backupsEnabled, !entries.isEmpty, backupDay != today {
            let vault = vault
            do {
                try await Task.detached { try vault.backUp(at: now) }.value
                backupDay = today
            } catch { backupError = error }
        }
        try Task.checkCancellation()
        if reminderDay != today, let reminders {
            let version = revision
            let scheduled = try await reminders.schedule(settings: settings, entries: entries, progress: progress, now: now) {
                self.revision == version
            }
            if scheduled && version == revision { reminderDay = today }
        }
        if let backupError { throw backupError }
    }

    func stopReminders() {
        revision += 1
        reminders?.cancel()
        reminders = nil
    }

    private func write<T: Sendable>(_ action: @escaping @Sendable (Vault) throws -> T) async throws -> T {
        writes += 1
        defer {
            revision += 1
            writes -= 1
            reminderDay = nil
        }
        let vault = vault
        return try await Task.detached { try action(vault) }.value
    }

    func configure(_ entry: Vault.Entry, include: Bool, sort: Bool = false) async throws {
        var next = settings
        next.include(entry.id, include)
        if sort { next.sorting.insert(entry.id) }
        try await update(next)
    }

    func update(_ next: ReviewSettings, replacing original: ReviewSettings? = nil) async throws {
        let previous = original ?? settings
        guard next != previous else { return }
        let rebuilt = try await write { vault in
            let progress = next.target == previous.target ? nil :
                try StudyProgress(events: vault.readProgress(), scheduler: next.scheduler)
            try vault.saveSettings(next, replacing: previous)
            return progress
        }
        if let rebuilt { progress = rebuilt }
        if settings.reminder && !next.reminder { reminders?.cancel() }
        settings = next
    }

    func statistics(days: Int, now: Date = .now) async throws -> StudyReport {
        let vault = vault, entries = entries, settings = settings
        return try await Task.detached {
            try StudyReport(entries: entries, settings: settings, log: vault.readProgress(), now: now, days: days)
        }.value
    }

    func reviewPlan(at now: Date = .now) -> ReviewPlan {
        progress.plan(entries: entries, settings: settings, at: now)
    }

    func save(_ set: CardSet, replacing original: Vault.Entry?, allowRepeatedTerms: Bool = false) async throws -> Vault.Entry {
        let saved = try await write { try $0.save(set, replacing: original, allowRepeatedTerms: allowRepeatedTerms) }
        if let index = entries.firstIndex(where: { $0.id == saved.id }) {
            entries[index] = saved
        } else {
            entries.append(saved)
        }
        return saved
    }

    func delete(_ entry: Vault.Entry) async throws {
        let previous = settings
        settings = try await write { try $0.delete(entry, settings: previous) }
        entries.removeAll { $0.id == entry.id }
    }

    func gradeEvent(_ id: CardID, _ grade: Grade, at time: Date, attempt: StudyAttempt? = nil) -> ProgressEvent {
        let check = settings.bringsBack && aside.needsCheck(id, at: time)
        return .card(at: time, id: id, kind: check && grade != .again ? .aside : .review(grade), attempt: attempt)
    }

    func submitTest(_ bank: QuestionBank, questions: [TestQuestion], answers: [CardID: String]) async throws {
        let now = Date.now
        try await record(questions.map { question in
            let prompt: StudyAttempt.Prompt = switch question.kind {
            case .choice: .choice
            case .trueFalse: .trueFalse
            case .written: .typing
            case .example: .cloze
            }
            let response = answers[question.id] ?? ""
            let attempt = bank.attempt(for: question.card, response: response, vocabulary: question.vocabulary,
                                       correct: question.accepts(response), mode: .test, prompt: prompt)
            return .practice(at: now, id: question.id, attempt: attempt)
        })
    }

    func record(_ event: ProgressEvent) async throws {
        try await record([event])
    }

    func record(_ events: [ProgressEvent]) async throws {
        guard !events.isEmpty else { return }
        let create = !hasOwnLog
        try await write { try $0.append(events, createIfMissing: create) }
        hasOwnLog = true
        for event in events { progress.apply(event, scheduler: scheduler) }
    }

    func mark(for id: CardID, at now: Date) -> SetAside.Mark? {
        aside.mark(for: id, at: now, bringsBack: settings.bringsBack)
    }

    func activeCards(in entry: Vault.Entry, at now: Date = .now) -> [Card] {
        entry.set.cards.filter { mark(for: $0.id, at: now) == nil }
    }

    func stats(for entry: Vault.Entry, at now: Date) -> SetStats {
        var stats = SetStats()
        for card in entry.set.cards where mark(for: card.id, at: now) == nil {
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
    var vocabulary: Set<CardID> { self.set.kind == .vocabulary ? Set(self.set.cards.lazy.map(\.id)) : [] }

    func matches(_ text: String) -> Bool {
        text.isEmpty || set.title.localizedStandardContains(text) || set.cards.contains { card in
            card.containsText { $0.localizedStandardContains(text) }
        }
    }
}
