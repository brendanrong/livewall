import Cocoa
import ImageIO

/// The file types LiveWall can put on the desktop, and how to load a still.
enum WallpaperMedia {
    static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "webp"]
    static let allExtensions = videoExtensions.union(imageExtensions)

    static func isImage(_ url: URL) -> Bool {
        imageExtensions.contains(url.pathExtension.lowercased())
    }

    /// Decode a still, upright, no bigger than `maxPixel` on its long side.
    /// A 4K image shown on a small display or in a tile doesn't need all
    /// of its pixels held in memory.
    static func loadImage(at url: URL, maxPixel: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(maxPixel)),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
