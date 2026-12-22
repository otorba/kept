import KeptUI
import SwiftUI

/// Confetti over the next screen when a session ends. It never blocks input.
struct Celebration: View {
    static let duration = 2.8
    let start: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pieces = (0..<90).map { _ in Piece() }

    private struct Piece {
        let x = Double.random(in: 0...1), drift = Double.random(in: -0.12...0.12)
        let delay = Double.random(in: 0...0.5), speed = Double.random(in: 0.55...0.95)
        let spin = Double.random(in: -9...9), size = Double.random(in: 7...12)
        let color = [Palette.accent, Palette.warnStrong, LevelPalette.familiar, LevelPalette.learning, .green, .pink].randomElement()!
    }

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    let elapsed = timeline.date.timeIntervalSince(start)
                    for piece in pieces {
                        let age = elapsed - piece.delay
                        guard age > 0 else { continue }
                        var layer = context
                        layer.opacity = max(0, min(1, (Self.duration - elapsed) / 0.6))
                        layer.translateBy(x: (piece.x + piece.drift * age) * size.width,
                                          y: age * piece.speed * size.height * 0.75 - 20)
                        layer.rotate(by: .radians(piece.spin * age))
                        layer.fill(Path(CGRect(x: -piece.size / 2, y: -piece.size / 4, width: piece.size, height: piece.size / 2)),
                                   with: .color(piece.color))
                    }
                }
            }
            .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}
