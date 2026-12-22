import KeptCore
import KeptUI
import SwiftUI

extension View {
    func panel(radius: CGFloat = 12, border: Color = Palette.border, fill: Color = Palette.surface) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        return background(fill, in: shape).overlay(shape.strokeBorder(border))
    }

    /// Space repeats a button that already has the default Return shortcut.
    func advancesOnSpace(_ action: @escaping () -> Void) -> some View {
        background {
            Button("", action: action).keyboardShortcut(.space, modifiers: []).opacity(0).accessibilityHidden(true)
        }
    }

    func header() -> some View {
        padding(.horizontal, compact ? 16 : 32).frame(height: 52)
            .overlay(alignment: .bottom) { if !compact { Palette.border.frame(height: 1) } }
    }
}

struct ActionStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(primary ? .semibold : .medium)
            .foregroundStyle(primary ? Color.white : Palette.textPrimary)
            .padding(.horizontal, 12).frame(minHeight: compact ? 44 : 32)
            .panel(radius: compact ? 22 : 8, border: primary ? Palette.accent : Palette.border,
                   fill: primary ? Palette.accent : Palette.surface)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension Level {
    var name: String { String(describing: self).capitalized }
    var color: Color {
        switch self {
        case .new: LevelPalette.new
        case .learning: LevelPalette.learning
        case .familiar: LevelPalette.familiar
        case .mastered: LevelPalette.mastered
        }
    }
}

struct StrengthBar: View {
    let stats: SetStats

    var body: some View {
        let levels = Level.allCases.filter { stats.counts[$0] != nil }
        GeometryReader { proxy in
            HStack(spacing: 2) {
                if levels.isEmpty { Capsule().fill(Palette.fill) }
                ForEach(levels, id: \.self) { level in
                    let width = proxy.size.width - CGFloat(levels.count - 1) * 2
                    Capsule().fill(level.color)
                        .frame(width: max(0, width) * CGFloat(stats.counts[level, default: 0]) / CGFloat(max(stats.active, 1)))
                }
            }
        }
        .frame(height: 7)
        .accessibilityElement()
        .accessibilityLabel(levels.map { "\(stats.counts[$0, default: 0]) \($0.name)" }.joined(separator: ", "))
    }
}

struct StrengthLegend: View {
    var stats: SetStats?

    var body: some View {
        HStack(spacing: compact ? 6 : 15) {
            ForEach(Level.allCases, id: \.self) { level in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2).fill(level.color).frame(width: 8, height: 8)
                    if let stats {
                        Text("\(stats.counts[level, default: 0])").fontWeight(.semibold)
                    }
                    Text(level.name).foregroundStyle(Palette.textSecondary)
                }
            }
        }
        .font(.system(size: compact ? 11 : 12)).minimumScaleFactor(0.75)
    }
}

extension View {
    func duplicateWarning(_ message: Binding<String?>, proceed: @escaping () -> Void) -> some View {
        alert("Repeated vocabulary", isPresented: Binding(get: { message.wrappedValue != nil },
              set: { if !$0 { message.wrappedValue = nil } })) {
            Button("Go back", role: .cancel) {}
            Button("Save anyway", action: proceed)
        } message: { Text(message.wrappedValue ?? "") }
    }

    func fileAlert(_ message: Binding<String?>) -> some View {
        alert("Kept", isPresented: Binding(get: { message.wrappedValue != nil },
                                           set: { if !$0 { message.wrappedValue = nil } })) {
            Button("OK") { message.wrappedValue = nil }
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

#if os(iOS)
let compact = true
#else
let compact = false
#endif

/// Stack controls vertically on the phone without changing focus or view identity.
@MainActor
func adaptiveStack<Content: View>(spacing: CGFloat = 12, @ViewBuilder content: () -> Content) -> some View {
    let layout = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
        : AnyLayout(HStackLayout(spacing: spacing))
    return layout { content() }
}

@MainActor
enum Clipboard {
    static var text: String {
        get {
            #if os(macOS)
            NSPasteboard.general.string(forType: .string) ?? ""
            #else
            UIPasteboard.general.string ?? ""
            #endif
        }
        set {
            #if os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(newValue, forType: .string)
            #else
            UIPasteboard.general.string = newValue
            #endif
        }
    }
}
