import KeptCore
import KeptUI
import SwiftUI

@main
struct KeptApp: App {
    var body: some Scene {
        Window("Kept", id: "kept") {
            RootView()
                .frame(minWidth: 930, minHeight: 650)
                .foregroundStyle(Palette.textPrimary)
                .tint(Palette.accent)
                .buttonStyle(.plain)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 810)
    }
}

private struct RootView: View {
    @State private var library: Library?
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        Group {
            if let library {
                LibraryView(library: library) { self.library = nil }
            } else {
                WelcomeView(choose: choose)
            }
        }
        .disabled(loading)
        .overlay {
            if loading { ProgressView().padding(20).background(.regularMaterial, in: .rect(cornerRadius: 16)) }
        }
        .fileAlert($error)
        #if DEBUG
        .task {
            if let style = ProcessInfo.processInfo.environment["KEPT_UI_APPEARANCE"] {
                NSApp.appearance = NSAppearance(named: style == "dark" ? .darkAqua : .aqua)
            }
            do { if let testLibrary = try await Library.uiTestVault() { library = testLibrary } }
            catch { self.error = error.localizedDescription }
        }
        #endif
    }

    private func choose(creating: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = creating
        panel.prompt = creating ? "Create vault" : "Open vault"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loading = true
        Task {
            defer { loading = false }
            do {
                library = try await Library.load(url, creating: creating, device: .local())
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
