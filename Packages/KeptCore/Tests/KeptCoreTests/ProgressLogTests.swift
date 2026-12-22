import Foundation
import Testing
@testable import KeptCore

func date(_ iso: String) -> Date { Timestamp.parse(iso)! }
func card(_ id: String) -> CardID { CardID(id)! }
func device(_ id: String) -> DeviceID { DeviceID(id)! }

@Suite struct ProgressLogTests {
    @Test func diagnosticsSurviveReplayWithoutChangingGrades() throws {
        let data = Data("""
        {"at":"2026-12-05T09:14:03.120Z","card":"a","type":"practice","attempt":{"mode":"learn","prompt":"choice","outcome":"wrong","ms":1542,"confusedWith":"b"}}
        {"at":"2026-12-05T09:14:04.120Z","card":"b","type":"review","grade":1,"attempt":{"mode":"write","prompt":"typing","outcome":"typo"}}
        {"at":"2026-12-05T09:14:05.120Z","card":"c","type":"review","grade":4,"attempt":false}
        {"at":"2026-12-05T09:14:05.120Z","card":"d","type":"practice"}
        """.utf8)
        let events = ProgressLog.parse(data)
        #expect(events.count == 3)
        #expect(events.compactMap(\.kind) == [.review(.again), .review(.easy)])
        let encoded = events.reduce(into: Data()) { $0.append(ProgressLog.line(for: $1)) }
        #expect(String(decoding: encoded, as: UTF8.self).contains("confusedWith"))
        #expect(String(decoding: encoded, as: UTF8.self).contains("typo"))
        #expect(ProgressLog.parse(encoded) == events)
        let progress = StudyProgress(events: ProgressLog.merge([device("mac"): events]), scheduler: ReviewSettings().scheduler)
        #expect(progress.schedules.count == 2)
        #expect(progress.schedules[card("a")] == nil)
        #expect(progress.placements.isEmpty)
    }

    @Test func lineRoundTrips() {
        let event = ProgressEvent(at: date("2026-12-05T09:14:03.120Z"), card: card("k7Q2mX9aP4"), kind: .aside)
        let line = ProgressLog.line(for: event)
        #expect(String(decoding: line, as: UTF8.self) == #"{"at":"2026-12-05T09:14:03.120Z","card":"k7Q2mX9aP4","type":"aside"}"# + "\n")
        #expect(ProgressLog.parse(line) == [event])
    }

    @Test func sortAndMatchRoundTrip() {
        let start = date("2026-12-19T12:00:00.000Z")
        let events: [ProgressEvent] = [
            .match(at: start, set: "work \"words\"", ms: 5901),
            .init(at: start, card: card("a"), kind: .sort(.new)),
            .init(at: start, card: card("b"), kind: .sort(.familiar)),
        ]
        let parsed = ProgressLog.parse(events.reduce(into: Data()) { $0.append(ProgressLog.line(for: $1)) })
        #expect(parsed == events)
        let scheduler = FSRS(desiredRetention: 0.9)
        let schedules = scheduler.schedules(in: ProgressLog.merge([device("mac"): parsed]))
        #expect(schedules.count == 1)
        #expect(schedules[card("b")]?.level == .familiar)
        #expect(schedules[card("b")]?.due == start + 2 * 86400)
    }

    @Test func skipsBrokenAndUnknownLines() {
        let text = """
        {"at":"2026-12-05T09:00:00.000Z","card":"a","type":"aside"}
        not json
        {"at":"2026-12-05T09:01:00.000Z","card":"b","type":"teleport"}
        {"at":"yesterday","card":"c","type":"aside"}
        {"at":"2026-12-05T09:02:00.000Z","type":"aside"}

        {"at":"2026-12-05T09:03:00.000Z","card":"d","type":"aside"}
        {"at":"2026-12-05T09:04:00.000Z","card":"e","ty
        """
        let events = ProgressLog.parse(Data(text.utf8))
        #expect(events.compactMap(\.card) == [card("a"), card("d")])
    }

    @Test func mergeOrdersByTimeThenDeviceThenFilePosition() {
        let t1 = date("2026-12-05T09:00:00.000Z")
        let t2 = date("2026-12-05T10:00:00.000Z")
        let merged = ProgressLog.merge([
            device("phone"): [
                ProgressEvent(at: t2, card: card("p1"), kind: .aside),
                ProgressEvent(at: t1, card: card("p2"), kind: .aside), // clock went back
                ProgressEvent(at: t2, card: card("p3"), kind: .aside),
            ],
            device("mac"): [
                ProgressEvent(at: t2, card: card("m1"), kind: .aside),
            ],
        ])
        #expect(merged.compactMap(\.event.card) == ["p2", "m1", "p1", "p3"].map(card))
        #expect(merged.map(\.device) == ["phone", "mac", "phone", "phone"].map(device))
    }

