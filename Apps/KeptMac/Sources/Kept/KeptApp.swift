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
            } catch Vault.OpenError.missingVaultFile {
                error = "Cannot read vault.json. Choose the folder that contains your vault."
            } catch Vault.OpenError.unknownFormat {
                error = "Kept cannot open this version of vault.json."
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

extension View {
    func fileAlert(_ message: Binding<String?>) -> some View {
        alert("Kept", isPresented: Binding(get: { message.wrappedValue != nil },
                                           set: { if !$0 { message.wrappedValue = nil } })) {
            Button("OK") { message.wrappedValue = nil }
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
