import KeptCore
import KeptUI
import SwiftUI

struct BackupsView: View {
    let root: URL
    @Environment(VaultSession.self) private var session
    @State private var copies: [Vault.Backup]?
    @State private var selected: Vault.Backup?
    @State private var restoring = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Back", systemImage: "chevron.left") {
                    if session.library == nil { session.close() }
                    else { session.backupsRoot = nil }
                }
                .buttonStyle(ActionStyle()).keyboardShortcut(.cancelAction)
                Spacer()
                Text("Backups").font(.headline)
                Spacer()
            }.header()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(root.lastPathComponent).font(.title.bold())
                    Text("Restore settings, sets and study progress into a separate vault. Your current files stay in place. Backups exclude media.")
                        .foregroundStyle(Palette.textSecondary)
                    if let copies {
                        if copies.isEmpty {
                            ContentUnavailableView("No backups yet", systemImage: "clock.arrow.circlepath",
                                                   description: Text("Completed backups will appear here."))
                        }
                        ForEach(copies) { copy in
                            Button { selected = copy } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: copy.beforeDeletion ? "trash" : "calendar")
                                        .foregroundStyle(Palette.accentText).font(.title2)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(copy.beforeDeletion ? "Before deletion" : "Daily backup").bold()
                                        Text(copy.timestamp).foregroundStyle(Palette.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.counterclockwise").foregroundStyle(Palette.accentText)
                                }
                                .padding(18).panel(radius: 16).contentShape(Rectangle())
                            }
                        }
                    } else {
                        ProgressView()
                    }
                }
                .padding(compact ? 16 : 32).frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
        }
        .background(Palette.inset.ignoresSafeArea())
        .disabled(restoring)
        .overlay { if restoring { ProgressView() } }
        .task {
            do {
                let folder = root
                copies = try await Task.detached { try Vault.backups(in: folder) }.value
            } catch { self.error = error.localizedDescription }
        }
        .alert("Restore a copy?", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
               presenting: selected) { copy in
            Button("Cancel", role: .cancel) {}
            Button("Restore copy") { restore(copy) }
        } message: { copy in
            Text("Kept will open a new vault from \(copy.timestamp) in “\(root.lastPathComponent)”. Other devices will keep using the original vault.")
        }
        .fileAlert($error)
    }

    private func restore(_ copy: Vault.Backup) {
        restoring = true
        Task {
            defer { restoring = false }
            do {
                let device = session.library?.vault.device ?? .local()
                let vault = try await Task.detached { try copy.restore(device: device) }.value
                await session.open(vault.root, creating: false)
            } catch { self.error = error.localizedDescription }
        }
    }
}
