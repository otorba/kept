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
}
