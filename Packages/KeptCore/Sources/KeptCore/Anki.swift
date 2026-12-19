#if os(macOS)
import Foundation
import SQLite3

extension CardImport {
    public struct Deck: Sendable {
        public fileprivate(set) var cards: [Card] = []
        public fileprivate(set) var skipped: [String: Int] = [:]
    }

    /// Read only the collection entry. Anki also includes a placeholder legacy file in modern packages.
    public static func anki(_ url: URL) throws -> Deck {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = root.appending(path: "notes.sqlite")
        let path = url.path(percentEncoded: false)
        let unzip = "/usr/bin/unzip"
        for name in ["collection.anki21b", "collection.anki21", "collection.anki2"] {
            let compressed = name.hasSuffix("b")
            let output = compressed ? root.appending(path: "notes.zst") : db
            let status = try extract(unzip, ["-p", path, name], to: output)
            if status == 11 { continue } // No matching archive member.
            guard status == 0 else { throw Failure.invalidDeck }
            if compressed {
                let paths = ["/usr/bin/zstd", "/opt/homebrew/bin/zstd", "/usr/local/bin/zstd"]
                guard let tool = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
                    throw Failure.missingZstd
                }
                guard try extract(tool, ["-dc", output.path(percentEncoded: false)], to: db) == 0 else {
                    throw Failure.invalidDeck
                }
            }
            return try notes(in: db, modern: compressed)
        }
        throw Failure.invalidDeck
    }

    private static func extract(_ executable: String, _ arguments: [String], to url: URL) throws -> Int32 {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: executable)
        task.arguments = arguments
        task.standardInput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        task.standardOutput = handle
        try task.run()
        task.waitUntilExit()
        return task.terminationStatus
    }

    private static func notes(in db: URL, modern: Bool) throws -> Deck {
        var connection: OpaquePointer?
        defer { sqlite3_close(connection) }
        guard sqlite3_open_v2(db.path(percentEncoded: false), &connection, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw Failure.invalidDeck
        }
        func rows(_ sql: String, _ read: (OpaquePointer) throws -> Void) throws {
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(connection, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
                throw Failure.invalidDeck
            }
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW: try read(statement)
                case SQLITE_DONE: return
                default: throw Failure.invalidDeck
                }
            }
        }
        var supported: Set<Int64> = []
        if modern {
            try rows("""
                SELECT ntid FROM fields GROUP BY ntid HAVING count(*) = 2
                AND sum(ord = 0 AND lower(name) = 'front') = 1
                AND sum(ord = 1 AND lower(name) = 'back') = 1
                AND ntid IN (SELECT ntid FROM templates GROUP BY ntid HAVING count(*) = 1)
                """) { supported.insert(sqlite3_column_int64($0, 0)) }
        } else {
            try rows("SELECT models FROM col") { row in
                guard let text = sqlite3_column_text(row, 0),
                      let models = try JSONSerialization.jsonObject(with: Data(String(cString: text).utf8)) as? [String: [String: Any]]
                else { throw Failure.invalidDeck }
                for (id, model) in models {
                    guard let key = Int64(id), model["type"] as? Int == 0,
                          let fields = model["flds"] as? [[String: Any]],
                          fields.map({ ($0["name"] as? String)?.lowercased() }) == ["front", "back"],
                          (model["tmpls"] as? [Any])?.count == 1 else { continue }
                    supported.insert(key)
                }
            }
        }
        var result = Deck()
        try rows("SELECT mid, flds FROM notes ORDER BY id") { row in
            guard supported.contains(sqlite3_column_int64(row, 0)), let text = sqlite3_column_text(row, 1) else {
                result.skipped["Unsupported note type", default: 0] += 1
                return
            }
            let raw = String(cString: text)
            guard raw.firstMatch(of: /(?i)<[a-z!\/][^>]*>|\[sound:|\{\{c\d+::|\[latex\]/) == nil else {
                result.skipped["Markup, media or cloze", default: 0] += 1
                return
            }
            let fields = raw.components(separatedBy: "\u{1f}")
            guard fields.count == 2, !fields[0].isBlank, !fields[1].isBlank else {
                result.skipped["Incomplete fields", default: 0] += 1
                return
            }
            result.cards.append(Card(id: .random(), front: fields[0], back: fields[1]))
        }
        return result
    }
}
#endif