    @Test func mergeIsTheSameWhateverTheInputOrder() {
        let logs: [DeviceID: [ProgressEvent]] = Dictionary(uniqueKeysWithValues: (0..<5).map { index in
            (device("d\(index)"), (0..<20).map { step in
                ProgressEvent(at: Date(timeIntervalSince1970: TimeInterval((step * 7 + index * 3) % 11)),
                              card: card("c\(index)-\(step)"), kind: .aside)
            })
        })
        let reference = ProgressLog.merge(logs)
        for _ in 0..<10 {
            let shuffled = Dictionary(uniqueKeysWithValues: logs.shuffled())
            #expect(ProgressLog.merge(shuffled) == reference)
        }
    }
}

@Suite struct VaultTests {
    @Test func studyGoalsSurviveSettingsUpdatesAcrossDevices() throws {
        let vault = try makeVault()
        let old = try vault.readSettings()
        var payload = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        #expect(payload["dailyReviewGoal"] == nil && payload["weeklyDayGoal"] == nil)
        payload["dailyReviewGoal"] = 15
        payload["weeklyDayGoal"] = 4
        var next = try JSONDecoder().decode(ReviewSettings.self, from: JSONSerialization.data(withJSONObject: payload))
        next.mixed.toggle()
        try vault.saveSettings(next, replacing: old)
        let phone = try Vault(opening: vault.root, device: device("phone"))
        let data = try JSONEncoder().encode(phone.readSettings())
        let restored = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(restored["dailyReviewGoal"] as? Int == 15)
        #expect(restored["weeklyDayGoal"] as? Int == 4)
        var invalid = next
        invalid.weeklyDayGoal = 8
        #expect(throws: Vault.SettingsError.self) { try phone.saveSettings(invalid, replacing: next) }
        invalid = next
        invalid.dailyReviewGoal = 0
        #expect(throws: Vault.SettingsError.self) { try phone.saveSettings(invalid, replacing: next) }
    }


    private func makeVault(device id: String = "mac") throws -> Vault {
        let root = FileManager.default.temporaryDirectory.appending(path: "kept-\(UUID().uuidString)")
        return try Vault(creating: root, device: device(id))
    }

    @Test func inspectingSetsDoesNotWriteGeneratedIDs() throws {
        let vault = try makeVault()
        let file = vault.setFile(named: "terms")
        let data = Data(#"{"format":"flashcards/1","title":"Terms","kind":"vocabulary","cards":[{"front":"a","back":"b"}]}"#.utf8)
        try data.write(to: file)
        #expect(try vault.readSets(persistAssignedIDs: false).first?.set.title == "Terms")
        #expect(try Data(contentsOf: file) == data)
    }

    @Test func repeatedVocabularyAcrossSetsRequiresConfirmation() throws {
        let vault = try makeVault()
        let first = CardSet(title: "Work", kind: .vocabulary, cards: try CardImport.delimited("put off,delay"))
        let second = CardSet(title: "Travel", kind: .vocabulary, cards: try CardImport.delimited("PUT    OFF,discourage"))
        _ = try vault.save(first, replacing: nil)
        #expect(throws: Vault.LibraryError.self) { try vault.save(second, replacing: nil) }
        #expect(try vault.setNames().count == 1)
        let saved = try vault.save(second, replacing: nil, allowRepeatedTerms: true)
        var edited = saved.set
        edited.cards[0].back = "to discourage"
        #expect(try vault.save(edited, replacing: saved).set == edited)
    }

    @Test func repeatedCreationDoesNotDuplicateTheSet() throws {
        let vault = try makeVault()
        let first = CardSet(title: "My words", kind: .vocabulary, cards: [])
        _ = try vault.save(first, replacing: nil)
        let retry = CardSet(title: " MY   Words ", kind: .vocabulary, cards: [])
        #expect(throws: Vault.LibraryError.duplicateTitle) {
            try vault.save(retry, replacing: nil, requireUniqueTitle: true)
        }
        #expect(try vault.setNames().count == 1)
    }

