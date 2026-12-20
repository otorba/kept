import Foundation
import KeptCore
import MCP
import NaturalLanguage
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

    @Test func onlyExplicitVaultMutationsMayWrite() async throws {
        try await testVault { _, client in
            let tools = try await client.listTools().tools
            let reads: Set<String> = ["list_sets", "search_cards", "get_learning_summary", "get_weak_words",
                "get_mastered_words", "get_card_history", "get_review_forecast", "get_study_activity",
                "get_retention_stats", "get_practice_diagnostics", "find_similar_cards",
                "generate_exercises", "get_weekly_report"]
            #expect(Set(tools.map(\.name)) == reads.union(["create_set", "add_cards", "update_card", "set_review_membership"]))
            #expect(Set(tools.filter { $0.annotations.readOnlyHint == true }.map(\.name)) == reads)
        }
    }

    @Test func reviewMembershipIsExplicitAndPreservesOtherSettings() async throws {
        try await testVault { vault, client in
            var settings = ReviewSettings()
            settings.weeklyDayGoal = 4
            settings.include("another", true)
            try vault.saveSettings(settings, replacing: ReviewSettings())
            var args: Arguments = ["title":"Office", "kind":"vocabulary", "cards":.array([word])]
            args["include_in_review"] = "yes"
            #expect(try await client.callTool(name: "create_set", arguments: args).isError)
            #expect(try vault.setNames().isEmpty)
            args["include_in_review"] = true
            let created = try await client.callTool(name: "create_set", arguments: args)
            #expect(!created.isError)
            let id = try #require(created.structuredContent?.objectValue?["set_id"]?.stringValue)
            var included = settings
            included.include(id, true)
            #expect(try vault.readSettings() == included)
            let list = try await client.report("list_sets")
            #expect(list["sets"]?.arrayValue?.first?.objectValue?["include_in_review"] == true)
            #expect(try await client.report("get_learning_summary")["ready_now"] == 1)
            for _ in 0..<2 {
                _ = try await client.report("set_review_membership", ["set_id":.string(id), "include_in_review":false])
            }
            #expect(try vault.readSettings() == settings)
            #expect(try await client.callTool(name: "set_review_membership", arguments: ["set_id":"missing", "include_in_review":true]).isError)
            #expect(try vault.readSettings() == settings)
        }
    }

    @Test func cardEditsPreserveIdentityAndRejectStaleOrInvalidPatches() async throws {
        try await testVault { vault, client in
            let cards = try CardImport.delimited("linger,stay\nbrief,short")
            let entry = try vault.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
            try vault.append(.init(at: .now, card: cards[0].id, kind: .review(.good)))
            let log = try Data(contentsOf: vault.ownLog)
            let found = try await client.report("search_cards", ["query":"linger"])
            let match = try #require(found["matches"]?.arrayValue?.first?.objectValue)
            var patch: Arguments = ["set_id":.string(entry.id), "card_id":.string(cards[0].id.rawValue),
                                    "revision":try #require(match["revision"]),
                                    "changes":["back":"stay longer", "example":"We linger.", "alternatives":["remain"]]]
            let result = try await client.report("update_card", patch)
            #expect(result["revision"] != patch["revision"])
            let saved = try vault.readSet(named: entry.id)
            #expect(saved.cards[0] == Card(id: cards[0].id, front: "linger", back: "stay longer", example: "We linger.", alternatives: ["remain"]))
            #expect(saved.cards[1] == cards[1])
            patch["changes"] = ["back":"stale"]
            #expect(try await client.callTool(name: "update_card", arguments: patch).isError)
            patch["revision"] = result["revision"]
            for bad: Value in [["front":" BRIEF "], ["id":"new"], ["back":" "], ["examples":false], [:]] {
                patch["changes"] = bad
                #expect(try await client.callTool(name: "update_card", arguments: patch).isError)
            }
            #expect(try vault.readSet(named: entry.id) == saved)
            #expect(try Data(contentsOf: vault.ownLog) == log)
        }
    }

    @Test func similarityFindsSavedMeaningsAndVariantsWithoutWriting() async throws {
        try await testVault { vault, client in
            let words = [
                Card(id: .random(), front: "delay", back: "to postpone", alternatives: ["put off"]),
                Card(id: .random(), front: "car", back: "motor vehicle")
            ]
            let entry = try vault.save(CardSet(title: "Words", kind: .vocabulary, cards: words), replacing: nil)
            _ = try vault.save(CardSet(title: "Trivia", kind: .general, cards: [
                Card(id: .random(), front: "put off", back: "other")
            ]), replacing: nil)
            let file = vault.setFile(named: entry.id)
            let original = try Data(contentsOf: file)
            let response = try await client.callTool(name: "find_similar_cards", arguments: ["front":" PUT  OFF "])
            #expect(!response.isError)
            let match = try #require(response.structuredContent?.objectValue?["matches"]?.arrayValue?.first?.objectValue)
            #expect(match["front"] == "delay" && match["reason"] == "accepted_answer")
            let meaning = try await client.report("find_similar_cards", ["front":"defer", "back":"to postpone"])
            #expect(meaning["matches"]?.arrayValue?.first?.objectValue?["reason"] == "same_definition")
            let aliases = try await client.report("find_similar_cards", ["front":"voiture", "related_terms":["car"]])
            #expect(aliases["matches"]?.arrayValue?.first?.objectValue?["reason"] == "related_term")
            if NLEmbedding.sentenceEmbedding(for: .english) != nil {
                let semantic = try await client.report("find_similar_cards", ["front":"automobile"])
                let nearest = try #require(semantic["matches"]?.arrayValue?.first?.objectValue)
                #expect(nearest["front"] == "car" && nearest["reason"] == "similar_term")
            }
            #expect(try await client.callTool(name: "find_similar_cards", arguments: ["front":" "]).isError)
            #expect(try Data(contentsOf: file) == original)
        }
    }

    @Test func savesVariantsAndRequiresConsentForCrossSetRepeats() async throws {
        try await testVault { vault, client in
            let rich: Value = ["front": "delay", "back": "do later", "alternatives": ["put off"],
                               "example": "Please delay it.", "examples": ["We delay the trip."]]
            var args: [String: Value] = ["title":"Office", "kind":"vocabulary", "cards":.array([rich])]
            let result = try await client.callTool(name: "create_set", arguments: args)
            try #require(!result.isError)
            let found = try await client.report("search_cards", ["query":"put off"])
            let match = try #require(found["matches"]?.arrayValue?.first?.objectValue)
            #expect(match["examples"] == ["We delay the trip."])
            #expect(match["alternatives"] == ["put off"])
            let example = try await client.report("search_cards", ["query":"THE   TRIP"])
            #expect(example["matches"] == found["matches"])
            args["title"] = "Travel"
            #expect(try await client.callTool(name: "create_set", arguments: args).isError)
            #expect(try vault.setNames().count == 1)
            args["allow_repeated_terms"] = true
            #expect(try await !client.callTool(name: "create_set", arguments: args).isError)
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
            let found = try #require(matches.structuredContent?.objectValue?["matches"]?.arrayValue)
            #expect(found.count == 1)
            #expect(found.first?.objectValue?["card_id"] == .string(first.id.rawValue))
            #expect(found.first?.objectValue?["example"] == "We linger after lunch.")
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
    @Test func exercisesUseUnresolvedVocabularyAndNeverGrade() async throws {
        try await testVault { vault, client in
            var cards = try CardImport.delimited("linger,stay\nbrief,short\nquiet,silent\nmiss,fail to hit\navoid,evade\npast,gone")
            cards[0].example = "Please linger with us."
            _ = try vault.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
            let now = Date.now - 1
            let bank = QuestionBank(cards: cards)
            let mix = bank.attempt(for: cards[1], response: "quiet", vocabulary: true, correct: false, mode: .test, prompt: .typing)
            try vault.append([
                .init(at: now - 14 * 86400, card: cards[5].id, kind: .review(.hard)),
                .init(at: now, card: cards[0].id, kind: .review(.again)),
                .practice(at: now, id: cards[1].id, attempt: mix),
                .practice(at: now, id: cards[2].id, attempt: .init(mode: .write, prompt: .typing, outcome: .acceptedTypo)),
                .init(at: now, card: cards[3].id, kind: .review(.hard)),
                .init(at: now, card: cards[3].id, kind: .review(.good)),
                .init(at: now, card: cards[4].id, kind: .review(.again)),
                .init(at: now, card: cards[4].id, kind: .aside)
            ])
            let log = try Data(contentsOf: vault.ownLog)
            let result = try await client.report("generate_exercises", ["days":7])
            let rows = try #require(result["exercises"]?.arrayValue).compactMap(\.objectValue)
            #expect(rows.count == 3)
            #expect(rows.first { $0["answer"] == "linger" }?["prompt"] == "Please ______ with us.")
            #expect(rows.first { $0["answer"] == "quiet" }?["kind"] == "spelling")
            let pair = try #require(rows.first { $0["answer"] == "brief" })
            #expect(Set(pair["choices"]?.arrayValue?.compactMap(\.stringValue) ?? []) == ["brief","quiet"])
            #expect(try await client.report("generate_exercises", ["limit":1])["exercises"]?.arrayValue?.count == 1)
            #expect(try Data(contentsOf: vault.ownLog) == log)
        }
    }

    @Test func weeklyReportUsesSevenStudyDaysAndGroundedAdvice() async throws {
        try await testVault { vault, client in
            let empty = try await client.report("get_weekly_report")
            #expect(empty["retention"]?.objectValue?["current"]?.objectValue?["rate"] == .null)
            #expect(empty["exercises"]?.arrayValue?.isEmpty == true)
            let cards = try CardImport.delimited("linger,stay")
            _ = try vault.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
            var goals = ReviewSettings()
            goals.weeklyDayGoal = 4
            try vault.saveSettings(goals, replacing: ReviewSettings())
            let now = Date.now - 2
            let phone = try Vault(opening: vault.root, device: DeviceID("phone")!)
            try phone.append(.init(at: now - 8 * 86400, card: cards[0].id, kind: .review(.good)))
            try vault.append(.card(at: now, id: cards[0].id, kind: .review(.again),
                                   attempt: .init(mode: .review, prompt: .typing, outcome: .wrong)))
            let report = try await client.report("get_weekly_report")
            #expect(report["activity"]?.objectValue?["days"]?.arrayValue?.count == 7)
            #expect(report["activity"]?.objectValue?["reviews"] == 1)
            #expect(report["retention"]?.objectValue?["current"]?.objectValue?["rate"]?.numberValue == 0)
            #expect(report["production"]?.objectValue?["attempts"] == 1)
            #expect(report["goals"]?.objectValue?["weekly_active_days"] == 4)
            #expect(report["recommendation"]?.stringValue?.contains("linger") == true)
            #expect(report["exercises"]?.arrayValue?.first?.objectValue?["kind"] == "recall")
        }
    }

    @Test func reportsUseRealSchedulesAndDoNotWrite() async throws {
        try await testVault { vault, client in
            let cards = try CardImport.delimited("linger,stay\nbrief,short\nunused,aside\nfuture,new")
            let entry = try vault.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
            var settings = ReviewSettings()
            settings.include(entry.id, true)
            try vault.saveSettings(settings, replacing: ReviewSettings())
            let now = Date.now
            let today = StudyProgress(events: [], scheduler: settings.scheduler)
                .plan(entries: [], settings: settings, at: now).days[0]
            let recent = max(today, now - 90)
            let phone = try Vault(opening: vault.root, device: DeviceID("phone")!)
            try phone.append(.init(at: now - 86400 * 12, card: cards[1].id, kind: .review(.easy)))
            try vault.append([
                .init(at: now - 86400 * 3, card: cards[0].id, kind: .review(.good)),
                .init(at: now - 86400 * 2, card: cards[1].id, kind: .review(.easy)),
                .init(at: recent, card: cards[0].id, kind: .review(.again)),
                .init(at: recent, card: cards[0].id, kind: .review(.good)),
                .init(at: recent, card: cards[2].id, kind: .review(.again)),
                .init(at: recent, card: cards[2].id, kind: .aside),
                .init(at: now + 3600, card: cards[3].id, kind: .review(.again))
            ])
            let files = [vault.ownLog, phone.ownLog, vault.vaultFile, vault.setFile(named: entry.id)]
            let before = try files.map { try Data(contentsOf: $0) }
            let summary = try await client.report("get_learning_summary")
            #expect(summary["active_cards"] == 3)
            #expect(summary["vocabulary_terms"] == 3)
            #expect(summary["levels"]?.objectValue?["mastered"] == 1)
            let weak = try await client.report("get_weak_words")
            #expect(weak["words"]?.arrayValue?.count == 1)
            #expect(weak["words"]?.arrayValue?.first?.objectValue?["front"] == "linger")
            let mastered = try await client.report("get_mastered_words")
            #expect(mastered["words"]?.arrayValue?.first?.objectValue?["front"] == "brief")
            let history = try await client.report("get_card_history", ["card_id": .string(cards[1].id.rawValue), "limit": 1])
            #expect(history["events"]?.arrayValue?.count == 1)
            #expect(history["events"]?.arrayValue?.first?.objectValue?["level"] == "mastered")
            #expect(history["more"] == true)
            let retention = try await client.report("get_retention_stats", ["days": 7])
            #expect(retention["current"]?.objectValue?["eligible"] == 2)
            #expect(retention["current"]?.objectValue?["remembered"] == 1)
            #expect(retention["previous"]?.objectValue?["rate"] == .null)
            let activity = try await client.report("get_study_activity", ["days": 7])
            #expect(activity["reviews"] == 5)
            #expect(activity["days"]?.arrayValue?.count == 7)
            let forecast = try await client.report("get_review_forecast")
            #expect(forecast["days"]?.arrayValue?.count == 7)
            #expect(forecast["days"]?.arrayValue?.first?.objectValue?["count"] == 1)
            #expect(try files.map { try Data(contentsOf: $0) } == before)
        }
    }

    @Test func separatesRecognitionRecallRetriesAndLegacyGrades() async throws {
        try await testVault { vault, client in
            let cards = try CardImport.delimited("linger,stay\nbrief,short")
            _ = try vault.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
            let id = cards[0].id
            try vault.append([
                .practice(at: .now, id: id, attempt: .init(mode: .learn, prompt: .choice, outcome: .correct, ms: 500)),
                .card(at: .now, id: id, kind: .review(.again), attempt: .init(mode: .learn, prompt: .typing,
                    outcome: .wrong, ms: 1800, confusedWith: cards[1].id)),
                .practice(at: .now, id: id, attempt: .init(mode: .learn, prompt: .typing, outcome: .correct, retry: true)),
                .practice(at: .now, id: id, attempt: .init(mode: .test, prompt: .typing, outcome: .typo)),
                .practice(at: .now, id: id, attempt: .init(mode: .spelling, prompt: .typing, outcome: .correct)),
                .init(at: .now, card: id, kind: .review(.good))
            ])
            let stats = try await client.report("get_practice_diagnostics")
            #expect(stats["recognition"]?.objectValue?["correct"] == 1)
            #expect(stats["modes"]?.objectValue?["spelling"]?.objectValue?["correct"] == 1)
            #expect(stats["production"]?.objectValue?["attempts"] == 2)
            #expect(stats["production"]?.objectValue?["mean_ms"] == 1800)
            #expect(stats["recall_gaps"]?.arrayValue?.first?.objectValue?["front"] == "linger")
            #expect(stats["retries"] == 1)
            #expect(stats["legacy_reviews"] == 1)
            #expect(stats["confusions"]?.arrayValue?.first?.objectValue?["answered"] == "brief")
            #expect(stats["spelling"]?.arrayValue?.first?.objectValue?["front"] == "linger")
            #expect(stats["modes"]?.objectValue?["test"]?.objectValue?["attempts"] == 1)
        }
    }

    @Test func retentionRespectsFourAMAcrossDaylightSaving() async throws {
        try await testVault { vault, _ in
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: "Europe/Warsaw"))
            let cards = try CardImport.delimited("linger,stay")
            _ = try vault.save(CardSet(title: "Words", kind: .vocabulary, cards: cards), replacing: nil)
            let id = cards[0].id
            // 04:00 local moves from 03:00 UTC on Saturday to 02:00 UTC on Sunday.
            let times = try ["2026-03-27T09:00:00Z", "2026-03-29T01:59:59Z", "2026-03-29T02:00:00Z",
                             "2026-03-29T02:01:00Z"].map { try Date($0, strategy: .iso8601) }
            try vault.append(zip(times, [Grade.good, .hard, .again, .good]).map {
                .init(at: $0.0, card: id, kind: .review($0.1))
            })
            let stats = try Analytics(vault: vault, arguments: ["days": 1], now: times[3], calendar: calendar)
            #expect(stats.retention()["previous"]?.objectValue?["rate"]?.numberValue == 1)
            #expect(stats.retention()["current"]?.objectValue?["rate"]?.numberValue == 0)
            #expect(stats.activity()["reviews"] == 2)
        }
    }

    @Test func analyticsValidateBoundsAndRefuseLinkedLogs() async throws {
        try await testVault { vault, client in
            for value: Value in [0, -1, 366, "seven", true] {
                #expect(try await client.callTool(name: "get_study_activity", arguments: ["days": value]).isError)
            }
            #expect(try await client.callTool(name: "get_weak_words", arguments: ["limit": 51]).isError)
            #expect(try await client.callTool(name: "get_card_history", arguments: ["card_id":"missing"]).isError)
            let empty = try await client.report("get_retention_stats")
            #expect(empty["current"]?.objectValue?["rate"] == .null)
            try FileManager.default.createSymbolicLink(at: vault.ownLog, withDestinationURL: vault.vaultFile)
            #expect(try await client.callTool(name: "get_learning_summary").isError)
        }
    }
}

private extension Client {
    func report(_ name: String, _ arguments: [String: Value] = [:]) async throws -> [String: Value] {
        let response = try await callTool(name: name, arguments: arguments)
        return try #require(response.structuredContent?.objectValue)
    }
}
