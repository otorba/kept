import SwiftUI

/// Color tokens from the design (`docs/design`). Each token has the light and the dark value of the
/// same role; the pairs come from the light screens and their "Dark" copies.
public enum Palette {
    // Backgrounds
    public static let window = Color(light: 0xFCFCFD, dark: 0x17181C)
    public static let sidebar = Color(light: 0xF1F2F5, dark: 0x272A31)
    public static let surface = Color(light: 0xFFFFFF, dark: 0x1E2025)
    public static let inset = Color(light: 0xF4F5F8, dark: 0x111215)
    public static let fill = Color(light: 0xEEF0F3, dark: 0x2A2C33)

    // Lines
    public static let border = Color(light: 0xE3E5EA, dark: 0x32353D)
    public static let borderStrong = Color(light: 0xDADDE4, dark: 0x3A3D46)
    public static let muted = Color(light: 0xCDD0D8, dark: 0x4A4E59)

    // Text
    public static let textPrimary = Color(light: 0x16181D, dark: 0xF2F3F5)
    public static let textEmphasis = Color(light: 0x40465A, dark: 0xC2C6D2)
    public static let textSecondary = Color(light: 0x5B6170, dark: 0xA3A8B5)

    // Accent
    public static let accent = Color(light: 0x3D4FD6, dark: 0x5566E8)
    public static let accentText = Color(light: 0x2F3EB8, dark: 0xAAB4FF)
    public static let accentSoft = Color(light: 0xECEEFC, dark: 0x252A4D)
    public static let accentSoftBorder = Color(light: 0xC5CBF5, dark: 0x4A5290)
    public static let sidebarSelection = Color(light: 0xE3E6FB, dark: 0x2B3160)

    // Due counts and "not yet" answers
    public static let warnText = Color(light: 0x9A4A0A, dark: 0xF2A65A)
    public static let warnSoft = Color(light: 0xFDF1E3, dark: 0x3A2A16)
    public static let warnStrong = Color(light: 0xB45309, dark: 0xE8892B)
}

/// Card level colors: the swatches and strength bars on the Set and Review screens.
public enum LevelPalette {
    public static let new = Color(light: 0xC9CDD6, dark: 0x4A4E59)
    public static let learning = Color(light: 0xE8892B, dark: 0xE8892B)
    public static let familiar = Color(light: 0x8D99EE, dark: 0x5566E8)
    public static let mastered = Color(light: 0x3D4FD6, dark: 0xAAB4FF)
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        #if os(macOS)
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(rgb: isDark ? dark : light)
        })
        #else
        self.init(uiColor: UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
        #endif
    }
}

#if os(macOS)
private extension NSColor {
    convenience init(rgb: UInt32) {
        self.init(srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}
#else
private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}
#endif
