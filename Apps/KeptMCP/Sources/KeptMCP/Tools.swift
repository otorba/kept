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

private func destination(_ args: Arguments, in vault: Vault) throws -> Vault.Entry {
    guard let id = args["set_id"]?.stringValue,
          let original = try vault.readSets(persistAssignedIDs: false).first(where: { $0.id == id }) else {
        throw KeptError("Unknown set. Use list_sets to select a set by ID.")
    }
    return original
}

private func include(_ id: String, _ included: Bool, in vault: Vault, replacing original: ReviewSettings) throws {
    var next = original
    next.include(id, included)
    if next != original { try vault.saveSettings(next, replacing: original) }
}

private func updateCard(_ args: Arguments, in vault: Vault) throws -> Arguments {
    let entry = try destination(args, in: vault)
    var draft = entry.set
    guard let id = args["card_id"]?.stringValue.flatMap(CardID.init),
          let index = draft.cards.firstIndex(where: { $0.id == id }),
          revision(draft.cards[index], in: entry) == args["revision"] else {
        throw KeptError("The card changed or moved. Search again and check the new text before editing.")
    }
    guard let changes = args["changes"]?.objectValue, !changes.isEmpty else {
        throw KeptError("Supply the fields to change.")
    }
    let fields = cardText(draft.cards[index]).merging(changes) { _, value in value }
    let edited = try decodeCards([.object(fields)], title: .string(draft.title), kind: .string(draft.kind.rawValue)).cards[0]
    let term = Card.normalized(edited.front)
    if term != Card.normalized(draft.cards[index].front),
       draft.cards.contains(where: { Card.normalized($0.front) == term }) {
        throw KeptError("This set already contains that term.")
    }
    draft.cards[index] = edited
    draft.cards[index].id = id
    let saved = try vault.save(draft, replacing: entry, allowRepeatedTerms: args["allow_repeated_terms"]?.boolValue == true)
    return cardDetails(saved.set.cards[index], in: saved)
}

private func decodeCards(_ cards: [Value], title: Value, kind: Value) throws -> CardSet {
    for card in cards {
        guard let fields = card.objectValue,
              !fields.values.contains(.null),
              fields.keys.allSatisfy({ ["front", "back", "example", "examples", "alternatives"].contains($0) }) else {
            throw KeptError("Supply front, back and optional example, examples or alternatives. Kept assigns card IDs.")
        }
    }
    let input: Value = [
        "format": .string(CardSet.format), "cards": .array(cards),
        "title": title,
        "kind": kind,
    ]
    do { return try SetFile.decode(JSONEncoder().encode(input)).set }
    catch { throw KeptError("Check the set title, kind and card text. No cards saved (\(error)).") }
}

private func save(_ arguments: Arguments, in vault: Vault, existing: Vault.Entry?) throws -> Arguments {
    guard let cards = arguments["cards"]?.arrayValue, !cards.isEmpty else {
        throw KeptError("Supply at least one card.")
    }
    let incoming = try decodeCards(cards, title: existing.map { .string($0.set.title) } ?? arguments["title"] ?? .null,
                                   kind: existing.map { .string($0.set.kind.rawValue) } ?? arguments["kind"] ?? .null)
    let settings = arguments["include_in_review"]?.boolValue == true ? try vault.readSettings() : nil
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
    if let settings {
        do {
            try include(saved.id, true, in: vault, replacing: settings)
            result["include_in_review"] = true
        } catch {
            // The set is already durable. Never retry creation or roll back a possibly synced file.
            result["review_error"] = "Set saved. Check list_sets and retry set_review_membership."
        }
    } else if existing == nil { result["include_in_review"] = false }
    return result
}

