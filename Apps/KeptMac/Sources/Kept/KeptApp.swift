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
        Settings {
            Form { SoundSettings() }.formStyle(.grouped).frame(width: 420).fixedSize()
        }
    }
}
