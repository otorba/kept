import SwiftUI

/// The card and check in the Welcome and Sidebar artboards.
public struct KeptMark: View {
    private let size: CGFloat

    public init(size: CGFloat) { self.size = size }

    public var body: some View {
        Canvas { context, bounds in
            context.scaleBy(x: bounds.width / 100, y: bounds.height / 100)
            context.fill(Path(roundedRect: CGRect(x: 31, y: 17, width: 38, height: 6), cornerRadius: 3),
                         with: .color(.white.opacity(0.5)))
            context.fill(Path(roundedRect: CGRect(x: 20, y: 28, width: 60, height: 48), cornerRadius: 12),
                         with: .color(.white))
            var check = Path()
            check.move(to: CGPoint(x: 37, y: 53))
            check.addLine(to: CGPoint(x: 46, y: 62))
            check.addLine(to: CGPoint(x: 64, y: 42))
            context.stroke(check, with: .color(Palette.accent),
                           style: StrokeStyle(lineWidth: 7.5, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .background(Palette.accent, in: .rect(cornerRadius: size * 0.225))
        .accessibilityHidden(true)
    }
}
