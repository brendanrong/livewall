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
        return decode(source, maxPixel: maxPixel)
    }

    /// Decode a still, upright, just big enough to cover `pixelSize` when
    /// it is aspect-filled. The image and the screen rarely share a shape,
    /// so sizing by the screen's long side alone leaves the cropped
    /// dimension short of pixels and the picture soft.
    static func loadImage(at url: URL, toFill pixelSize: CGSize) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        guard var width = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              var height = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0, pixelSize.width > 0, pixelSize.height > 0 else {
            return decode(source, maxPixel: max(pixelSize.width, pixelSize.height))
        }
        // EXIF orientations 5 to 8 are stored on their side.
        let orientation = (props?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        if (5...8).contains(orientation) { swap(&width, &height) }
        // Scale needed for the image to cover the screen, never above 1.
        let cover = min(1, max(Double(pixelSize.width) / width, Double(pixelSize.height) / height))
        return decode(source, maxPixel: CGFloat((max(width, height) * cover).rounded(.up)))
    }

    private static func decode(_ source: CGImageSource, maxPixel: CGFloat) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(maxPixel)),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
