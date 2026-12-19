import Foundation
import KeptCore

struct VaultFiles: Sendable {
    struct Stamp: Equatable, Sendable {
        let modified: Date?
        let size: Int?
        let created: Date?

        init(_ url: URL) throws {
            let values = try Vault.checkedMetadata(for: url, including: VaultFiles.keys)
            modified = values.contentModificationDate
            size = values.fileSize
            created = values.creationDate
        }
    }

    private static let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .creationDateKey]
    let header: Stamp
    let sets: [String: Stamp]
    let logs: [String: Stamp]

    init(_ vault: Vault, previous: VaultFiles? = nil) throws {
        header = try Stamp(vault.vaultFile)
        sets = try Self.list(vault.setsFolder, ext: "json", required: previous?.sets.isEmpty == false)
        logs = try Self.list(vault.progressFolder, ext: "log", required: previous?.logs.isEmpty == false)
    }

    private static func list(_ folder: URL, ext: String, required: Bool) throws -> [String: Stamp] {
        let manager = FileManager.default
        guard required || manager.fileExists(atPath: folder.path(percentEncoded: false)) else { return [:] }
        let files = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
                                                    options: .skipsHiddenFiles)
        var stamps: [String: Stamp] = [:]
        for file in files where file.pathExtension == ext { stamps[file.lastPathComponent] = try Stamp(file) }
        return stamps
    }
}
