import KeptUI
import SwiftUI

struct WelcomeView: View {
    let choose: (Bool) -> Void

    var body: some View {
        VStack(spacing: 36) {
            VStack(spacing: 16) {
                KeptMark(size: 96)
                Text("Kept").font(.system(size: 44, weight: .bold)).tracking(-1.3).foregroundStyle(Palette.textPrimary)
                Text("Your cards and your progress stay in a folder that you choose.")
                    .font(.system(size: 16)).frame(maxWidth: 390)
            }
            HStack(spacing: 14) {
                option("Create a new vault", "Choose an empty folder. Kept puts your sets and your progress in it.", create: true)
                option("Open a vault", "Choose a folder that already has a vault, for example from your iPhone.", create: false)
            }
            .frame(width: 680)
            Text("The folder can be in Google Drive, iCloud Drive, Dropbox, or on this Mac only. You can move the vault later.")
                .frame(maxWidth: 500)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Palette.textSecondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.inset.ignoresSafeArea())
    }

    private func option(_ title: String, _ detail: String, create: Bool) -> some View {
        Button { choose(create) } label: {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: create ? "folder.badge.plus" : "folder")
                    .font(.system(size: 18)).foregroundStyle(Palette.accentText)
                    .frame(width: 36, height: 36)
                    .background(create ? Palette.accentSoft : Palette.sidebar, in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    Text(detail).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(22)
            .frame(maxWidth: .infinity, minHeight: 156, alignment: .topLeading)
            .panel(radius: 16, border: create ? Palette.accent : Palette.border)
        }
    }
}
