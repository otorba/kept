import AppKit
import Foundation
import KeptCore
import MCP

private let directory = URL.applicationSupportDirectory.appending(path: "Kept/ChatGPT", directoryHint: .isDirectory)
private let bookmark = directory.appending(path: "vault.bookmark")

private func selectedFolder() throws -> URL {
    var stale = false
    guard let data = try? Data(contentsOf: bookmark),
          let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
                             relativeTo: nil, bookmarkDataIsStale: &stale), !stale else {
        throw KeptError("Choose a vault on the Mac with Scripts/kept-plugin choose.")
    }
    return url
}

private func select(_ folder: URL) throws {
    let vault = try openVault(folder)
    _ = try vault.readSets(persistAssignedIDs: false)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try vault.root.bookmarkData().write(to: bookmark, options: .atomic)
    print("Selected \(vault.root.lastPathComponent) for the local Kept tools.")
}

do {
    switch Array(CommandLine.arguments.dropFirst()) {
    case []:
        let server = await keptServer(folder: selectedFolder)
        try await server.start(transport: StdioTransport())
        try await server.waitUntilFinished()
    case ["--choose"]:
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.activate()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Connect Kept"
        panel.message = "Allow chats using Kept to read cards and learning reports, including individual study history, and to create sets, add or edit cards and manage which sets appear in Review. Requested results are shared with the chat."
        if panel.runModal() == .OK, let url = panel.url { try select(url) }
    case ["--demo"]:
        let root = directory.appending(path: "Kept Plugin Test \(UUID().uuidString.prefix(6))", directoryHint: .isDirectory)
        let vault = try Vault(creating: root, device: DeviceID("demo")!)
        let sample = Card(id: .random(), front: "serendipity", back: "An unexpected happy discovery")
        _ = try vault.save(CardSet(title: "Discovery \(UUID().uuidString.prefix(6))", kind: .vocabulary, cards: [sample]), replacing: nil)
        try select(root)
    default:
        throw KeptError("Use --choose or --demo, or no arguments to start the MCP server.")
    }
} catch {
    FileHandle.standardError.write(Data("Kept: \(error.localizedDescription)\n".utf8))
    exit(1)
}
