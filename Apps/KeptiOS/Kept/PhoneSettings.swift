import KeptCore
import KeptUI
import SwiftUI

struct PhoneSettings: View {
    @Environment(VaultSession.self) private var session
    let library: Library
    let review: () -> Void
    let showImport: () -> Void
    let close: () -> Void
    @AppStorage("appearance") private var appearance = 0

    var body: some View {
        NavigationStack {
            List {
                Section("Review") {
                    Button(action: review) {
                        LabeledContent("Review settings", value: "\(library.settings.target)%")
                            .contentShape(Rectangle())
                    }
                    LabeledContent("Reviews each day", value: "\(library.settings.reviews)")
                    LabeledContent("New cards each day", value: "\(library.settings.newCards)")
                    LabeledContent("Sets in Review", value: "\(library.settings.included.count) of \(library.entries.count)")
                }
                Section("Vault") {
                    LabeledContent("Current vault", value: library.vault.root.lastPathComponent)
                    Button("Backups", systemImage: "clock.arrow.circlepath") { session.backupsRoot = library.vault.root }
                    Button("Open another vault", systemImage: "folder", action: close)
                    Button(action: showImport) { Label("Import JSON or text", systemImage: "square.and.arrow.down") }
                }
                SoundSettings()
                Section("Appearance") {
                    Picker("Theme", selection: $appearance) {
                        Text("Same as the iPhone").tag(0)
                        Text("Light").tag(1)
                        Text("Dark").tag(2)
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }
}