    @Test func concurrentEditorsCannotBothReplaceTheSameSet() async throws {
        let vault = try makeVault()
        let cards = (0..<300).map { Card(id: .random(), front: "Word \($0)", back: "Definition") }
        let original = try vault.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
        let winners = try await withThrowingTaskGroup(of: String?.self) { group in
            for index in 0..<8 {
                group.addTask {
                    let editor = try Vault(opening: vault.root, device: device("editor-\(index)"))
                    var draft = original.set
                    draft.title = "Edit \(index)"
                    do { return try editor.save(draft, replacing: original).set.title }
                    catch Vault.LibraryError.changed(let name) where name == original.id { return nil }
                }
            }
            var saved: [String] = []
            for try await title in group { if let title { saved.append(title) } }
            return saved
        }
        let final = try vault.readSet(named: original.id)
        #expect(winners == [final.title])
    }

    @Test func concurrentSettingsEditsRejectStaleSnapshots() async throws {
        let vault = try makeVault()
        let saved = try await withThrowingTaskGroup(of: Int.self) { group in
            for limit in 1...12 {
                group.addTask {
                    var next = ReviewSettings()
                    next.reviews = limit
                    do { try vault.saveSettings(next, replacing: ReviewSettings()); return 1 }
                    catch Vault.SettingsError.changed { return 0 }
                }
            }
            return try await group.reduce(0, +)
        }
        #expect(saved == 1)
    }

