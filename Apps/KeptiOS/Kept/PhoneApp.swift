import KeptCore
import KeptUI
import SwiftUI
import UniformTypeIdentifiers

@main
struct PhoneApp: App {
    @AppStorage("appearance") private var appearance = 0
    var body: some Scene {
        WindowGroup {
            PhoneRoot()
                .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark : nil)
                .tint(Palette.accent).foregroundStyle(Palette.textPrimary)
                .buttonStyle(.plain)
        }
    }
}

private struct PhoneRoot: View {
    @State private var library: Library?
    @State private var picking = false
    @State private var creating = false
    @State private var loading = false
    @State private var error: String?
    @State private var access: URL?

    var body: some View {
        Group {
            if let library {
                LibraryView(library: library) {
                    self.library = nil
                    access?.stopAccessingSecurityScopedResource()
                    access = nil
                }
            } else {
                VStack(spacing: 20) {
                    Spacer()
                    KeptMark(size: 90)
                    Text("Kept").font(.largeTitle.bold())
                    Text("Your cards and your progress stay in a folder that you choose.")
                        .foregroundStyle(Palette.textSecondary).multilineTextAlignment(.center)
                    Spacer()
                    option("Open a vault", detail: "Choose the folder that your Mac uses", create: false)
                    option("Create a new vault", detail: "Choose an empty folder", create: true)
                    Text("The folder picker shows each cloud service that is in the Files app.")
                        .font(.footnote).foregroundStyle(Palette.textSecondary).multilineTextAlignment(.center)
                    Spacer()
                }
                .padding(22).background(Palette.inset.ignoresSafeArea())
            }
        }
        .overlay { if loading { ProgressView() } }.disabled(loading)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            Task {
                loading = true
                defer { loading = false }
                do {
                    let url = try result.get()
                    if url.startAccessingSecurityScopedResource() { access = url }
                    library = try await Library.load(url, creating: creating, device: .local())
                } catch {
                    access?.stopAccessingSecurityScopedResource()
                    access = nil
                    self.error = error.localizedDescription
                }
            }
        }
        .fileAlert($error)
        #if DEBUG
        .task {
            do { if let testLibrary = try await Library.uiTestVault() { library = testLibrary } }
            catch { self.error = error.localizedDescription }
        }
        #endif
    }

    private func option(_ title: String, detail: String, create: Bool) -> some View {
        Button {
            creating = create
            picking = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: create ? "folder.badge.plus" : "folder")
                    .foregroundStyle(Palette.accentText).frame(width: 40, height: 40)
                    .background(Palette.accentSoft, in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(Palette.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Palette.textSecondary)
            }
            .padding(16).panel(radius: 16, border: create ? Palette.border : Palette.accent)
        }
    }
}
