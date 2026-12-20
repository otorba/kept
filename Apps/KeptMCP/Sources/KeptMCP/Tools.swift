import Foundation
import KeptCore
import MCP

struct KeptError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func openVault(_ folder: URL) throws -> Vault {
    let root = folder.resolvingSymlinksInPath()
    guard try root.appending(path: "vault.json").resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
        throw KeptError("Choose a vault with a local vault.json file.")
    }
    let vault = try Vault(opening: root, device: DeviceID("kept-mcp")!)
    guard !vault.isBackup else { throw KeptError("Choose the original vault instead of a backup.") }
    if FileManager.default.fileExists(atPath: vault.setsFolder.path) {
        guard try vault.setsFolder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw KeptError("Kept needs a local sets directory inside this vault.")
        }
        for name in try vault.setNames() {
            guard try vault.setFile(named: name).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw KeptError("The vault contains a linked or non-file set.")
            }
        }
    }
    return vault
}

typealias Arguments = [String: Value]

private func summary(_ entry: Vault.Entry) -> Arguments {
    ["set_id": .string(entry.id), "title": .string(entry.set.title),
     "kind": .string(entry.set.kind.rawValue), "count": .int(entry.set.cards.count)]
}

private func save(_ arguments: Arguments, in vault: Vault, existing: Vault.Entry?) throws -> Arguments {
    guard let cards = arguments["cards"]?.arrayValue, !cards.isEmpty else {
        throw KeptError("Supply at least one card.")
    }
    for card in cards {
        guard let fields = card.objectValue,
              fields.keys.allSatisfy({ ["front", "back", "example", "examples", "alternatives"].contains($0) }) else {
            throw KeptError("Supply front, back and optional example, examples or alternatives. Kept assigns card IDs.")
        }
    }
    let input: Value = [
        "format": .string(CardSet.format), "cards": .array(cards),
        "title": existing.map { .string($0.set.title) } ?? arguments["title"] ?? .null,
        "kind": existing.map { .string($0.set.kind.rawValue) } ?? arguments["kind"] ?? .null,
    ]
    let incoming: CardSet
    do { incoming = try SetFile.decode(JSONEncoder().encode(input)).set }
    catch { throw KeptError("Check the set title, kind and card text. No cards saved (\(error)).") }

    var draft = existing?.set ?? CardSet(title: incoming.title, kind: incoming.kind, cards: [])
    var seen = Set(draft.cards.lazy.map { Card.normalized($0.front) })
    var skipped = [Value]()
    for card in incoming.cards {
        if seen.insert(Card.normalized(card.front)).inserted {
            draft.cards.append(card)
        } else {
            skipped.append(.string(card.front))
        }
    }
    let added = cards.count - skipped.count
    let saved: Vault.Entry
    if let existing, added == 0 { saved = existing }
    else { saved = try vault.save(draft, replacing: existing, requireUniqueTitle: existing == nil,
                                 allowRepeatedTerms: arguments["allow_repeated_terms"]?.boolValue == true) }
    var result = summary(saved)
    result["added"] = .int(added)
    result["skipped"] = .array(skipped)
    return result
}

