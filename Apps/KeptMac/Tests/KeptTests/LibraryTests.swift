import Foundation
import KeptCore
import Testing
@testable import Kept

@Suite @MainActor struct LibraryTests {
    private func makeLibrary() async throws -> Library {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return try await Library.load(folder, creating: true, device: DeviceID("mac")!)
    }

    @Test func deviceIDSurvivesRelaunch() throws {
        let suite = "app.kept.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = DeviceID.local(in: defaults)
        let reopened = try #require(UserDefaults(suiteName: suite))
        #expect(DeviceID.local(in: reopened) == first)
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
        let interval = session.interval(for: grade, card: first, at: time)
        try await session.answer(grade)
        #expect(session.revealedAt == nil)
        #expect(session.current == second)
        #expect(library.schedules[first.id]?.due == time + interval)
        try await session.answer(nil)
        #expect(session.current == nil)

        let other = try await Library.load(library.vault.root, creating: false, device: DeviceID("phone")!)
        #expect(other.schedules == library.schedules)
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
}
