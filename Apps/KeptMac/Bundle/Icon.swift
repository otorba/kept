import SwiftUI

/// Render the Welcome mark with a full-bleed iPhone background or Mac icon margins.
@main
struct Icon {
    @MainActor static func main() throws {
        if let output = CommandLine.arguments.dropFirst().first {
            let renderer = ImageRenderer(content: KeptMark(size: 1024)
                .background(Palette.accent).environment(\.colorScheme, .light))
            renderer.isOpaque = true
            try write(renderer, to: output)
            return
        }
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let size = CGFloat(points)
                let renderer = ImageRenderer(content: KeptMark(size: size * 0.82)
                    .frame(width: size, height: size).environment(\.colorScheme, .light))
                renderer.scale = CGFloat(scale)
                let suffix = scale == 1 ? "" : "@2x"
                let path = ".build/Kept.iconset/icon_\(points)x\(points)\(suffix).png"
                try write(renderer, to: path)
            }
        }
    }

    @MainActor private static func write(_ renderer: ImageRenderer<some View>, to path: String) throws {
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: URL(fileURLWithPath: path))
    }
}
