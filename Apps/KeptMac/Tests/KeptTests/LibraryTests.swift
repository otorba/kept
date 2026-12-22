import AVFoundation
import Foundation
import KeptCore
import SwiftUI
import Testing
import UserNotifications
@testable import Kept

@Suite @MainActor struct LibraryTests {
    private func makeLibrary() async throws -> Library {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return try await Library.load(folder, creating: true, device: DeviceID("mac")!)
    }

    private func reminderLibrary() async throws -> Library {
        let library = try await makeLibrary()
        let card = Card(id: .random(), front: "Q", back: "A")
        let entry = try await library.save(CardSet(title: "Words", kind: .general, cards: [card]), replacing: nil)
        var settings = library.settings
        settings.reminder = true
        settings.include(entry.id, true)
        try await library.update(settings)
        return library
    }

    @Test func failedBackupDoesNotBlockRemindersAndRetriesThatDay() async throws {
        let library = try await reminderLibrary()
        let backups = library.vault.backupsFolder
        let now = Calendar.current.startOfDay(for: .now)
        var added = 0
        library.reminders = Reminders(authorized: { true }, remove: { _ in }, add: { _ in added += 1 })
        let moved = library.vault.root.appending(path: "offline")
        try FileManager.default.moveItem(at: backups, to: moved)
        try Data().write(to: URL(fileURLWithPath: backups.path, isDirectory: false))
        await #expect(throws: CocoaError.self) { try await library.maintain(at: now) }
        #expect(added == 7)
        try FileManager.default.removeItem(at: backups)
        try FileManager.default.moveItem(at: moved, to: backups)
        try await library.maintain(at: now + 60)
        #expect(try Vault.backups(in: library.vault.root).count == 1)
        #expect(added == 7)
    }

    @Test func failedReminderRetriesThenDisablingCancelsImmediately() async throws {
        let library = try await reminderLibrary()
        let now = Calendar.current.startOfDay(for: .now)
        var pending: [String: UNNotificationRequest] = [:]
        var attempts = 0
        library.reminders = Reminders(authorized: { true }, remove: { ids in
            for id in ids { pending[id] = nil }
        }, add: { request in
            attempts += 1
            if attempts == 2 { throw CocoaError(.fileWriteUnknown) }
            pending[request.identifier] = request
        })
        await #expect(throws: CocoaError.self) { try await library.maintain(at: now) }
        try await library.maintain(at: now + 60)
        #expect(pending.count == 7)
        let trigger = pending["kept.review.0"]?.trigger as? UNCalendarNotificationTrigger
        #expect(trigger?.dateComponents.hour == 8)
        #expect(trigger?.dateComponents.minute == 30)
        #expect(trigger?.repeats == false)
        try await library.maintain(at: now + 120)
        #expect(attempts == 9)
        var settings = library.settings
        settings.reminder = false
        try await library.update(settings)
        #expect(pending.isEmpty)
    }

    @Test func grantingPermissionLaterRestoresRemindersWithoutEditingTheVault() async throws {
        let library = try await reminderLibrary()
        let now = Calendar.current.startOfDay(for: .now)
        var allowed = false
        var added = 0
        library.reminders = Reminders(authorized: { allowed }, remove: { _ in }, add: { _ in added += 1 })
        try await library.maintain(at: now)
        #expect(added == 0)
        allowed = true
        try await library.maintain(at: now + 60)
        #expect(added == 7)
        try await library.maintain(at: now + 120)
        #expect(added == 7)
    }

    @Test func closingDuringAuthorizationCannotLeaveRemindersBehind() async throws {
        let library = try await reminderLibrary()
        let suite = "app.kept.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = VaultSession(defaults: defaults)
        await session.open(library.vault.root, creating: false)
        let active = try #require(session.library)
        var pending: Set<String> = ["kept.review.0", "unrelated"]
        active.reminders = Reminders(authorized: {
            session.close()
            return true
        }, remove: { pending.subtract($0) }, add: { pending.insert($0.identifier) })
        try await active.maintain()
        #expect(pending == ["unrelated"])
    }

    @Test func deviceIDSurvivesRelaunch() throws {
        let suite = "app.kept.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = DeviceID.local(in: defaults)
        let reopened = try #require(UserDefaults(suiteName: suite))
        #expect(DeviceID.local(in: reopened) == first)
    }

    @Test func reopenNeverCreatesAnUnavailableVaultAndCloseForgetsIt() async throws {
        let suite = "app.kept.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = try await makeLibrary()
        let root = library.vault.root
        let first = VaultSession(defaults: defaults)
        await first.open(root, creating: false)
        #expect(first.library != nil)
        let offline = root.appendingPathComponent("vault-offline.json")
        try FileManager.default.moveItem(at: library.vault.vaultFile, to: offline)
        let failed = VaultSession(defaults: defaults)
        await failed.resume()
        #expect(failed.reconnecting != nil)
        #expect(failed.error == nil)
        #expect(failed.library == nil)
        #expect(!FileManager.default.fileExists(atPath: library.vault.vaultFile.path))
        try FileManager.default.moveItem(at: offline, to: library.vault.vaultFile)
        await failed.resume()
        #expect(failed.library != nil)
        #expect(failed.reconnecting == nil)
        failed.close()
        let last = VaultSession(defaults: defaults)
        await last.resume()
        #expect(last.library == nil)
        #expect(last.error == nil)
    }

    @Test func pickerIdentifiesTheSelectedFolderWhenTheVaultHeaderIsMissing() async throws {
        let suite = "app.kept.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = try await makeLibrary()
        let session = VaultSession(defaults: defaults)
        await session.open(library.vault.setsFolder, creating: false)
        let message = try #require(session.error)
        #expect(message.contains("“sets”"))
        #expect(message.contains("vault.json"))
        #expect(session.reconnecting == nil)
        #expect(session.backupsRoot == nil)
    }

