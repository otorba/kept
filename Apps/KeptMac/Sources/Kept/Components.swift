import KeptCore
import KeptUI
import SwiftUI

extension View {
    func panel(radius: CGFloat = 12, border: Color = Palette.border, fill: Color = Palette.surface) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        return background(fill, in: shape).overlay(shape.strokeBorder(border))
    }

    func header() -> some View {
        padding(.horizontal, 32).frame(height: 52)
            .overlay(alignment: .bottom) { Palette.border.frame(height: 1) }
    }
}

struct ActionStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(primary ? .semibold : .medium)
            .foregroundStyle(primary ? Color.white : Palette.textPrimary)
            .padding(.horizontal, 12).frame(height: 32)
            .panel(radius: 8, border: primary ? Palette.accent : Palette.border,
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
        HStack(spacing: 15) {
            ForEach(Level.allCases, id: \.self) { level in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(level.color).frame(width: 8, height: 8)
                    if let stats {
                        Text("\(stats.counts[level, default: 0])").fontWeight(.semibold)
                    }
                    Text(level.name).foregroundStyle(Palette.textSecondary)
                }
            }
        }
        .font(.system(size: 12))
    }
}
