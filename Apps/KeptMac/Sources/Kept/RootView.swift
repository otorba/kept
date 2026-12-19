import KeptCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class VaultSession {
    private let defaults: UserDefaults
    private let key: String
    private var access: URL?
    private(set) var library: Library?
    var backupsRoot: URL?
    private(set) var loading = false
    var error: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["KEPT_UI_SESSION"] {
            key = "testVault." + id
            return
        }
        #endif
        key = "lastVault"
    }

    func close() {
        defaults.removeObject(forKey: key)
        backupsRoot = nil
        library = nil
        access?.stopAccessingSecurityScopedResource()
        access = nil
    }

    func resume() async {
        guard library == nil else { return }
        loading = true
        defer { loading = false }
        do {
            #if DEBUG
            if let fixture = try await Library.uiTestVault() {
                remember(fixture)
                return
            }
            #endif
            guard let bookmark = defaults.data(forKey: key) else { return }
            var stale = false
            let url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI],
                              relativeTo: nil, bookmarkDataIsStale: &stale)
            await open(url, creating: false)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func open(_ url: URL, creating: Bool) async {
        loading = true
        defer { loading = false }
        let scoped = url.startAccessingSecurityScopedResource()
        do {
            let loaded = try await Library.load(url, creating: creating, device: library?.vault.device ?? .local())
            remember(loaded)
            if scoped {
                access?.stopAccessingSecurityScopedResource()
                access = url
            }
            backupsRoot = nil
        } catch {
            if !creating, library == nil, backupsRoot == nil,
               let copies = try? Vault.backups(in: url), !copies.isEmpty {
                backupsRoot = url
                if scoped { access = url }
            } else if scoped {
                url.stopAccessingSecurityScopedResource()
            }
            self.error = error.localizedDescription
        }
    }

    private func remember(_ loaded: Library) {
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
