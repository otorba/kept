import KeptCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class VaultSession {
    private let defaults: UserDefaults
    private let load: (URL, Bool, DeviceID) async throws -> Library
    private let key: String
    private var access: URL?
    private var pendingDownload: (url: URL, scoped: Bool)?
    private(set) var library: Library?
    var backupsRoot: URL?
    private(set) var loading = false
    var error: String?
    private(set) var reconnecting: String?

    static func unavailable(_ error: Error) -> Bool {
        if case Vault.OpenError.downloading = error { return true }
        let problem = error as NSError
        return error as? Vault.OpenError == .missingVaultFile || problem.domain == NSURLErrorDomain ||
            (problem.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError,
                NSFileReadUnknownError].contains(problem.code))
    }

    init(defaults: UserDefaults = .standard,
         load: @escaping (URL, Bool, DeviceID) async throws -> Library = Library.load) {
        self.load = load
        self.defaults = defaults
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["KEPT_UI_SESSION"] {
            key = "testVault." + id
            return
        }
        #endif
        key = "lastVault"
    }

    private func cancelDownload() {
        if let pendingDownload, pendingDownload.scoped {
            pendingDownload.url.stopAccessingSecurityScopedResource()
        }
        pendingDownload = nil
    }

    func close() {
        cancelDownload()
        reconnecting = nil
        defaults.removeObject(forKey: key)
        backupsRoot = nil
        library?.stopReminders()
        library = nil
        access?.stopAccessingSecurityScopedResource()
        access = nil
    }

    func resume() async {
        guard library == nil, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            #if DEBUG
            if let fixture = try await Library.uiTestVault() {
                remember(fixture)
                return
            }
            #endif
            if let pendingDownload {
                await open(pendingDownload.url, creating: false, resuming: true)
                return
            }
            guard let bookmark = defaults.data(forKey: key) else { return }
            var stale = false
            let url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI],
                              relativeTo: nil, bookmarkDataIsStale: &stale)
            await open(url, creating: false, resuming: true)
        } catch {
            if Self.unavailable(error) {
                reconnecting = error.localizedDescription
                return
            }
            reconnecting = nil
            self.error = error.localizedDescription
        }
    }

    func open(_ url: URL, creating: Bool, resuming: Bool = false) async {
        if !resuming {
            cancelDownload()
            reconnecting = nil
        }
        loading = true
        defer { loading = false }
        let retryingDownload = pendingDownload != nil
        let scoped = pendingDownload?.scoped ?? url.startAccessingSecurityScopedResource()
        pendingDownload = nil
        do {
            let loaded = try await load(url, creating, library?.vault.device ?? .local())
            remember(loaded)
            if scoped {
                access?.stopAccessingSecurityScopedResource()
                access = url
            }
            backupsRoot = nil
        } catch {
            // The picker grant must outlive downloads, even before we have a bookmark.
            let downloading = if case Vault.OpenError.downloading = error { true } else { false }
            if !creating, library == nil, backupsRoot == nil,
               downloading || (resuming && Self.unavailable(error)) {
                if downloading || retryingDownload {
                    pendingDownload = (url, scoped)
                } else if scoped {
                    url.stopAccessingSecurityScopedResource()
                }
                reconnecting = error.localizedDescription
                return
            }
            reconnecting = nil
            if !creating, library == nil, backupsRoot == nil,
               let copies = try? Vault.backups(in: url), !copies.isEmpty {
                backupsRoot = url
                if scoped { access = url }
            } else if scoped {
                url.stopAccessingSecurityScopedResource()
            }
            if !creating, error as? Vault.OpenError == .missingVaultFile {
                self.error = "Cannot read vault.json in “\(url.lastPathComponent)”. Select the folder containing vault.json and make sure it’s downloaded."
            } else {
                self.error = error.localizedDescription
            }
        }
    }

    private func remember(_ loaded: Library) {
        reconnecting = nil
        library?.stopReminders()
        library = loaded
        do {
            let data = try loaded.vault.root.bookmarkData()
            defaults.set(data, forKey: key)
        } catch {
            defaults.removeObject(forKey: key)
            self.error = "Kept opened this vault but could not remember it for next time. \(error.localizedDescription)"
        }
    }
}

struct ReconnectBanner: View {
    let message: String
    let close: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Text("Reconnecting to vault…").bold()
            Text(message).font(.caption).multilineTextAlignment(.center)
            Button("Open another vault", action: close).buttonStyle(.bordered)
        }
        .padding().frame(maxWidth: .infinity).background(.regularMaterial)
    }
}

struct RootView: View {
    @State private var session = VaultSession()
    #if os(iOS)
    @State private var picking = false
    @State private var creating = false
    #endif

    var body: some View {
        @Bindable var session = session
        Group {
            if let root = session.backupsRoot {
                BackupsView(root: root).environment(session)
            } else if let library = session.library {
                LibraryView(library: library, close: session.close)
                    .id(library.vault.root).environment(session)
            } else {
                WelcomeView(choose: choose)
                    .safeAreaInset(edge: .top) {
                        if let message = session.reconnecting {
                            ReconnectBanner(message: message, close: session.close)
                        }
                    }
            }
        }
        .disabled(session.loading)
        .overlay { if session.loading { ProgressView() } }
        .fileAlert($session.error)
        #if os(iOS)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): Task { await session.open(url, creating: creating) }
            case .failure(let error): session.error = error.localizedDescription
            }
        }
        #endif
        .task {
            #if DEBUG && os(macOS)
            if let style = ProcessInfo.processInfo.environment["KEPT_UI_APPEARANCE"] {
                NSApp.appearance = NSAppearance(named: style == "dark" ? .darkAqua : .aqua)
            }
            #endif
            await session.resume()
        }
        .task(id: session.reconnecting != nil) {
            while session.reconnecting != nil {
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
                guard session.reconnecting != nil else { return }
                await session.resume()
            }
        }
    }

    #if os(iOS)
    private func choose(creating: Bool) {
        self.creating = creating
        picking = true
    }
    #else
    private func choose(creating: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = creating
        panel.prompt = creating ? "Create vault" : "Open vault"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await session.open(url, creating: creating) }
    }
    #endif
}