func keptServer(folder: @escaping @Sendable () throws -> URL) async -> Server {
    let server = Server(name: "kept", version: "0.3.0")
    let string: Value = ["type": "string", "minLength": 1]
    let strings: Value = ["type": "array", "items": string]
    let repeats: Value = ["type": "boolean", "default": false,
                          "description": "Allow terms already in other vocabulary sets only on explicit request."]
    let cards: Value = ["type": "array", "minItems": 1, "items": [
        "type": "object", "additionalProperties": false,
        "properties": ["front": string, "back": string, "example": string, "alternatives": strings, "examples": strings],
        "required": ["front", "back"]
    ]]

    func register(_ name: String, _ description: String, properties: Arguments, readOnly: Bool,
                  optional: Set<String> = [], action: @escaping @Sendable (Vault, Arguments) throws -> Arguments) async {
        let required = Set(properties.keys).subtracting(optional)
        let schema: Value = ["type": "object", "properties": .object(properties),
                             "required": .array(required.sorted().map(Value.string)),
                             "additionalProperties": false]
        let tool = Tool(name: name, description: description, inputSchema: schema,
                        annotations: [.readOnly(readOnly), .nonDestructive, .idempotent, .closedWorld])
        await server.addTool(tool) { args, _ in
            guard required.isSubset(of: args.keys), args.keys.allSatisfy({ properties[$0] != nil }) else {
                return .error("Check the required and optional fields for \(name).")
            }
            let vault = try openVault(folder())
            var result = try action(vault, args)
            result["vault"] = .string(vault.root.lastPathComponent)
            let json = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
            return .structured(.object(result), content: [.text(json)])
        }
    }

    await register("list_sets", "List Kept set titles, IDs, types and counts.", properties: [:], readOnly: true) { vault, _ in
        let entries = try vault.readSets(persistAssignedIDs: false)
        return ["sets": .array(entries.map { .object(summary($0)) })]
    }
    await register("search_cards", "Find up to 50 cards by a word or phrase on either side.",
                   properties: ["query": string], readOnly: true) { vault, args in
        guard let input = args["query"]?.stringValue, !Card.normalized(input).isEmpty else {
            throw KeptError("Enter a search term.")
        }
        let query = Card.normalized(input)
        var matches = [Value]()
        for entry in try vault.readSets(persistAssignedIDs: false) {
            for card in entry.set.cards where Card.normalized(card.front).contains(query) || Card.normalized(card.back).contains(query)
                || card.alternatives.contains(where: { Card.normalized($0).contains(query) }) {
                if matches.count == 50 { return ["matches": .array(matches), "more": true] }
                matches.append(.object(cardDetails(card, in: entry)))
            }
        }
        return ["matches": .array(matches), "more": false]
    }
    let days: Value = ["type": "integer", "minimum": 1, "maximum": 365, "default": 30]
    let limit: Value = ["type": "integer", "minimum": 1, "maximum": 50, "default": 10]
    func report(_ name: String, _ description: String, _ fields: Arguments = [:],
                _ action: @escaping @Sendable (Analytics, Arguments) throws -> Arguments) async {
        await register(name, description, properties: fields, readOnly: true, optional: ["days", "limit"]) { vault, args in
            try action(Analytics(vault: vault, arguments: args), args)
        }
    }
    await report("get_learning_summary", "Active cards and distinct vocabulary terms by progress level.") { stats, _ in
        stats.summary()
    }
    await report("get_weak_words", "Active vocabulary with recent Again, Hard or incorrect answers, ranked by misses.",
                 ["days": days, "limit": limit]) { stats, _ in stats.words(mastered: false) }
    await report("get_mastered_words", "Active vocabulary at Kept’s Mastered level, most recently reviewed first.",
                 ["limit": limit]) { stats, _ in stats.words(mastered: true) }
    await report("get_card_history", "Recent study events and level changes for one card_id from search_cards.",
                 ["card_id": string, "limit": limit]) { stats, args in try stats.history(args["card_id"]) }
    await report("get_retention_stats", "Compare first graded recall on later study days with the previous period.",
                 ["days": days]) { stats, _ in stats.retention() }
    await report("get_study_activity", "Study consistency, daily counts and streak within a period.",
                 ["days": days]) { stats, _ in stats.activity() }
    await report("get_review_forecast", "Review queue now and scheduled workload for the next six days.") { stats, _ in
        stats.forecast()
    }
    await report("get_practice_diagnostics", "Compare modes, typing and recognition, timing, spelling and confused terms.",
                 ["days": days, "limit": limit]) { stats, _ in stats.diagnostics() }

    await register("create_set", "Create a new Kept set. Repeated titles are rejected. Duplicate fronts are skipped.",
                   properties: ["title": string, "kind": ["type":"string","enum":["vocabulary","general"]], "cards": cards, "allow_repeated_terms": repeats],
                   readOnly: false, optional: ["allow_repeated_terms"]) { vault, args in
        try save(args, in: vault, existing: nil)
    }
    await register("add_cards", "Append to a Kept set using its set_id from list_sets. Existing fronts are skipped.",
                   properties: ["set_id": string, "cards": cards, "allow_repeated_terms": repeats],
                   readOnly: false, optional: ["allow_repeated_terms"]) { vault, args in
        guard let id = args["set_id"]?.stringValue,
              let original = try vault.readSets(persistAssignedIDs: false).first(where: { $0.id == id }) else {
            throw KeptError("Unknown set. Use list_sets to select a set by ID.")
        }
        return try save(args, in: vault, existing: original)
    }
    return server
}
