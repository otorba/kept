import Foundation

extension Vault {
    /// Stage a snapshot under a hidden name so interrupted copies never count towards retention.
    public func backUp(at now: Date, calendar: Calendar = .current) throws {
        let manager = FileManager.default
        let date = calendar.dateComponents([.year, .month, .day], from: now)
        let name = String(format: "kept-%04d-%02d-%02d", date.year!, date.month!, date.day!)
        let destination = backupsFolder.appending(path: name, directoryHint: .isDirectory)
        if manager.fileExists(atPath: destination.path(percentEncoded: false)) { return }
        try validateHeader()
        if !manager.fileExists(atPath: backupsFolder.path(percentEncoded: false)) {
            try manager.createDirectory(at: backupsFolder, withIntermediateDirectories: false)
        }
        let staging = backupsFolder.appending(path: ".\(UUID().uuidString)", directoryHint: .isDirectory)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }
        for item in [vaultFile, setsFolder, progressFolder] {
            let copy = staging.appending(path: item.lastPathComponent)
            if item != vaultFile && !manager.fileExists(atPath: item.path(percentEncoded: false)) {
                try manager.createDirectory(at: copy, withIntermediateDirectories: false)
            } else {
                try manager.copyItem(at: item, to: copy)
            }
        }
        let marker = Data("kept-backup/1\n".utf8)
        try marker.write(to: staging.appending(path: ".kept-backup"))
        try manager.moveItem(at: staging, to: destination)
        let snapshots = try manager.contentsOfDirectory(at: backupsFolder, includingPropertiesForKeys: [.isSymbolicLinkKey])
            .filter { url in
                url.lastPathComponent.wholeMatch(of: /kept-\d{4}-\d{2}-\d{2}/) != nil
                    && (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false
                    && (try? Data(contentsOf: url.appending(path: ".kept-backup"))) == marker
            }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in snapshots.dropFirst(14) { try manager.removeItem(at: old) }
    }
}
