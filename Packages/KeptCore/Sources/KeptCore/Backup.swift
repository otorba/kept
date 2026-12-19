import Foundation

extension Vault {
    private static let marker = Data("kept-backup/1\n".utf8)

    public var isBackup: Bool { Backup(url: root).complete }

    public struct Backup: Identifiable, Sendable {
        public let url: URL
        public var id: String { url.lastPathComponent }
        public var beforeDeletion: Bool { id.count > 15 }
        private var date: String { String(id.dropFirst(5).prefix(10)) }

        public var timestamp: String {
            guard beforeDeletion else { return date }
            let time = id.dropFirst(16).prefix(6)
            return "\(date)  \(time.prefix(2)):\(time.dropFirst(2).prefix(2)):\(time.suffix(2))"
        }

        fileprivate var complete: Bool {
            let marker = url.appending(path: ".kept-backup")
            return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false
                && (try? marker.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
                && (try? Data(contentsOf: marker)) == Vault.marker
        }

        /// Publish only a validated, independent copy. Never roll back the other devices' logs.
        public func restore(device: DeviceID) throws -> Vault {
            guard complete else { throw CocoaError(.fileReadCorruptFile) }
            let root = url.deletingLastPathComponent().deletingLastPathComponent()
            let manager = FileManager.default
            let staging = root.appending(path: ".restoring-\(UUID().uuidString)", directoryHint: .isDirectory)
            let source = try Vault(opening: url, device: device)
            try manager.createDirectory(at: staging, withIntermediateDirectories: false)
            defer { try? manager.removeItem(at: staging) }
            try source.copyContents(to: staging, allowMissingFolders: false)
            let copy = try Vault(opening: staging, device: device)
            _ = try copy.readSettings()
            _ = try copy.readSets()
            _ = try copy.readProgress()
            for folder in [copy.backupsFolder, copy.mediaFolder] {
                try manager.createDirectory(at: folder, withIntermediateDirectories: false)
            }
            let name = "Recovered \(date) \(UUID().uuidString.prefix(6))"
            let destination = root.appending(path: name, directoryHint: .isDirectory)
            try manager.moveItem(at: staging, to: destination)
            return try Vault(opening: destination, device: device)
        }
    }

    public static func backups(in root: URL) throws -> [Backup] {
        let folder = backupsFolder(in: root)
        let manager = FileManager.default
        guard manager.fileExists(atPath: folder.path(percentEncoded: false)) else { return [] }
        guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let urls = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey])
        return urls.compactMap { url -> Backup? in
            guard url.lastPathComponent.wholeMatch(of: /kept-\d{4}-\d{2}-\d{2}(-\d{6}-[A-F0-9-]{36})?/) != nil else { return nil }
            let backup = Backup(url: url)
            return backup.complete ? backup : nil
        }.sorted { $0.id > $1.id }
    }

    public func backUp(at now: Date, calendar: Calendar = .current) throws {
        try coordinated {
            _ = try snapshot(at: now, calendar: calendar, beforeDeletion: false)
        }
    }

    func snapshot(at now: Date, calendar: Calendar, beforeDeletion: Bool) throws -> URL {
        let manager = FileManager.default
        let date = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        var name = String(format: "kept-%04d-%02d-%02d", date.year!, date.month!, date.day!)
        if beforeDeletion {
            name += String(format: "-%02d%02d%02d-", date.hour!, date.minute!, date.second!) + UUID().uuidString
        }
        let destination = backupsFolder.appending(path: name, directoryHint: .isDirectory)
        if !beforeDeletion, manager.fileExists(atPath: destination.path(percentEncoded: false)) {
            guard Backup(url: destination).complete else { throw CocoaError(.fileReadCorruptFile) }
            return destination
        }
        try validateHeader()
        if !manager.fileExists(atPath: backupsFolder.path(percentEncoded: false)) {
            try manager.createDirectory(at: backupsFolder, withIntermediateDirectories: false)
        }
        guard try backupsFolder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let staging = backupsFolder.appending(path: ".\(UUID().uuidString)", directoryHint: .isDirectory)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }
        try copyContents(to: staging, allowMissingFolders: true)
        try Self.marker.write(to: staging.appending(path: ".kept-backup"))
        try manager.moveItem(at: staging, to: destination)
        // A synced device may have a later clock. Reserve one slot for this exact snapshot.
        let previous = try Self.backups(in: root).lazy.filter { $0.beforeDeletion == beforeDeletion && $0.id != name }
        for old in previous.dropFirst(13) {
            try manager.removeItem(at: old.url)
        }
        return destination
    }

    private func copyContents(to destination: URL, allowMissingFolders: Bool) throws {
        let manager = FileManager.default
        func copyFile(_ file: URL, to folder: URL) throws {
            guard try Vault.checkedMetadata(for: file, including: [.isRegularFileKey]).isRegularFile == true else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try manager.copyItem(at: file, to: folder.appending(path: file.lastPathComponent))
        }
        try copyFile(vaultFile, to: destination)
        for folder in [setsFolder, progressFolder] {
            let output = destination.appending(path: folder.lastPathComponent, directoryHint: .isDirectory)
            try manager.createDirectory(at: output, withIntermediateDirectories: false)
            if allowMissingFolders && !manager.fileExists(atPath: folder.path(percentEncoded: false)) { continue }
            guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let files = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
            for file in files where file.pathExtension == (folder == setsFolder ? "json" : "log") {
                try copyFile(file, to: output)
            }
        }
    }
}