func keptServer(folder: @escaping @Sendable () throws -> URL) async -> Server {
    let server = Server(name: "kept", version: "0.4.0")
    let string: Value = ["type": "string", "minLength": 1]
    let strings: Value = ["type": "array", "items": string]
    let repeats: Value = ["type": "boolean", "default": false,
                          "description": "Allow terms already in other vocabulary sets only on explicit request."]
    let membership: Value = ["type": "boolean", "description": "Include this set in Review only when requested."]
    let fields: Value = ["front": string, "back": string, "example": string, "alternatives": strings, "examples": strings]
    let cards: Value = ["type": "array", "minItems": 1, "items": [
        "type": "object", "additionalProperties": false,
        "properties": fields,
        "required": ["front", "back"]
    ]]

    func register(_ name: String, _ description: String, properties: Arguments, readOnly: Bool,
                  optional: Set<String> = [], destructive: Bool = false, action: @escaping @Sendable (Vault, Arguments) throws -> Arguments) async {
        let required = Set(properties.keys).subtracting(optional)
        let schema: Value = ["type": "object", "properties": .object(properties),
                             "required": .array(required.sorted().map(Value.string)),
                             "additionalProperties": false]
        let tool = Tool(name: name, description: description, inputSchema: schema,
                        annotations: [.readOnly(readOnly), .destructive(destructive), .idempotent, .closedWorld])
        await server.addTool(tool) { args, _ in
            guard required.isSubset(of: args.keys), args.keys.allSatisfy({ properties[$0] != nil }) else {
                return .error("Check the required and optional fields for \(name).")
            }
            for key in ["include_in_review", "allow_repeated_terms"] {
                if let value = args[key], value.boolValue == nil { return .error("Use a boolean for " + key) }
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
        let settings = try vault.readSettings()
        return ["sets": .array(entries.map { entry in
            var fields = summary(entry)
            fields["include_in_review"] = .bool(settings.included.contains(entry.id))
            return .object(fields)
        })]
    }
    await register("search_cards", "Find up to 50 cards by term, definition, alternative answer or example.",
                   properties: ["query": string], readOnly: true) { vault, args in
        guard let input = args["query"]?.stringValue, !Card.normalized(input).isEmpty else {
            throw KeptError("Enter a search term.")
        }
        let query = Card.normalized(input)
        var matches = [Value]()
        for entry in try vault.readSets(persistAssignedIDs: false) {
            for card in entry.set.cards where card.containsText(where: { Card.normalized($0).contains(query) }) {
                if matches.count == 50 { return ["matches": .array(matches), "more": true] }
                matches.append(.object(cardDetails(card, in: entry)))
            }
        }
        return ["matches": .array(matches), "more": false]
    }
    await register("find_similar_cards", "Check vocabulary for possible duplicates by saved answers, meaning and local English similarity. Verify the sense before saving.",
                   properties: ["front": string, "back": string, "related_terms": strings],
                   readOnly: true, optional: ["back", "related_terms"]) { vault, args in
        try similarCards(args, in: vault)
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

    await report("generate_exercises", "Practice unresolved mistakes from active vocabulary. Ask one prompt at a time and withhold the answer until attempted. No grades are recorded.",
                 ["days":days, "limit":limit]) { stats, _ in
        ["since": .string(stats.report.start.ISO8601Format()), "exercises": .array(stats.exercises())]
    }
    await register("get_weekly_report", "Last seven study days, previous retention, current goals, forecast and suggested exercises.",
                   properties: [:], readOnly: true) { vault, _ in
        try Analytics(vault: vault, arguments: ["days":7, "limit":5]).weeklyReport()
    }

    await register("create_set", "Create a new Kept set. Repeated titles are rejected. Duplicate fronts are skipped.",
                   properties: ["title": string, "kind": ["type":"string","enum":["vocabulary","general"]], "cards": cards,
                                "allow_repeated_terms": repeats, "include_in_review": membership],
                   readOnly: false, optional: ["allow_repeated_terms", "include_in_review"]) { vault, args in
        try save(args, in: vault, existing: nil)
    }
    await register("add_cards", "Append to a Kept set using its set_id from list_sets. Existing fronts are skipped.",
                   properties: ["set_id": string, "cards": cards, "allow_repeated_terms": repeats],
                   readOnly: false, optional: ["allow_repeated_terms"]) { vault, args in
        try save(args, in: vault, existing: destination(args, in: vault))
    }
    await register("set_review_membership", "Explicitly include or exclude one set from Review. Keeps existing progress.",
                   properties: ["set_id":string, "include_in_review":membership], readOnly: false, destructive: true) { vault, args in
        let settings = try vault.readSettings()
        let entry = try destination(args, in: vault)
        let included = args["include_in_review"] == true
        try include(entry.id, included, in: vault, replacing: settings)
        var result = summary(entry)
        result["include_in_review"] = .bool(included)
        return result
    }
    await register("update_card", "Edit only requested fields using IDs and revision from search_cards. Arrays replace whole lists.",
                   properties: ["set_id": string, "card_id": string, "revision":string, "allow_repeated_terms":repeats,
                                "changes":["type":"object", "additionalProperties":false, "minProperties":1, "properties":fields]],
                   readOnly: false, optional: ["allow_repeated_terms"], destructive: true) { vault, args in
        try updateCard(args, in: vault)
    }
    return server
}