    @Test func unresolvedCloudVersionsBlockAccessButCachedFilesWorkOffline() throws {
        let file = try makeVault().vaultFile
        try Vault.checkCloudFile(file, hasConflicts: false, downloadStatus: .downloaded)
        try Vault.checkCloudFile(file, hasConflicts: nil, downloadStatus: nil)
        #expect(throws: Vault.OpenError.self) {
            try Vault.checkCloudFile(file, hasConflicts: true, downloadStatus: .current)
        }
    }

    @Test func createsLayoutAndReopens() throws {
        let vault = try makeVault()
        for folder in ["sets", "progress", "media", "backups"] {
            var isDirectory: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: vault.root.appending(path: folder).path(percentEncoded: false), isDirectory: &isDirectory))
            #expect(isDirectory.boolValue)
        }
        _ = try Vault(opening: vault.root, device: device("phone"))
    }

    @Test func rejectsFolderWithoutVaultFile() {
        let root = FileManager.default.temporaryDirectory.appending(path: "kept-\(UUID().uuidString)")
        #expect(throws: Vault.OpenError.missingVaultFile) { try Vault(opening: root, device: device("mac")) }
    }

    @Test func rejectsUnknownVaultFormat() throws {
        let vault = try makeVault()
        try Data(#"{"format":"kept-vault/9"}"#.utf8).write(to: vault.vaultFile)
        #expect(throws: Vault.OpenError.unknownFormat("kept-vault/9")) { try Vault(opening: vault.root, device: device("mac")) }
    }

    @Test func eachDeviceAppendsToItsOwnLogAndReadsAll() throws {
        let mac = try makeVault(device: "mac")
        let phone = try Vault(opening: mac.root, device: device("phone"))
        try mac.append(ProgressEvent(at: date("2026-12-05T09:00:00.000Z"), card: card("a"), kind: .aside))
        try phone.append(ProgressEvent(at: date("2026-12-05T08:00:00.000Z"), card: card("b"), kind: .aside))
        try mac.append(ProgressEvent(at: date("2026-12-05T10:00:00.000Z"), card: card("c"), kind: .aside))

        let macLog = try String(contentsOf: mac.ownLog, encoding: .utf8)
        #expect(macLog.split(separator: "\n").count == 2)
        #expect(!macLog.contains("\"b\""))

        let merged = try phone.readProgress()
        #expect(merged.compactMap(\.event.card) == ["b", "a", "c"].map(card))
    }

    @Test func appendAfterTornLineStartsANewLine() throws {
        let vault = try makeVault()
        try vault.append(ProgressEvent(at: date("2026-12-05T09:00:00.000Z"), card: card("a"), kind: .aside))
        let handle = try FileHandle(forWritingTo: vault.ownLog)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"at":"2026-12-05T09:30"#.utf8))
        try handle.close()

        try vault.append(ProgressEvent(at: date("2026-12-05T10:00:00.000Z"), card: card("b"), kind: .aside))
        #expect(try vault.readProgress().compactMap(\.event.card) == ["a", "b"].map(card))
    }

    @Test func readsVaultWithoutProgressFolder() throws {
        let vault = try makeVault()
        try FileManager.default.removeItem(at: vault.progressFolder)
        #expect(try vault.readProgress().isEmpty)
    }

    @Test func readSetAssignsIDsOnceAndWritesThemBack() throws {
        let vault = try makeVault()
        try Data(#"{"format":"flashcards/1","title":"T","kind":"general","cards":[{"front":"f","back":"b"}]}"#.utf8)
            .write(to: vault.setFile(named: "imported"))
        #expect(try vault.setNames() == ["imported"])

        let first = try vault.readSet(named: "imported")
        let second = try vault.readSet(named: "imported")
        #expect(first == second)
        #expect(try !SetFile.decode(Data(contentsOf: vault.setFile(named: "imported"))).assignedIDs)
    }

    @Test func duplicateInAnotherSetBlocksOpeningBeforeWritingAnyIDs() throws {
        let vault = try makeVault()
        let data = Data(#"{"format":"flashcards/1","title":"T","kind":"general","cards":[{"front":"a","back":"b"},{"id":"shared","front":"c","back":"d"}]}"#.utf8)
        try data.write(to: vault.setFile(named: "one"))
        try data.write(to: vault.setFile(named: "two"))
        #expect(throws: Vault.LibraryError.conflict(card("shared"), "one", "two")) { try vault.readSets() }
        #expect(try Data(contentsOf: vault.setFile(named: "one")) == data)
    }
    @Test func editingPreservesIdentityAndRejectsStaleOrConflictingWrites() throws {
        let vault = try makeVault()
        let original = CardSet(title: "A/B", kind: .general, cards: [Card(id: card("a"), front: "A", back: "B")])
        let first = try vault.save(original, replacing: nil)
        var edited = original
        edited.title = "Renamed"
        edited.cards[0].front = "C"
        let second = try vault.save(edited, replacing: first)
        #expect(second.id == first.id)
        #expect(throws: Vault.LibraryError.changed(first.id)) { try vault.save(original, replacing: first) }
        #expect(throws: Vault.LibraryError.self) { try vault.save(original, replacing: nil) }
        #expect(try vault.readSets().map(\.set) == [edited])
    }

    @Test func settingsAreCompressedAndConflictingChangesAreRejected() throws {
        let vault = try makeVault()
        let initial = try vault.readSettings()
        #expect(initial == ReviewSettings())
        var changed = initial
        changed.target = 95
        changed.included = ["verbs"]
        try vault.saveSettings(changed, replacing: initial)
        let text = try String(contentsOf: vault.vaultFile, encoding: .utf8)
        #expect(!text.contains("verbs"))
        #expect(try vault.readSettings() == changed)
        #expect(throws: Vault.SettingsError.changed) { try vault.saveSettings(initial, replacing: initial) }
        try Data(#"{"format":"kept-vault/1","settings":"bad"}"#.utf8).write(to: vault.vaultFile)
        #expect(throws: Vault.SettingsError.invalid) { try vault.readSettings() }
    }

    @Test func reviewUsesLocalFourAMAndCountsEachCardOnce() throws {
        let vault = try makeVault()
        var settings = ReviewSettings()
        settings.newCards = 2
        settings.reviews = 1
        settings.mixed = false
        let cards = (0..<7).map { Card(id: card("v\($0)"), front: "word", back: "definition") }
        let entry = try vault.save(CardSet(title: "Words", kind: .general, cards: cards), replacing: nil)
        let other = try vault.save(CardSet(title: "More", kind: .general, cards: [
            Card(id: card("other"), front: "more", back: "questions")]), replacing: nil)
        settings.included.insert(entry.id)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let start = date("2026-12-19T04:00:00.000Z")
        var progress = StudyProgress(events: [], scheduler: settings.scheduler)
        for c in cards.prefix(2) {
            progress.apply(.init(at: start - 30 * 86400, card: c.id, kind: .review(.easy)), scheduler: settings.scheduler)
        }
        progress.apply(.init(at: start - 1, card: cards[2].id, kind: .aside), scheduler: settings.scheduler)
        for i in 0...1 {
            progress.apply(.init(at: start + Double(i), card: cards[3].id, kind: .review(.good)), scheduler: settings.scheduler)
        }
        let plan = progress.plan(entries: [other, entry], settings: settings, at: start + 5, calendar: calendar)
        #expect(plan.cards.map(\.id) == [cards[0].id, cards[4].id])
        #expect(plan.days[0] == start)
        #expect(plan.counts == [entry.id: 2])
        #expect(plan.forecast[2] == 1)
        let late = progress.plan(entries: [entry], settings: settings, at: start + 86399, calendar: calendar)
        #expect(late.days[0] == start)
    }

    @Test func shortStepsReturnWhenDueWithoutUsingMoreDailySlots() throws {
        let vault = try makeVault()
        let cards = (0..<3).map { Card(id: card("v\($0)"), front: "word", back: "definition") }
        let entry = try vault.save(CardSet(title: "Words", kind: .general, cards: cards), replacing: nil)
        var settings = ReviewSettings()
        settings.included.insert(entry.id)
        settings.newCards = 1
        settings.reviews = 1
        settings.mixed = false
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let start = date("2026-12-19T12:00:00.000Z")
        var progress = StudyProgress(events: [], scheduler: settings.scheduler)
        func queue(_ date: Date) -> [Card] {
            progress.plan(entries: [entry], settings: settings, at: date, calendar: calendar).cards
        }

        progress.apply(.init(at: start - 30 * 86400, card: cards[1].id, kind: .review(.easy)), scheduler: settings.scheduler)
        progress.apply(.init(at: start, card: cards[0].id, kind: .review(.good)), scheduler: settings.scheduler)
        progress.apply(.init(at: start, card: cards[1].id, kind: .review(.again)), scheduler: settings.scheduler)
        #expect(queue(start + 599).isEmpty)
        #expect(queue(start + 600) == [cards[0], cards[1]])
        for c in cards.prefix(2) {
            progress.apply(.init(at: start + 600, card: c.id, kind: .review(.good)), scheduler: settings.scheduler)
        }
        #expect(queue(start + 601).isEmpty)

        let beforeReset = date("2026-12-20T03:59:30.000Z")
        progress.apply(.init(at: beforeReset, card: cards[2].id, kind: .review(.again)), scheduler: settings.scheduler)
        #expect(queue(beforeReset + 30).isEmpty)
        #expect(queue(beforeReset + 60) == [cards[2]])
    }

    @Test func backupNeverFollowsALinkToLiveSets() throws {
        let vault = try makeVault()
        let live = vault.root.appending(path: "live")
        try FileManager.default.moveItem(at: vault.setsFolder, to: live)
        try FileManager.default.createSymbolicLink(at: vault.setsFolder, withDestinationURL: live)
        #expect(throws: (any Error).self) { try vault.backUp(at: .now) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: vault.backupsFolder.path).isEmpty)
    }

    @Test func deletionPreservesOriginalProgressAndRecoversTheLatestSet() throws {
        let vault = try makeVault()
        let other = try Vault(opening: vault.root, device: device("phone"))
        let set = CardSet(title: "Words", kind: .vocabulary, cards: [Card(id: card("x"), front: "one", back: "1")])
        let entry = try vault.save(set, replacing: nil)
        let keep = try vault.save(CardSet(title: "Other", kind: .general, cards: []), replacing: nil)
        var settings = ReviewSettings()
        settings.included = [entry.id, keep.id]
        settings.sorting = [entry.id]
        try vault.saveSettings(settings, replacing: ReviewSettings())
        try vault.backUp(at: .now)
        var latest = set
        latest.title = "Renamed"
        let edited = try vault.save(latest, replacing: entry)
        try other.append(.init(at: .now, card: card("x"), kind: .review(.good)))
        let events = try vault.readProgress()
        #expect(throws: Vault.LibraryError.changed(entry.id)) { try vault.delete(entry, settings: settings) }
        #expect(throws: Vault.SettingsError.changed) { try vault.delete(edited, settings: ReviewSettings()) }
        #expect(try vault.readSet(named: entry.id) == latest)
        let updated = try vault.delete(edited, settings: settings)
        #expect(try other.readSettings() == updated)
        #expect(updated.included == [keep.id])
        #expect(updated.sorting.isEmpty)
        #expect(try other.setNames() == [keep.id])
        #expect(try other.readProgress() == events)
        let copies = try Vault.backups(in: vault.root)
        #expect(copies.count == 2)
        let snapshot = try #require(copies.first { $0.beforeDeletion })
        let recovered = try snapshot.restore(device: vault.device)
        #expect(try recovered.readSettings() == settings)
        #expect(try recovered.readSet(named: entry.id) == latest)
        #expect(try recovered.readProgress() == events)
        try recovered.append(.init(at: .now, card: card("x"), kind: .review(.again)))
        #expect(try other.readProgress() == events)
        let daily = try #require(copies.first { !$0.beforeDeletion })
        let original = try daily.restore(device: vault.device)
        #expect(try original.readSet(named: entry.id) == set)
        #expect(try original.readProgress().isEmpty)
        #expect(try other.setNames() == [keep.id])
    }

    @Test func invalidBackupAndStaleListingNeverPublishAPartialVault() throws {
        let vault = try makeVault()
        try vault.backUp(at: .now)
        let snapshot = try #require(try Vault.backups(in: vault.root).first)
        let header = snapshot.url.appending(path: "vault.json")
        try Data("bad".utf8).write(to: header)
        #expect(throws: Vault.OpenError.self) { try snapshot.restore(device: vault.device) }
        try FileManager.default.removeItem(at: snapshot.url.appending(path: ".kept-backup"))
        #expect(throws: (any Error).self) { try snapshot.restore(device: vault.device) }
        #expect(try Vault.backups(in: vault.root).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: vault.root.path).count == 5)
    }

    @Test func rotationKeepsTheJustCreatedDeletionBackupWhenDeviceClocksDiffer() throws {
        let vault = try makeVault()
        let start = date("2026-03-01T12:00:00.000Z")
        try vault.backUp(at: start)
        for day in 1...14 {
            _ = try vault.snapshot(at: start + TimeInterval(day * 86400), calendar: .current, beforeDeletion: true)
        }
        let newest = try vault.snapshot(at: start, calendar: .current, beforeDeletion: true)
        let list = try Vault.backups(in: vault.root)
        #expect(list.contains { $0.url.lastPathComponent == newest.lastPathComponent })
        #expect(list.filter { $0.beforeDeletion }.count == 14)
        #expect(list.filter { !$0.beforeDeletion }.count == 1)
    }

    @Test func incompleteDailyFolderIsNeverReportedAsASuccessfulBackup() throws {
        let vault = try makeVault()
        let today = date("2026-03-15T12:00:00.000Z")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let partial = vault.backupsFolder.appending(path: "kept-2026-03-15")
        try FileManager.default.createDirectory(at: partial, withIntermediateDirectories: false)
        #expect(throws: CocoaError.self) { try vault.backUp(at: today, calendar: calendar) }
        #expect(try Vault.backups(in: vault.root).isEmpty)
        try FileManager.default.moveItem(at: partial, to: partial.appendingPathExtension("offline"))
        try vault.backUp(at: today, calendar: calendar)
        #expect(try Vault.backups(in: vault.root).count == 1)
    }

    @Test func backupRotatesOnlyCompletedSnapshots() throws {
        let vault = try makeVault()
        let other = vault.backupsFolder.appending(path: "kept-2020-01-01")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
        let start = date("2026-03-01T12:00:00.000Z")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        for day in 0..<15 {
            try vault.backUp(at: start + TimeInterval(day * 86400), calendar: calendar)
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: vault.backupsFolder.path(percentEncoded: false))
        #expect(names.count == 15)
        #expect(names.contains("kept-2020-01-01"))
        #expect(!names.contains("kept-2026-03-01"))
        _ = try Vault(opening: vault.backupsFolder.appending(path: "kept-2026-03-15"), device: vault.device)
    }

    @Test func studyQueuePutsDueThenMissedThenNewCardsFirst() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cards = ["later", "new", "missed", "overdue", "due"].map { Card(id: card($0), front: $0, back: $0) }
        func event(_ id: String, _ kind: ProgressEvent.Kind, _ days: Double) -> LoggedEvent {
            LoggedEvent(device: DeviceID("mac")!, event: .init(at: now - days * 86400, card: card(id), kind: kind))
        }
        let progress = StudyProgress(events: [
            event("overdue", .review(.easy), 100), event("due", .review(.easy), 60),
            event("later", .review(.easy), 1), event("missed", .review(.easy), 0.6), event("missed", .review(.hard), 0.5)
        ], scheduler: ReviewSettings().scheduler)
        #expect(progress.studyQueue(from: cards, at: now).map(\.front) == ["overdue", "due", "missed", "new", "later"])
        #expect(progress.studyQueue(from: cards, at: now, limit: 2).map(\.front) == ["overdue", "due"])
    }
}
