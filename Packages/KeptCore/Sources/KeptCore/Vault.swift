import Foundation

/// The folder that holds all sets and progress. See docs/format.md.
public struct Vault: Sendable {
    public static let format = "kept-vault/1"

    public let root: URL
    public let device: DeviceID

    public var vaultFile: URL { root.appending(path: "vault.json") }
    public var setsFolder: URL { root.appending(path: "sets", directoryHint: .isDirectory) }
    public var progressFolder: URL { root.appending(path: "progress", directoryHint: .isDirectory) }
    public var mediaFolder: URL { root.appending(path: "media", directoryHint: .isDirectory) }
    public var backupsFolder: URL { root.appending(path: "backups", directoryHint: .isDirectory) }
    public var ownLog: URL { progressFolder.appending(path: "\(device.rawValue).log") }

    public enum OpenError: Error, Equatable, Sendable {
        case missingVaultFile
        case unknownFormat(String?)
    }

    /// Opens an existing vault.
    public init(opening root: URL, device: DeviceID) throws {
        self.root = root
        self.device = device
        let data: Data
        do {
            data = try Data(contentsOf: vaultFile)
        } catch {
            throw OpenError.missingVaultFile
        }
        let header = try? JSONDecoder().decode(VaultHeader.self, from: data)
        guard header?.format == Self.format else { throw OpenError.unknownFormat(header?.format) }
    }

    /// Creates the vault layout in `root`. Files already there are kept.
    public init(creating root: URL, device: DeviceID) throws {
        self.root = root
        self.device = device
        let fileManager = FileManager.default
        for folder in [setsFolder, progressFolder, mediaFolder, backupsFolder] {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        if !fileManager.fileExists(atPath: vaultFile.path(percentEncoded: false)) {
            try Data("{ \"format\": \"\(Self.format)\" }\n".utf8).write(to: vaultFile, options: .atomic)
        }
    }

    // MARK: Sets

    public func setFile(named name: String) -> URL { setsFolder.appending(path: "\(name).json") }

    /// Names of the set files, without `.json`, sorted.
    public func setNames() throws -> [String] {
        guard FileManager.default.fileExists(atPath: setsFolder.path(percentEncoded: false)) else { return [] }
        return try FileManager.default
            .contentsOfDirectory(at: setsFolder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .filter { $0.pathExtension == "json" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
    }

    /// Reads a set. Cards without an id get one, and the file is written back with the ids.
    public func readSet(named name: String) throws -> CardSet {
        let decoded = try SetFile.decode(try Data(contentsOf: setFile(named: name)))
        if decoded.assignedIDs { try writeSet(decoded.set, named: name) }
        return decoded.set
    }

    public func writeSet(_ set: CardSet, named name: String) throws {
        try SetFile.encode(set).write(to: setFile(named: name), options: .atomic)
    }

    // MARK: Progress

    /// Appends one event to this device's log. Never touches another device's log.
    public func append(_ event: ProgressEvent) throws {
        let fileManager = FileManager.default
        let path = ownLog.path(percentEncoded: false)
        if !fileManager.fileExists(atPath: path) {
            try fileManager.createDirectory(at: progressFolder, withIntermediateDirectories: true)
            fileManager.createFile(atPath: path, contents: nil)
        }
        let handle = try FileHandle(forUpdating: ownLog)
        defer { try? handle.close() }

        var line = ProgressLog.line(for: event)
        let end = try handle.seekToEnd()
        if end > 0 {
            try handle.seek(toOffset: end - 1)
            if try handle.read(upToCount: 1) != Data([UInt8(ascii: "\n")]) {
                // An earlier write was cut off. Start a new line so this event stays readable.
                line.insert(UInt8(ascii: "\n"), at: 0)
            }
        }
        try handle.write(contentsOf: line)
    }

    /// Every device's events, merged. See "Reading and merging" in docs/format.md.
    public func readProgress() throws -> [LoggedEvent] {
        // A vault made by hand, or not fully synced yet, may have no progress folder.
        guard FileManager.default.fileExists(atPath: progressFolder.path(percentEncoded: false)) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(
            at: progressFolder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        var logs: [DeviceID: [ProgressEvent]] = [:]
        for file in files where file.pathExtension == "log" {
            guard let device = DeviceID(file.deletingPathExtension().lastPathComponent) else { continue }
            logs[device] = ProgressLog.parse(try Data(contentsOf: file))
        }
        return ProgressLog.merge(logs)
    }
}

private struct VaultHeader: Decodable {
    var format: String?
}
