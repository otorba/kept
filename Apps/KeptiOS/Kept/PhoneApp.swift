import KeptUI
import SwiftUI

@main
struct PhoneApp: App {
    @AppStorage("appearance") private var appearance = 0
    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark : nil)
                .tint(Palette.accent).foregroundStyle(Palette.textPrimary)
                .buttonStyle(.plain)
        }
    }
}

struct WelcomeView: View {
    let choose: (Bool) -> Void

    var body: some View {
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

    private func option(_ title: String, detail: String, create: Bool) -> some View {
        Button {
            choose(create)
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
