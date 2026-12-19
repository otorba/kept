import SwiftUI

/// Render the same mark used by Welcome at each macOS icon size.
@main
struct Icon {
    @MainActor static func main() throws {
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let size = CGFloat(points)
                let renderer = ImageRenderer(content: KeptMark(size: size * 0.82)
                    .frame(width: size, height: size).environment(\.colorScheme, .light))
                renderer.scale = CGFloat(scale)
                guard let image = renderer.cgImage,
                      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                else { throw CocoaError(.fileWriteUnknown) }
                let suffix = scale == 1 ? "" : "@2x"
                let path = ".build/Kept.iconset/icon_\(points)x\(points)\(suffix).png"
                try png.write(to: URL(fileURLWithPath: path))
            }
        }
    }
}