    @Test func firstOpenWaitsForCloudDownloadsEvenWhenABackupExists() async throws {
        let suite = "app.kept.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = try await makeLibrary()
        let root = library.vault.root
        try library.vault.backUp(at: .now)
        let entry = try await library.save(CardSet(title: "From Mac", kind: .general, cards: []), replacing: nil)
        var waiting: [Vault.OpenError] = [.downloading("vault.json"), .missingVaultFile, .downloading(entry.id + ".json")]
        let session = VaultSession(defaults: defaults) { url, creating, device in
            if !waiting.isEmpty { throw waiting.removeFirst() }
            return try await Library.load(url, creating: creating, device: device)
        }
        await session.open(root, creating: false)
        #expect(session.backupsRoot == nil)
        #expect(session.error == nil)
        #expect(session.reconnecting == Vault.OpenError.downloading("vault.json").localizedDescription)
        await session.resume()
        #expect(session.reconnecting == Vault.OpenError.missingVaultFile.localizedDescription)
        await session.resume()
        #expect(session.reconnecting == Vault.OpenError.downloading(entry.id + ".json").localizedDescription)
        await session.resume()
        #expect(session.reconnecting == nil)
        #expect(session.library?.entries.first?.id == entry.id)
        let reopened = VaultSession(defaults: defaults)
        await reopened.resume()
        #expect(reopened.library?.entries.first?.id == entry.id)
    }

    @Test func closingDuringFirstDownloadCancelsThePendingSelection() async throws {
        let suite = "app.kept.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = try await makeLibrary()
        let session = VaultSession(defaults: defaults) { _, _, _ in
            throw Vault.OpenError.downloading("vault.json")
        }
        await session.open(library.vault.root, creating: false)
        #expect(session.reconnecting != nil)
        session.close()
        await session.resume()
        #expect(session.reconnecting == nil)
        #expect(session.library == nil)
        #expect(session.error == nil)
    }

