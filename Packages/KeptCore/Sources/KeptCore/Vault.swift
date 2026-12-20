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
    public var backupsFolder: URL { Self.backupsFolder(in: root) }
    static func backupsFolder(in root: URL) -> URL { root.appending(path: "backups", directoryHint: .isDirectory) }
    public var ownLog: URL { progressFolder.appending(path: "\(device.rawValue).log") }

    public enum OpenError: LocalizedError, Equatable, Sendable {
        case missingVaultFile
        case unknownFormat(String?)
        case conflictingVersions(String)
        case downloading(String)

        public var errorDescription: String? {
            switch self {
            case .missingVaultFile: "Cannot read vault.json. Check that the selected vault folder is available."
            case let .conflictingVersions(name):
                "Resolve the conflicting versions of \(name) in your cloud storage before continuing."
            case let .downloading(name): "Waiting for \(name) to download."
            case .unknownFormat: "Kept cannot open this version of vault.json."
            }
        }
    }

    static func checkCloudFile(_ file: URL, hasConflicts: Bool?,
                               downloadStatus: URLUbiquitousItemDownloadingStatus?) throws {
        if hasConflicts == true { throw OpenError.conflictingVersions(file.lastPathComponent) }
        if downloadStatus == .notDownloaded {
            try FileManager.default.startDownloadingUbiquitousItem(at: file)
            throw OpenError.downloading(file.lastPathComponent)
        }
    }

    @discardableResult
    public static func checkedMetadata(for file: URL, including keys: Set<URLResourceKey> = []) throws -> URLResourceValues {
        let values = try file.resourceValues(forKeys: keys.union([
            .ubiquitousItemHasUnresolvedConflictsKey, .ubiquitousItemDownloadingStatusKey
        ]))
        try checkCloudFile(file, hasConflicts: values.ubiquitousItemHasUnresolvedConflicts,
                           downloadStatus: values.ubiquitousItemDownloadingStatus)
        return values
    }

    /// Opens an existing vault.
    public init(opening root: URL, device: DeviceID) throws {
        self.root = root
        self.device = device
        try validateHeader()
    }

    @discardableResult
    func validateHeader() throws -> [String: Any] {
        let data: Data
        do {
            try Self.checkedMetadata(for: vaultFile)
            data = try Data(contentsOf: vaultFile)
        } catch let error as OpenError {
            throw error
        } catch {
            throw OpenError.missingVaultFile
        }
        let header = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let format = header?["format"] as? String
        guard let header, format == Self.format else { throw OpenError.unknownFormat(format) }
        return header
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

    /// Coordinate the entire check and write, including other files consulted for card ownership.
    func coordinated<T>(_ operation: () throws -> T) throws -> T {
        var failure: NSError?
        var result: Result<T, Error>?
        NSFileCoordinator().coordinate(writingItemAt: root, options: [], error: &failure) { location in
            result = Result {
                guard location.standardizedFileURL == root.standardizedFileURL else {
                    throw OpenError.missingVaultFile
                }
                return try operation()
            }
        }
        if let failure { throw failure }
        guard let result else { throw OpenError.missingVaultFile }
        return try result.get()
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

    public struct Entry: Identifiable, Sendable {
        /// File name without the extension. Editing the title keeps this stable.
        public let id: String
        public let set: CardSet
    }

    public enum LibraryError: LocalizedError, Equatable {
        case conflict(CardID, String, String)
        case invalidFile(String, SetFileError)
        case changed(String)
        case duplicateTitle
        case duplicateTerm(String, String)

        public var errorDescription: String? {
            switch self {
            case let .conflict(card, first, second):
                "Card ID \(card) appears in both \(first).json and \(second).json. Give each card a unique ID and reopen the vault."
            case let .invalidFile(name, reason):
                "Cannot read \(name).json (\(reason)). Check the set file and try again."
            case let .duplicateTerm(term, title):
                "“\(term)” is already in “\(title)”. Save it again if you want to study a separate meaning."
            case .duplicateTitle:
                "A set with that title already exists. Choose the existing set or use another title."
            case let .changed(name):
                "\(name).json changed outside Kept. Reopen the vault before editing this set."
            }
        }
    }

    /// Check the entire library before committing any generated IDs.
    public func readSets(persistAssignedIDs: Bool = true) throws -> [Entry] {
        try coordinated {
            var entries: [Entry] = []
            var pending: [Int] = []
            var owners: [CardID: String] = [:]
            try scanSets(owners: &owners) { name, decoded in
                if persistAssignedIDs && decoded.assignedIDs { pending.append(entries.count) }
                entries.append(Entry(id: name, set: decoded.set))
            }
            for index in pending {
                let entry = entries[index]
                try storeSet(entry.set, named: entry.id)
            }
            return entries
        }
    }

    private func scanSets(owners: inout [CardID: String], excluding original: Entry? = nil,
                          visit: (String, SetFile.Decoded) throws -> Void) throws {
        var found = false
        for name in try setNames() {
            let decoded: SetFile.Decoded
            do {
                decoded = try decodeSet(named: name)
            } catch let error as SetFileError {
                throw LibraryError.invalidFile(name, error)
            }
            if let original, original.id == name {
                guard decoded.set == original.set else { throw LibraryError.changed(name) }
                found = true
                continue
            }
            for card in decoded.set.cards {
                if let first = owners.updateValue(name, forKey: card.id) {
                    throw LibraryError.conflict(card.id, first, name)
                }
            }
            try visit(name, decoded)
        }
        if let original, !found { throw LibraryError.changed(original.id) }
    }

    /// Recheck the disk copy before saving. A cloud sync may have replaced it during editing.
    public func save(_ set: CardSet, replacing original: Entry?, requireUniqueTitle: Bool = false,
                     allowRepeatedTerms: Bool = false) throws -> Entry {
        try coordinated {
            try validateHeader()
            let name = original?.id ?? UUID().uuidString.lowercased()
            let data = SetFile.encode(set)
            let validated = try SetFile.decode(data).set
            var owners: [CardID: String] = [:]
            let checkTerms = !allowRepeatedTerms && validated.kind == .vocabulary
            let unchanged = checkTerms && original?.set.kind == .vocabulary
                ? Dictionary(uniqueKeysWithValues: original!.set.cards.map { ($0.id, Card.normalized($0.front)) }) : [:]
            var added: [String: String] = [:]
            for card in validated.cards {
                owners[card.id] = name
                if checkTerms {
                    let key = Card.normalized(card.front)
                    if unchanged[card.id] != key { added[key] = card.front }
                }
            }
            let title = requireUniqueTitle ? Card.normalized(validated.title) : nil
            var duplicate: LibraryError?
            try scanSets(owners: &owners, excluding: original) { _, decoded in
                if !added.isEmpty, duplicate == nil, decoded.set.kind == .vocabulary {
                    for other in decoded.set.cards {
                        if let term = added[Card.normalized(other.front)] {
                            duplicate = .duplicateTerm(term, decoded.set.title)
                            break
                        }
                    }
                }
                if let title, Card.normalized(decoded.set.title) == title { throw LibraryError.duplicateTitle }
            }
            if let duplicate { throw duplicate }
            if !FileManager.default.fileExists(atPath: setsFolder.path(percentEncoded: false)) {
                try FileManager.default.createDirectory(at: setsFolder, withIntermediateDirectories: false)
            }
            try data.write(to: setFile(named: name), options: original == nil ? .withoutOverwriting : .atomic)
            return Entry(id: name, set: validated)
        }
    }

    /// The pre-deletion snapshot is independent of today's daily backup.
    public func delete(_ entry: Entry, settings: ReviewSettings) throws -> ReviewSettings {
        try coordinated {
            guard try readSettings() == settings else { throw SettingsError.changed }
            var owners: [CardID: String] = [:]
            try scanSets(owners: &owners, excluding: entry) { _, _ in }
            let snapshot = try snapshot(at: .now, calendar: .current, beforeDeletion: true)
            let file = setFile(named: entry.id)
            let archived = snapshot.appending(path: "sets").appending(path: file.lastPathComponent)
            let copy = try Data(contentsOf: archived)
            guard try SetFile.decode(copy).set == entry.set else { throw LibraryError.changed(entry.id) }
            var next = settings
            next.included.remove(entry.id)
            next.sorting.remove(entry.id)
            // Claim the file before comparing bytes, so a concurrent replacement cannot be removed.
            let manager = FileManager.default
            let pending = setsFolder.appending(path: ".\(UUID().uuidString).deleting")
            try manager.moveItem(at: file, to: pending)
            do {
                guard try Data(contentsOf: pending) == copy else { throw LibraryError.changed(entry.id) }
                try writeSettings(next, replacing: settings)
            } catch {
                try manager.moveItem(at: pending, to: file)
                throw error
            }
            try manager.removeItem(at: pending)
            return next
        }
    }

    private func decodeSet(named name: String) throws -> SetFile.Decoded {
        let file = setFile(named: name)
        try Self.checkedMetadata(for: file)
        return try SetFile.decode(Data(contentsOf: file))
    }

    /// Reads a set. Cards without an id get one, and the file is written back with the ids.
    public func readSet(named name: String) throws -> CardSet {
        try coordinated {
            let decoded = try decodeSet(named: name)
            if decoded.assignedIDs { try storeSet(decoded.set, named: name) }
            return decoded.set
        }
    }

    public func writeSet(_ set: CardSet, named name: String) throws {
        try coordinated {
            let file = setFile(named: name)
            if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
                try Self.checkedMetadata(for: file)
            }
            try storeSet(set, named: name)
        }
    }

    private func storeSet(_ set: CardSet, named name: String) throws {
        try SetFile.encode(set).write(to: setFile(named: name), options: .atomic)
    }

    // MARK: Progress

    /// Appends one event to this device's log. Never touches another device's log.
    public func append(_ event: ProgressEvent, createIfMissing: Bool = true) throws {
        try append([event], createIfMissing: createIfMissing)
    }

    /// One coordinated append for a submitted test or completed Match round.
    public func append(_ events: [ProgressEvent], createIfMissing: Bool = true) throws {
        guard !events.isEmpty else { return }
        try coordinated {
            try validateHeader()
            let fileManager = FileManager.default
            let path = ownLog.path(percentEncoded: false)
            if !fileManager.fileExists(atPath: path) {
                guard createIfMissing else { throw CocoaError(.fileReadNoSuchFile) }
                if !fileManager.fileExists(atPath: progressFolder.path(percentEncoded: false)) {
                    try fileManager.createDirectory(at: progressFolder, withIntermediateDirectories: false)
                }
                try Data().write(to: ownLog, options: .withoutOverwriting)
            }
            try Self.checkedMetadata(for: ownLog)
            let handle = try FileHandle(forUpdating: ownLog)
            defer { try? handle.close() }

            var line = events.reduce(into: Data()) { $0.append(ProgressLog.line(for: $1)) }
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
            try Self.checkedMetadata(for: file)
            logs[device] = ProgressLog.parse(try Data(contentsOf: file))
        }
        return ProgressLog.merge(logs)
    }
}
