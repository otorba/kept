import Foundation
import KeptCore
import MCP
import Testing
@testable import KeptMCP

struct ToolsTests {
    private func testVault(_ body: (Vault, Client) async throws -> Void) async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let vault = try Vault(creating: root, device: DeviceID("test")!)
        defer { try? FileManager.default.removeItem(at: root) }
        let server = await keptServer { root }
        let (input, output) = InMemoryTransport.makePair()
        try await server.start(transport: output)
        let client = Client(name: "test", version: "1", configuration: .handshake)
        try await client.connect(transport: input)
        try await body(vault, client)
        await client.disconnect()
        await server.stop()
    }

    private let word: Value = ["front":"Linger", "back":"Stay longer", "example":"We linger after lunch."]

    @Test func toolsAreRestrictedToSetOperations() async throws {
        try await testVault { _, client in
            let tools = try await client.listTools().tools
            #expect(Set(tools.map(\.name)) == ["list_sets", "search_cards", "create_set", "add_cards"])
            #expect(Set(tools.filter { $0.annotations.readOnlyHint == true }.map(\.name)) == ["list_sets","search_cards"])
        }
    }

    @Test func createsSearchesAndAppendsWithoutLosingProgress() async throws {
        try await testVault { vault, client in
            let input: [String: Value] = ["title":"English", "kind":"vocabulary", "cards":.array([word, word])]
            let result = try await client.callTool(name: "create_set", arguments: input)
            #expect(!result.isError)
            #expect(try await client.callTool(name: "create_set", arguments: input).isError)
            let original = try #require(vault.readSets().first)
            #expect(original.set.cards.count == 1)
            let first = try #require(original.set.cards.first)
            #expect(first.example == "We linger after lunch.")
            try vault.append(ProgressEvent(at: .now, card: first.id, kind: .review(.good)))
            let log = try Data(contentsOf: vault.ownLog)
            let header = try Data(contentsOf: vault.vaultFile)
            let add: [String: Value] = ["set_id":.string(original.id),
                "cards":[["front":" linger ", "back":"Other"], ["front":"brief", "back":"short"]]]
            for _ in 0..<2 {
                let added = try await client.callTool(name: "add_cards", arguments: add)
                #expect(!added.isError)
            }
            let saved = try vault.readSet(named: original.id)
            #expect(saved.cards.first == first)
            #expect(saved.cards.map(\.front) == ["Linger", "brief"])
            #expect(try Data(contentsOf: vault.ownLog) == log)
            #expect(try Data(contentsOf: vault.vaultFile) == header)
            let list = try await client.callTool(name: "list_sets")
            #expect(list.structuredContent?.objectValue?["sets"]?.arrayValue?.first?.objectValue?["set_id"] == .string(original.id))
            let matches = try await client.callTool(name: "search_cards", arguments: ["query":"LING"])
            #expect(matches.structuredContent?.objectValue?["matches"]?.arrayValue?.count == 1)
        }
    }

    @Test func refusesBackupsAndLinkedSets() async throws {
        try await testVault { vault, client in
            let set = try vault.save(CardSet(title: "Words", kind: .vocabulary, cards: []), replacing: nil)
            try vault.backUp(at: .now)
            let backup = try #require(Vault.backups(in: vault.root).first)
            #expect(throws: KeptError.self) { try openVault(backup.url) }
            let link = vault.setFile(named: "alias")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: vault.setFile(named: set.id))
            let result = try await client.callTool(name: "list_sets")
            #expect(result.isError)
            try FileManager.default.removeItem(at: link)
            let target = vault.root.appending(path: "other")
            try FileManager.default.moveItem(at: vault.setsFolder, to: target)
            try FileManager.default.createSymbolicLink(at: vault.setsFolder, withDestinationURL: target)
            #expect(throws: KeptError.self) { try openVault(vault.root) }
        }
    }

    @Test func filePathsAreNotToolArguments() async throws {
        try await testVault { vault, client in
            let result = try await client.callTool(name: "create_set", arguments: [
                "vault":"/tmp", "title":"Example", "kind":"general", "cards":.array([word])])
            #expect(result.isError)
            #expect(try vault.setNames().isEmpty)
        }
    }

    @Test func rejectsInvalidBatchesAndUnknownDestinations() async throws {
        try await testVault { vault, client in
            for card: Value in [["front":" ", "back":"word"], ["front":"a", "back":""],
                                ["id":"abcd", "front":"a", "back":"b"]] {
                let bad = try await client.callTool(name: "create_set", arguments: [
                    "title":"Test", "kind":"general", "cards":.array([word, card])])
                #expect(bad.isError)
            }
            let missing = try await client.callTool(name: "add_cards", arguments: [
                "set_id":"../vault", "cards":.array([word])])
            #expect(missing.isError)
            #expect(try vault.setNames().isEmpty)
        }
    }
}
