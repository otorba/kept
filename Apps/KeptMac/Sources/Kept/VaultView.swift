import KeptCore
import KeptUI
import SwiftUI

struct VaultView: View {
    @Environment(VaultSession.self) private var session
    let library: Library
    let close: () -> Void
    @State private var logs: [String: VaultFiles.Stamp] = [:]
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        VStack(spacing: 0) {
            HStack { Text("Vault").font(.headline); Spacer() }.header()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(library.vault.root.lastPathComponent, systemImage: "folder").font(.title.bold())
                        Text(library.vault.root.path(percentEncoded: false)).textSelection(.enabled)
                        Text("All sets and progress are files in this folder.").foregroundStyle(Palette.textSecondary)
                        HStack {
                            Button("Show in Finder") { NSWorkspace.shared.open(library.vault.root) }
                            Button("Backups") { session.backupsRoot = library.vault.root }
                            Button("Move vault", action: move)
                            Button("Open another vault", action: close)
                        }.buttonStyle(ActionStyle())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(20).panel()
                    VStack(alignment: .leading, spacing: 12) {
                        Text("What is in the folder").bold()
                        line("vault.json", "Vault format and shared settings")
                        line("sets/", library.entries.count == 1 ? "1 set" : "\(library.entries.count) sets")
                        line("progress/", logs.count == 1 ? "1 device log" : "\(logs.count) device logs")
                        line("media/", "Images and audio")
                        line("backups/", "Daily copies of sets and progress")
                    }
                    .padding(20).panel()
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Devices that use this vault").bold()
                        ForEach(logs.keys.sorted(), id: \.self) { name in
                            let device = name == library.vault.ownLog.lastPathComponent ? "This Mac" : name
                            line(device, logs[name]?.modified?.formatted(.relative(presentation: .named)) ?? "")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(20).panel()
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Safety").bold()
                        Toggle("Daily backup", isOn: Binding(get: { library.settings.backupsEnabled },
                                                             set: updateBackups))
                        Text("Keep the last 14 daily copies in the backups folder.").foregroundStyle(Palette.textSecondary)
                        Label("Study stops when the vault is unavailable.", systemImage: "exclamationmark.triangle")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(20).panel()
                }
                .padding(32).frame(maxWidth: 960)
            }
        }
        .task {
            do {
                let vault = library.vault
                logs = try await Task.detached { try VaultFiles(vault).logs }.value
            } catch { self.error = error.localizedDescription }
        }
        .disabled(saving).fileAlert($error)
    }

    private func line(_ name: String, _ detail: String) -> some View {
        HStack {
            Text(name).font(.system(.body, design: .monospaced))
            Spacer()
            Text(detail).foregroundStyle(Palette.textSecondary)
        }
    }

    private func updateBackups(_ value: Bool) {
        saving = true
        Task {
            defer { saving = false }
            do {
                var next = library.settings
                next.backupsEnabled = value
                try await library.update(next)
            } catch { self.error = error.localizedDescription }
        }
    }

    private func move() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        picker.prompt = "Move vault here"
        picker.message = "Choose a destination for the entire vault folder, including backups and media."
        guard picker.runModal() == .OK, let parent = picker.url else { return }
        let source = library.vault.root
        let destination = parent.appending(path: source.lastPathComponent, directoryHint: .isDirectory)
        saving = true
        Task {
            defer { saving = false }
            do {
                try await Task.detached { try FileManager.default.moveItem(at: source, to: destination) }.value
                close()
                await session.open(destination, creating: false)
            } catch { self.error = error.localizedDescription }
        }
    }
}
