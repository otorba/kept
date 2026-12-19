import Foundation
import Testing
@testable import KeptCore

@Suite struct ImportTests {
    @Test func quotedCSVAndTabsPreserveText() throws {
        let csv = "Term,Definition,Example\n\"one, two\",001,\"She said \"\"Hi\"\".\"\nthree,NA,Text"
        let cards = try CardImport.delimited(csv)
        #expect(cards.map(\.front) == ["one, two", "three"])
        #expect(cards.map(\.back) == ["001", "NA"])
        #expect(cards[0].example == "She said \"Hi\".")
        let tabs = try CardImport.delimited("001\ttrue\n002\tfalse")
        #expect(tabs.map(\.front) == ["001", "002"])
        #expect(tabs.map(\.back) == ["true", "false"])
    }

    #if os(macOS)
    @Test(arguments: [false, true])
    func textOnlyAnkiPackage(modern: Bool) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func run(_ tool: String, _ args: [String]) throws {
            let task = Process()
            task.currentDirectoryURL = folder
            task.executableURL = URL(fileURLWithPath: tool)
            task.arguments = args
            try task.run()
            task.waitUntilExit()
            try #require(task.terminationStatus == 0)
        }
        let schema = modern ? """
            CREATE TABLE fields(ntid, ord, name);
            INSERT INTO fields VALUES (1,0,'Front'),(1,1,'Back');
            CREATE TABLE templates(ntid);
            INSERT INTO templates VALUES (1);
            """ : """
            CREATE TABLE col(models);
            INSERT INTO col VALUES ('{"1":{"type":0,"flds":[{"name":"Front"},{"name":"Back"}],"tmpls":[{}]}}');
            """
        try run("/usr/bin/sqlite3", ["collection.anki2", schema + """
            CREATE TABLE notes(id integer primary key, mid, flds);
            INSERT INTO notes(mid,flds) VALUES
            (1,'hello'||char(31)||'hi'),(1,'one'||char(31)||'[sound:a.mp3]'),
            (2,'cloze'),(1,'<img src=x>'||char(31)||'image'),(1,'empty'||char(31));
            """])
        if modern {
            let tool = "/opt/homebrew/bin/zstd"
            guard FileManager.default.isExecutableFile(atPath: tool) else { return }
            try run(tool, ["-q", "collection.anki2", "-o", "collection.anki21b"])
            try run("/usr/bin/zip", ["-q", "deck.apkg", "collection.anki21b"])
        }
        try run("/usr/bin/zip", ["-q", "deck.apkg", "collection.anki2"])
        let deck = try CardImport.anki(folder.appending(path: "deck.apkg"))
        #expect(deck.cards.map(\.front) == ["hello"])
        #expect(deck.skipped == ["Unsupported note type": 1, "Markup, media or cloze": 2, "Incomplete fields": 1])
    }
    #endif
}