    @Test func damagedVaultCanRecoverFromTheLastDailyCopy() async throws {
        let suite = "app.kept.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = try await makeLibrary()
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: []), replacing: nil)
        let session = VaultSession(defaults: defaults)
        await session.open(library.vault.root, creating: false)
        try library.vault.backUp(at: .now)
        try Data("damaged".utf8).write(to: library.vault.vaultFile)
        let next = VaultSession(defaults: defaults)
        await next.resume()
        #expect(next.library == nil)
        #expect(next.error != nil)
        let root = try #require(next.backupsRoot)
        let backup = try #require(try Vault.backups(in: root).first)
        let recovered = try backup.restore(device: library.vault.device)
        await next.open(recovered.root, creating: false)
        #expect(next.backupsRoot == nil)
        #expect(next.library?.entries.first?.id == entry.id)
        #expect(try Data(contentsOf: library.vault.vaultFile) == Data("damaged".utf8))
    }

    @Test func pickerCannotTurnABackupIntoALiveVault() async throws {
        let library = try await makeLibrary()
        try library.vault.backUp(at: .now)
        let backup = try #require(try Vault.backups(in: library.vault.root).first)
        await #expect(throws: Library.FolderError.self) {
            try await Library.load(backup.url, creating: false, device: library.vault.device)
        }
    }

    @Test func failedDeletionLeavesTheOpenLibraryUnchanged() async throws {
        let library = try await makeLibrary()
        let set = CardSet(title: "Verbs", kind: .vocabulary, cards: [])
        let entry = try await library.save(set, replacing: nil)
        try await library.configure(entry, include: true, sort: true)
        var changed = set
        changed.title = "Updated elsewhere"
        _ = try library.vault.save(changed, replacing: entry)
        await #expect(throws: Vault.LibraryError.changed(entry.id)) { try await library.delete(entry) }
        #expect(library.entries.first?.id == entry.id)
        #expect(library.settings.included.contains(entry.id))
        #expect(library.settings.sorting.contains(entry.id))
        #expect(try library.vault.readSet(named: entry.id) == changed)
    }

    @Test func createEditReopenAndSearch() async throws {
        let library = try await makeLibrary()
        #expect(library.entries.isEmpty)
        let card = Card(id: .random(), front: "come up", back: "arise", example: "An issue came up.")
        var set = CardSet(title: "Phrasal verbs", kind: .vocabulary, cards: [card])
        let first = try await library.save(set, replacing: nil)
        #expect(first.matches("phrasal"))
        #expect(first.matches("ARISE"))
        #expect(first.matches("issue"))
        #expect(!first.matches("unrelated"))
        set.cards[0].front = "turn up"
        let second = try await library.save(set, replacing: first)
        #expect(second.id == first.id)
        #expect(library.entries.count == 1)
        let reopened = try await Library.load(library.vault.root, creating: false, device: DeviceID("phone")!)
        #expect(reopened.entries.map(\.set) == [set])
        #expect(reopened.stats(for: second, at: .now).counts == [.new: 1])
        await #expect(throws: Library.FolderError.notEmpty) {
            try await Library.load(library.vault.root, creating: true, device: library.vault.device)
        }
    }
    @Test(arguments: Grade.allCases)
    func flashcardsPersistThePredictedIntervalAndSkipAsideCards(grade: Grade) async throws {
        let library = try await makeLibrary()
        let first = Card(id: .random(), front: "Question", back: "Answer")
        let second = Card(id: .random(), front: "B", back: "2")
        let set = CardSet(title: "Quiz", kind: .general, cards: [first, second])
        let entry = try await library.save(set, replacing: nil)
        let session = Flashcards(library: library, entry: entry)
        #expect(session.position == 1)
        #expect(session.total == 2)
        try await session.answer(grade)
        #expect(try library.vault.readProgress().isEmpty)
        let time = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded(.down) - 60)
        session.flip(at: time)
        let interval = try #require(session.interval(for: grade, card: first, at: time))
        try await session.answer(grade)
        #expect(session.revealedAt == nil)
        #expect(session.current == second)
        #expect(library.schedules[first.id]?.due == time + interval)
        try await session.answer(nil)
        #expect(session.current == nil)

        let other = try await Library.load(library.vault.root, creating: false, device: DeviceID("phone")!)
        #expect(other.schedules == library.schedules)
        let attempt = try #require(other.vault.readProgress().first?.event.attempt)
        #expect(attempt.prompt == .selfGrade)
        #expect(attempt.ms != nil)
        #expect(attempt.outcome == (grade == .again ? .wrong : .correct))
        #expect(other.stats(for: entry, at: .now).active == 1)
        let next = Flashcards(library: other, entry: entry)
        #expect(next.total == 1)
        #expect(next.current == first)
        try await other.record(.init(at: .now + 1, card: second.id, kind: .restore))
        #expect(other.stats(for: entry, at: .now + 2).active == 2)
        #expect(try other.vault.readProgress().map(\.event.kind) == [.review(grade), .aside, .restore])
        #expect(try library.vault.readSet(named: entry.id) == set)
    }

    @Test func unavailableVaultKeepsTheRevealedCardUntilRetry() async throws {
        let library = try await makeLibrary()
        let card = Card(id: .random(), front: "first", back: "answer")
        let entry = try await library.save(CardSet(title: "Quiz", kind: .general, cards: [card]), replacing: nil)
        let session = Flashcards(library: library, entry: entry)
        let moved = library.vault.root.appendingPathExtension("offline")
        try FileManager.default.moveItem(at: library.vault.root, to: moved)
        session.flip()
        await #expect(throws: Vault.OpenError.missingVaultFile) { try await session.answer(.easy) }
        #expect(session.current == card)
        #expect(session.revealedAt != nil)
        #expect(library.schedules.isEmpty)
        try FileManager.default.moveItem(at: moved, to: library.vault.root)
        try await session.answer(.easy)
        #expect(session.current == nil)
        #expect(try library.vault.readProgress().count == 1)
    }

    @Test func newSetCannotRecreateADisconnectedVault() async throws {
        let library = try await makeLibrary()
        let root = library.vault.root
        try FileManager.default.moveItem(at: root, to: root.appendingPathExtension("offline"))
        let set = CardSet(title: "Quiz", kind: .general, cards: [])
        await #expect(throws: Vault.OpenError.missingVaultFile) { try await library.save(set, replacing: nil) }
        #expect(!FileManager.default.fileExists(atPath: root.path(percentEncoded: false)))
        #expect(library.entries.isEmpty)
    }

    @Test(arguments: [false, true])
    func vocabularyRequiresRecallAfterRecognition(automatic: Bool) async throws {
        let library = try await makeLibrary()
        let cards = try CardImport.delimited("one,1\ntwo,2")
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
        try await library.configure(entry, include: true)
        for card in cards {
            try await library.record(.init(at: .now - 3600, card: card.id, kind: .review(.again)))
        }
        let plan = library.reviewPlan()
        let report = ReviewSummary(plan: plan, entries: library.entries)
        let session = automatic
            ? Practice(library: library, cards: plan.cards, title: "Review", vocabulary: false, mode: .learn, review: report)
            : Practice(library: library, entry: entry, mode: .learn)
        for _ in cards {
            let card = try #require(session.current)
            #expect(session.options.contains(card.front))
            session.check(card.front)
            try await session.advance()
        }
        #expect(try library.vault.readProgress().compactMap(\.event.kind).count == 2)
        #expect(report.correct == 0)
        let missed = try #require(session.current)
        #expect(session.options.isEmpty)
        session.check("")
        try await session.advance()
        let other = try #require(session.current)
        #expect(other != missed)
        session.check(other.front)
        try await session.advance()
        #expect(session.current == missed)
        session.check(missed.front)
        try await session.advance()
        #expect(session.current == nil)
        let events = try library.vault.readProgress()
        #expect(events.compactMap(\.event.kind) == [.review(.again), .review(.again), .review(.again), .review(.good)])
        #expect(library.schedules[missed.id]?.phase == .learning(step: 0))
        #expect(library.schedules[other.id]?.phase == .learning(step: 1))
        if automatic {
            #expect(report.correct == 1)
            #expect(report.missed == [missed])
        }
    }

    @Test func strongerVocabularyAndReturningChecksSkipChoices() async throws {
        let library = try await makeLibrary()
        let cards = try CardImport.delimited("one,1\ntwo,2\nthree,3")
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
        let past = Date.now - 200 * 86400
        try await library.record(.init(at: past, card: cards[0].id, kind: .sort(.familiar)))
        try await library.record(.init(at: past, card: cards[1].id, kind: .aside))
        try await library.record(.init(at: past, card: cards[2].id, kind: .review(.easy)))
        try await library.record(.init(at: past + 10 * 86400, card: cards[2].id, kind: .review(.easy)))
        #expect(library.schedules[cards[2].id]?.level == .mastered)
        let session = Practice(library: library, entry: entry, mode: .learn)
        for card in cards {
            #expect(session.current == card)
            #expect(session.options.isEmpty)
            session.check(card.front)
            try await session.advance()
        }
        #expect(session.current == nil)
        #expect(library.activeCards(in: entry) == [cards[0], cards[2]])
    }

    @Test func missedContextFallsBackToDefinitionThenAddsAHintWithoutExtraGrades() async throws {
        let library = try await makeLibrary()
        let card = Card(id: .random(), front: "ramp up", back: "increase", example: "We ramp up production.")
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: [card]), replacing: nil)
        try await library.configure(entry, include: true)
        let past = Date.now - 365 * 86400
        for day in [0, 10] {
            try await library.record(.init(at: past + Double(day * 86400), card: card.id, kind: .review(.easy)))
        }
        let plan = library.reviewPlan()
        let report = ReviewSummary(plan: plan, entries: library.entries)
        let session = Practice(library: library, cards: plan.cards, title: "Review",
                               vocabulary: false, mode: .learn, review: report)
        #expect(session.context == "We ______ production.")
        for attempt in 1...2 {
            #expect(session.hint == nil)
            session.check("")
            try await session.advance()
            #expect(session.context == nil)
            #expect(session.options.isEmpty)
            #expect(session.round == attempt + 1)
        }
        #expect(session.hint == "r")
        session.check(card.front)
        try await session.advance()
        #expect(session.current == nil)
        #expect(report.missed == [card])
        #expect(report.correct == 0)
        let other = try await Library.load(library.vault.root, creating: false, device: DeviceID("phone")!)
        #expect(other.schedules[card.id]?.phase == .relearning(step: 0))
        let events = try other.vault.readProgress()
        #expect(events.compactMap(\.event.kind) == [.review(.easy), .review(.easy), .review(.again)])
        #expect(events.compactMap { $0.event.attempt?.prompt } == [.cloze, .typing, .typing])
        #expect(events.last?.event.attempt?.hint == true)
    }

    @Test func mixedReviewOnlyIntroducesNewVocabulary() async throws {
        let library = try await makeLibrary()
        let words = try CardImport.delimited("one,1\ntwo,2")
        let fact = Card(id: .random(), front: "Sun", back: "A star")
        for set in [CardSet(title: "Words", kind: .vocabulary, cards: words),
                    CardSet(title: "Facts", kind: .general, cards: [fact])] {
            let entry = try await library.save(set, replacing: nil)
            try await library.configure(entry, include: true)
        }
        try await library.record(.init(at: .now - 20 * 86400, card: words[1].id, kind: .sort(.familiar)))
        let plan = library.reviewPlan()
        let report = ReviewSummary(plan: plan, entries: library.entries)
        let session = Practice(library: library, cards: plan.cards, title: "Review",
                               vocabulary: false, mode: .learn, review: report)
        #expect(Array(session.introductions) == [words[0]])
        session.nextWord()
        for card in plan.cards {
            #expect(session.current == card)
            #expect(session.options.isEmpty == (card == words[1]))
            session.check(card.front)
            try await session.advance()
        }
        #expect(report.correct == 2)
        #expect(session.current == words[0])
        #expect(session.introductions.isEmpty)
        #expect(session.options.isEmpty)
        session.check(words[0].front)
        try await session.advance()
        #expect(report.correct == 3)
        #expect(session.current == nil)
        #expect(try library.vault.readProgress().compactMap(\.event.kind).count == 4)
    }

    @Test func introductionsStopAtFiveAndNeverGradeUnfinishedWords() async throws {
        let library = try await makeLibrary()
        let cards = try CardImport.delimited("one,1\ntwo,2\nthree,3\nfour,4\nfive,5\nsix,6")
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
        let session = Practice(library: library, entry: entry, mode: .learn)
        #expect(session.introductions.elementsEqual(cards.prefix(5)))
        for _ in 0..<5 { session.nextWord() }
        for card in cards.prefix(5) {
            session.check(card.front)
            try await session.advance()
        }
        #expect(Array(session.introductions) == [cards[5]])
        #expect(try library.vault.readProgress().compactMap(\.event.kind).isEmpty)
        session.nextWord()
        session.check(cards[5].front)
        try await session.advance()
        #expect(session.round == 2)
        #expect(session.options.isEmpty)
        #expect(session.introductions.isEmpty)
        #expect(try library.vault.readProgress().compactMap(\.event.kind).isEmpty)
        let write = Practice(library: library, entry: entry, mode: .write)
        #expect(write.introductions.isEmpty)
        #expect(write.options.isEmpty)
    }

    @Test func missedChoiceAndWriteOverrideEachGiveOneGrade() async throws {
        let library = try await makeLibrary()
        let cards = [Card(id: .random(), front: "one", back: "1"), Card(id: .random(), front: "two", back: "2")]
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
        let learn = Practice(library: library, entry: entry, mode: .learn)
        #expect(Array(learn.introductions) == cards)
        for card in cards {
            #expect(learn.introductions.first == card)
            learn.nextWord()
        }
        #expect(try library.vault.readProgress().isEmpty)
        #expect(learn.options.count == 2)
        learn.check("two")
        try await learn.advance()
        learn.check("two")
        try await learn.advance()
        #expect(learn.round == 2)
        learn.check("one")
        try await learn.advance()
        #expect(learn.options.isEmpty)
        learn.check("two")
        try await learn.advance()
        learn.check("one")
        try await learn.advance()
        #expect(learn.current == nil)
        let write = Practice(library: library, entry: entry, mode: .write)
        write.check("wrong")
        try await write.advance(override: true)
        write.check("")
        try await write.advance()
        write.check("two")
        try await write.advance()
        #expect(write.current == nil)
        let events = try library.vault.readProgress()
        #expect(events.compactMap(\.event.kind) == [.review(.again), .review(.good), .review(.good), .review(.again)])
        let attempts = events.compactMap(\.event.attempt)
        #expect(attempts.map(\.prompt) == [.choice, .choice, .choice, .typing, .typing, .typing, .typing, .typing])
        #expect(attempts.first?.confusedWith == cards[1].id)
        #expect(attempts.last?.retry == true)
        #expect(attempts.suffix(3).map(\.outcome) == [.overridden, .blank, .correct])
        #expect(attempts.allSatisfy { $0.ms != nil })
    }

    /// Study picks formats at random, so repeat it enough to see each one.
    @Test(arguments: SetKind.allCases)
    func studyLeadsEachNewCardFromRecognitionToOneGoodGrade(kind: SetKind) async throws {
        var prompts = Set<StudyAttempt.Prompt>()
        for _ in 0..<12 {
            let library = try await makeLibrary()
            let cards = ["one", "two", "three", "four"].enumerated().map { index, term in
                Card(id: .random(), front: term, back: "\(index)", example: "We have \(term) here.")
            }
            let entry = try await library.save(CardSet(title: "Words", kind: kind, cards: cards), replacing: nil)
            let session = Practice(library: library, entry: entry, mode: .study)
            #expect(session.introductions.count == (kind == .vocabulary ? 4 : 0))
            while !session.introductions.isEmpty { session.nextWord() }
            while let card = session.current {
                #expect(session.movesToTyping == (session.round == 1))
                session.check(session.statement?.answer ?? card.front)
                #expect(session.correct)
                try await session.advance()
            }
            let events = try library.vault.readProgress().map(\.event)
            #expect(events.compactMap(\.kind) == Array(repeating: .review(.good), count: 4))
            #expect(events.count == 8)
            prompts.formUnion(events.compactMap(\.attempt?.prompt))
        }
        #expect(prompts == (kind == .vocabulary ? [.choice, .trueFalse, .typing, .cloze] : [.choice, .trueFalse, .typing]))
    }

    @Test func studyDictatesMisspelledWordsWithoutGradingThem() async throws {
        let library = try await makeLibrary()
        let cards = try CardImport.delimited("linger,stay\nother,different")
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
        let write = Practice(library: library, entry: entry, mode: .write)
        write.check("lingre")
        try await write.advance()
        let session = Practice(library: library, cards: [cards[0]], title: "Words", vocabulary: true, mode: .study)
        #expect(session.dictation)
        #expect(session.options.isEmpty)
        session.check("lingar")
        #expect(!session.correct)
        try await session.advance()
        #expect(!session.dictation)
        #expect(session.hint == nil)
        session.check("linger")
        try await session.advance()
        #expect(session.current == nil)
        let events = try library.vault.readProgress().map(\.event)
        #expect(events.map(\.attempt?.mode) == [.write, .spelling, .learn])
        #expect(events.compactMap(\.kind) == [.review(.good), .review(.good)])
        #expect(library.progress.difficulties[cards[0].id] == nil)
    }

    @Test(arguments: [StudyMode.learn, .study])
    func overridingATypedMissGivesGood(mode: StudyMode) async throws {
        let library = try await makeLibrary()
        let cards = try CardImport.delimited("one,1")
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
        let session = Practice(library: library, entry: entry, mode: mode)
        session.nextWord()
        session.check("won")
        #expect(!session.correct)
        try await session.advance(override: true)
        #expect(session.current == nil)
        let event = try #require(library.vault.readProgress().first?.event)
        #expect(event.kind == .review(.good))
        #expect(event.attempt?.outcome == .overridden)
    }

    /// The answer buttons are reused, so a shortcut must never submit an earlier question's option.
    @Test(arguments: [StudyMode.learn, .study])
    func numberKeysAnswerTheVisibleOption(mode: StudyMode) async throws {
        let library = try await makeLibrary()
        let cards = try CardImport.delimited((1...16).map { "term\($0),definition \($0)" }.joined(separator: "\n"))
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
        let session = Practice(library: library, entry: entry, mode: mode)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 1000, height: 800), styleMask: .titled,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PracticeView(session: session, finish: {}))
        defer { window.close() }
        func keyDown(_ key: String, code: UInt16) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, characters: key,
                                          charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
        }
        func press(_ key: String, code: UInt16) async throws {
            let event = try keyDown(key, code: code)
            // The shortcut appears once SwiftUI has drawn the question.
            var handled = window.performKeyEquivalent(with: event)
            for _ in 0..<40 where !handled {
                try await Task.sleep(for: .milliseconds(50))
                handled = window.performKeyEquivalent(with: event)
            }
            try #require(handled, "Key \(key) ignored")
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(100))
        var history: [[String]] = []
        while history.count < 40, session.current != nil {
            while !session.introductions.isEmpty { try await press(" ", code: 49) }
            guard !session.options.isEmpty else {
                session.check(session.current?.front ?? "")
                try await session.advance()
                try await Task.sleep(for: .milliseconds(100))
                continue
            }
            history.append(session.options)
            if session.statement != nil {
                _ = window.performKeyEquivalent(with: try keyDown("3", code: 20))
                #expect(session.response == nil, "Slot 3 answered a true or false question")
            }
            // Prefer the slots that a true or false question removes.
            let index = session.options.count - 1 - history.count % 2
            try await press(String(index + 1), code: [18, 19, 20, 21][index])
            #expect(session.response == session.options[index], "Slot \(index + 1) sent \(session.response ?? "nothing") after \(history.suffix(3))")
            try await press(" ", code: 49)
        }
    }

    @Test func soundCuesArePlayable() throws {
        let wave = StudyAudio.wave([(440, 0), (660, 0.1)])
        let player = try AVAudioPlayer(data: wave)
        #expect(abs(player.duration - 0.55) < 0.01)
    }

    @Test func spellingDiagnosticsKeepPrivateInputOutOfLogs() async throws {
        let library = try await makeLibrary()
        let cards = try CardImport.delimited("linger,stay\nother,different")
        let session = Practice(library: library, cards: cards, title: "Words", vocabulary: true, mode: .write)
        session.check("lingre")
        try await session.advance()
        session.check("private string")
        try await session.advance()
        let events = try library.vault.readProgress()
        #expect(events.compactMap { $0.event.attempt?.outcome } == [.acceptedTypo, .wrong])
        #expect(!String(decoding: try Data(contentsOf: library.vault.ownLog), as: UTF8.self).contains("private string"))
    }

    @Test func searchAndWriteUseAllSavedVocabularyFields() async throws {
        let library = try await makeLibrary()
        let card = Card(id: .random(), front: "put off", back: "delay", example: "We put off the trip.",
                        alternatives: ["postpone"], examples: ["We put off our flight."])
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: [card]), replacing: nil)
        #expect(entry.matches("postpone"))
        #expect(entry.matches("flight"))
        let session = Practice(library: library, entry: entry, mode: .write)
        session.check("postpone")
        try await session.advance()
        #expect(try library.vault.readProgress().first?.event.attempt?.outcome == .correct)
    }

    @Test func staleGoalDraftCannotOverwriteSyncedGoalsAfterRefresh() async throws {
        let mac = try await makeLibrary()
        let phone = try await Library.load(mac.vault.root, creating: false, device: DeviceID("phone")!)
        let original = mac.settings
        var draft = original
        draft.dailyReviewGoal = 10
        var remote = phone.settings
        remote.dailyReviewGoal = 25
        try await phone.update(remote)
        _ = try await mac.refresh()
        #expect(mac.settings == remote)
        await #expect(throws: Vault.SettingsError.changed) { try await mac.update(draft, replacing: original) }
        #expect(try mac.vault.readSettings().dailyReviewGoal == 25)
    }

    @Test func statisticsRefreshAfterRemoteStudyAndPreserveDailyLimits() async throws {
        let mac = try await makeLibrary()
        let card = Card(id: .random(), front: "put off", back: "delay")
        let entry = try await mac.save(CardSet(title: "Words", kind: .vocabulary, cards: [card]), replacing: nil)
        try await mac.configure(entry, include: true)
        let phone = try await Library.load(mac.vault.root, creating: false, device: DeviceID("phone")!)
        let plan = mac.reviewPlan()
        var goals = mac.settings
        goals.dailyReviewGoal = 1
        goals.weeklyDayGoal = 5
        try await mac.update(goals)
        #expect(mac.reviewPlan().cards == plan.cards)
        _ = try await phone.refresh()
        #expect(phone.settings.dailyReviewGoal == 1 && phone.settings.weeklyDayGoal == 5)
        let now = Date.now
        try await phone.record(.init(at: now, card: card.id, kind: .review(.again)))
        try await mac.record(.practice(at: now, id: card.id, attempt: .init(mode: .test, prompt: .choice, outcome: .correct)))
        _ = try await mac.refresh()
        let report = try await mac.statistics(days: 28, now: now + 1)
        #expect(report.daily.last?.reviews == 1)
        #expect(report.daily.last?.practice == 1)
        #expect(report.words(mastered: false) == [card.id])
        #expect(report.history(for: card.id).count == 2)
        #expect(report.recognition.rate == 1)
        #expect(report.progress.schedules[card.id]?.level == mac.schedules[card.id]?.level)
    }

    @Test func explicitFocusSelectionPracticesAWordWithoutAnOutstandingMiss() async throws {
        let library = try await makeLibrary()
        let card = Card(id: .random(), front: "change", back: "alter")
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: [card]), replacing: nil)
        #expect(Practice(library: library, entry: entry, mode: .focus).current == nil)
        let session = Practice(library: library, cards: [card], title: entry.set.title, vocabulary: true, mode: .focus)
        #expect(session.current == card)
        session.check(card.front)
        try await session.advance()
        #expect(session.current == nil)
        #expect(library.schedules.isEmpty)
        #expect(try library.vault.readProgress().first?.event.attempt?.mode == .focus)
    }

    @Test func focusPrioritizesMistakesAndRespectsSetAside() async throws {
        let library = try await makeLibrary()
        let cards = try CardImport.delimited("affect,influence\neffect,result\nother,remaining\nspare,extra")
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
        for id in [0, 0, 1, 2] {
            try await library.record(.init(at: .now, card: cards[id].id, kind: .review(.hard)))
        }
        try await library.record(.init(at: .now, card: cards[2].id, kind: .aside))
        let session = Practice(library: library, entry: entry, mode: .focus)
        #expect(session.current == cards[0])
        session.check("wrong")
        try await session.advance()
        #expect(session.current == cards[1])
        session.check("effect")
        try await session.advance()
        #expect(session.current == cards[0])
        session.check("affect")
        try await session.advance()
        #expect(session.current == nil)
        #expect(library.progress.difficulties[cards[0].id]?.misses == 3)
        #expect(library.progress.difficulties[cards[1].id] == nil)
    }

    @Test func writeDistinguishesAKnownWordFromATypo() async throws {
        let library = try await makeLibrary()
        let cards = try CardImport.delimited("affect,influence\neffect,result")
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
        let session = Practice(library: library, entry: entry, mode: .write)
        session.check(" Effect ")
        #expect(!session.correct)
        try await session.advance()
        let event = try #require(library.vault.readProgress().first?.event)
        #expect(event.attempt?.confusedWith == cards[1].id)
        #expect(event.attempt?.outcome == .wrong)
        #expect(event.kind == .review(.again))
    }

    @Test func aRepeatedConfusionReturnsInLearnAndFocusedPractice() async throws {
        let library = try await makeLibrary()
        let cards = try CardImport.delimited("affect,influence\neffect,result\nother,remaining\nspare,extra")
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
        for _ in 0..<2 {
            let study = Practice(library: library, entry: entry, mode: .learn)
            while !study.introductions.isEmpty { study.nextWord() }
            study.check("effect")
            try await study.advance()
        }
        let other = try await Library.load(library.vault.root, creating: false, device: DeviceID("phone")!)
        let learn = Practice(library: other, entry: entry, mode: .learn)
        while !learn.introductions.isEmpty { learn.nextWord() }
        #expect(Set(learn.options) == ["affect", "effect"])
        let before = other.schedules
        let spelling = Practice(library: other, entry: entry, mode: .spelling)
        spelling.check("affect")
        try await spelling.advance()
        #expect(other.progress.difficulties[cards[0].id]?.confusions[cards[1].id] == 2)
        let mode = try #require(StudyMode(rawValue: "Focus practice"))
        let focused = Practice(library: other, entry: entry, mode: mode)
        #expect(focused.current == cards[0])
        #expect(Set(focused.options) == ["affect", "effect"])
        focused.check("affect")
        try await focused.advance()
        #expect(focused.current == cards[0])
        #expect(focused.options.isEmpty)
        focused.check("affect")
        try await focused.advance()
        #expect(focused.current == nil)
        #expect(other.schedules == before)
        #expect(try other.vault.readProgress().compactMap(\.event.kind) == [.review(.again), .review(.again)])
        #expect(Practice(library: other, entry: entry, mode: mode).current == nil)
    }

    @Test func spellingRequiresTheSpokenTermWithoutChangingReview() async throws {
        let library = try await makeLibrary()
        let set = try SetFile.decode(Data(#"{"format":"flashcards/1","title":"Words","kind":"vocabulary","cards":[{"front":"linger","back":"remain","alternatives":["stay"]}]}"#.utf8)).set
        let entry = try await library.save(set, replacing: nil)
        let mode = try #require(StudyMode(rawValue: "Spelling"))
        let drill = Practice(library: library, entry: entry, mode: mode)
        for input in ["stay", "lingre", "LINGER"] {
            drill.check(input)
            #expect(drill.correct == (input == "LINGER"))
            try await drill.advance()
        }
        #expect(drill.current == nil)
        #expect(library.schedules.isEmpty)
        let log = try library.vault.readProgress()
        #expect(log.compactMap { $0.event.attempt?.mode.rawValue } == ["spelling", "spelling", "spelling"])
        #expect(log.compactMap { $0.event.attempt?.outcome } == [.wrong, .typo, .correct])
    }

    @Test func submittedTestDoesNotScheduleOrStoreText() async throws {
        let library = try await makeLibrary()
        let cards = try CardImport.delimited("linger,stay")
        let bank = QuestionBank(cards: cards)
        let questions = bank.test(cards: cards, vocabulary: true)
        try await library.submitTest(bank, questions: questions, answers: [cards[0].id: "lingre"])
        let events = try library.vault.readProgress()
        #expect(events.compactMap { $0.event.attempt?.outcome } == [.typo])
        #expect(events.first?.event.attempt?.mode == .test)
        #expect(library.schedules.isEmpty)
    }

    @Test func matchingPenalizesMissesAndKeepsBestAcrossDevices() async throws {
        let library = try await makeLibrary()
        let cards = [Card(id: .random(), front: "one", back: "1"), Card(id: .random(), front: "two", back: "2")]
        let game = MatchRound(cards: cards)
        let first = game.tiles[0]
        let other = try #require(game.tiles.first { $0.card.id != first.card.id && $0.front != first.front })
        game.pick(first)
        game.pick(other)
        #expect(game.penalty == 1)
        game.pick(other)
        for tile in game.tiles.sorted(by: { $0.card.id < $1.card.id }) { game.pick(tile) }
        let ms = try #require(game.result)
        #expect(ms >= 1000)
        try await game.save(to: library, set: "a")
        let attempts = try library.vault.readProgress().compactMap(\.event.attempt)
        #expect(attempts.map(\.outcome) == [.wrong, .correct, .correct])
        #expect(attempts.first?.confusedWith == other.card.id)
        let phone = try await Library.load(library.vault.root, creating: false, device: DeviceID("phone")!)
        try await phone.record(.match(at: .now, set: "a", ms: ms + 1000))
        #expect(phone.bestTimes["a"] == ms)
        #expect(phone.schedules.isEmpty)
    }

    @Test func reviewRespectsMembershipAndChecksReturningCardsOnce() async throws {
        let library = try await makeLibrary()
        let cards = [Card(id: .random(), front: "one", back: "1"), Card(id: .random(), front: "two", back: "2")]
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
        #expect(library.reviewPlan().cards.isEmpty)
        var settings = library.settings
        settings.include(entry.id, true)
        settings.target = 95
        try await library.update(settings)
        for card in cards {
            try await library.record(.init(at: .now - 200 * 86400, card: card.id, kind: .aside))
        }
        #expect(library.reviewPlan().cards.count == 2)
        let session = Flashcards(library: library, entry: entry)
        for grade in [Grade.hard, .good, .easy] {
            #expect(session.interval(for: grade, card: cards[0], at: .now) == nil)
        }
        session.flip()
        try await session.answer(.good)
        session.flip()
        try await session.answer(.again)
        let phone = try await Library.load(library.vault.root, creating: false, device: DeviceID("phone")!)
        #expect(phone.settings == settings)
        #expect(phone.mark(for: cards[0].id, at: .now)?.returnsAt == nil)
        #expect(phone.activeCards(in: entry) == [cards[1]])
        #expect(phone.schedules[cards[1].id]?.level == .learning)
        #expect(phone.reviewPlan().cards.isEmpty)
    }

    @Test func passingASixMonthCheckRemovesTheCardFromLearn() async throws {
        let library = try await makeLibrary()
        let cards = [Card(id: .random(), front: "one", back: "1"), Card(id: .random(), front: "two", back: "2")]
        let entry = try await library.save(CardSet(title: "Words", kind: .general, cards: cards), replacing: nil)
        try await library.record(.init(at: .now - 200 * 86400, card: cards[0].id, kind: .aside))
        let session = Practice(library: library, entry: entry, mode: .learn)
        for card in cards {
            session.check(card.front)
            try await session.advance()
            #expect(session.options.isEmpty)
        }
        #expect(session.current == nil)
        #expect(library.activeCards(in: entry) == [cards[1]])
    }

    @Test func sortCanUndoAndResumeOnAnotherDevice() async throws {
        let library = try await makeLibrary()
        let cards = try CardImport.delimited("a,one\nb,two\nc,three")
        let entry = try await library.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
        try await library.configure(entry, include: true, sort: true)
        let session = SortSession(library: library, entry: entry)
        try await session.step(.aside)
        session.undo()
        #expect(session.current == cards[0])
        try await session.step(.sort(.new))
        #expect(try library.vault.readProgress().isEmpty)
        try await session.step(.sort(.familiar))
        #expect(try library.vault.readProgress().count == 1)
        try await session.step(nil)
        let other = try await Library.load(library.vault.root, creating: false, device: DeviceID("phone")!)
        let resumed = SortSession(library: other, entry: entry)
        #expect(other.settings.sorting.contains(entry.id))
        #expect(resumed.current == cards[2])
        try await resumed.step(.aside)
        #expect(resumed.current == nil)
        #expect(other.settings.sorting.isEmpty)
        #expect(other.stats(for: entry, at: .now).counts == [.new: 1, .familiar: 1])
        #expect(try other.vault.readProgress().count == 3)
    }

    @Test(arguments: ["sets", "progress"])
    func missingSyncedFolderPreservesLoadedStateUntilItReturns(folder: String) async throws {
        let library = try await makeLibrary()
        let card = Card(id: .random(), front: "Q", back: "A")
        let entry = try await library.save(CardSet(title: "Words", kind: .general, cards: [card]), replacing: nil)
        try await library.record(.init(at: .now, card: card.id, kind: .aside))
        _ = try await library.refresh()
        let location = library.vault.root.appending(path: folder)
        let offline = location.appendingPathExtension("offline")
        try FileManager.default.moveItem(at: location, to: offline)
        await #expect(throws: (any Error).self) { try await library.refresh() }
        #expect(library.entries.first?.id == entry.id)
        #expect(library.activeCards(in: entry).isEmpty)
        try FileManager.default.moveItem(at: offline, to: location)
        let other = try Vault(opening: library.vault.root, device: DeviceID("phone")!)
        try other.append(.init(at: .now + 5, card: card.id, kind: .restore))
        _ = try await library.refresh()
        #expect(library.activeCards(in: entry) == [card])
    }

    @Test func interruptedSyncCannotReplaceAnExistingDeviceLogWithANewOne() async throws {
        let library = try await makeLibrary()
        let card = Card(id: .random(), front: "Question", back: "Answer")
        let log = library.vault.ownLog
        let first = ProgressEvent(at: .now, card: card.id, kind: .review(.good))
        let second = ProgressEvent(at: .now + 5, card: card.id, kind: .review(.hard))
        try await library.record(first)
        let offline = log.appendingPathExtension("offline")
        try FileManager.default.moveItem(at: log, to: offline)
        await #expect(throws: CocoaError.self) { try await library.record(second) }
        #expect(!FileManager.default.fileExists(atPath: log.path))
        try FileManager.default.moveItem(at: offline, to: log)
        try await library.record(second)
        _ = try await library.refresh()
        try FileManager.default.moveItem(at: log, to: offline)
        await #expect(throws: CocoaError.self) { try await library.refresh() }
        #expect(library.schedules[card.id] != nil)
        try FileManager.default.moveItem(at: offline, to: log)
        _ = try await library.refresh()
        #expect(try library.vault.readProgress().map(\.event.kind) == [first.kind, second.kind])
    }

    @Test func offlineReplicasConvergeAfterLateDeliveryWithoutDuplicatingGrades() async throws {
        let mac = try await makeLibrary()
        let card = Card(id: .random(), front: "Q", back: "A")
        let entry = try await mac.save(CardSet(title: "Words", kind: .general, cards: [card]), replacing: nil)
        try await mac.configure(entry, include: true)
        let copy = mac.vault.root.appendingPathExtension("phone")
        try FileManager.default.copyItem(at: mac.vault.root, to: copy)
        let phone = try await Library.load(copy, creating: false, device: DeviceID("phone")!)
        let start = Date(timeIntervalSince1970: 1750000000)
        try await mac.record(.init(at: start + 300, card: card.id, kind: .review(.good)))
        try await phone.record(.init(at: start, card: card.id, kind: .review(.again)))
        try await phone.record(.init(at: start + 300, card: card.id, kind: .review(.hard)))
        #expect(mac.schedules != phone.schedules)
        for (from, to) in [(mac, phone), (phone, mac)] {
            let log = from.vault.ownLog
            try FileManager.default.copyItem(at: log, to: to.vault.progressFolder.appending(path: log.lastPathComponent))
            _ = try await to.refresh()
            _ = try await to.refresh()
            #expect(try to.vault.readProgress().map(\.event.kind) == [.review(.again), .review(.good), .review(.hard)])
        }
        #expect(mac.schedules == phone.schedules)
        #expect(mac.reviewPlan(at: start + 86400).cards == phone.reviewPlan(at: start + 86400).cards)
    }

    @Test func refreshReplaysExternalChangesAndDetectsFileRemoval() async throws {
        let library = try await makeLibrary()
        let other = try Vault(opening: library.vault.root, device: DeviceID("phone")!)
        let card = Card(id: .random(), front: "Q", back: "A")
        let entry = try other.save(CardSet(title: "Words", kind: .general, cards: [card]), replacing: nil)
        var settings = ReviewSettings()
        settings.include(entry.id, true)
        try other.saveSettings(settings, replacing: ReviewSettings())
        #expect(try await library.refresh())
        #expect(library.reviewPlan().cards == [card])
        try other.append(.init(at: .now, card: card.id, kind: .aside))
        let changedSets = try await library.refresh()
        #expect(!changedSets)
        #expect(library.reviewPlan().cards.isEmpty)
        try FileManager.default.moveItem(at: other.setFile(named: entry.id), to: other.root.appending(path: "moved.json"))
        #expect(try await library.refresh())
        #expect(library.entries.isEmpty)
    }
}
