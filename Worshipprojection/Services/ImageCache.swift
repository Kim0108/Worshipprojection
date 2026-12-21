import SwiftUI
import UIKit
import ImageIO

/// Decodes image files once, downsampled to the size they are shown at,
/// and caches the result. Views must never read or decode image files
/// inside `body`: SwiftUI re-evaluates bodies far more often than the
/// image changes, and a full-resolution decode on the main thread is
/// what made background/slide switches stutter.
enum ImageCache {
    private static let cache = NSCache<NSString, UIImage>()

    private static func key(url: URL, maxPixelSize: Int) -> NSString {
        "\(url.path)#\(maxPixelSize)" as NSString
    }

    static func cachedImage(url: URL, maxPixelSize: Int) -> UIImage? {
        cache.object(forKey: key(url: url, maxPixelSize: maxPixelSize))
    }

    /// Loads (and caches) a downsampled copy. Safe to call off the main
    /// thread; decoding happens on the caller's executor.
    static func loadImage(url: URL, maxPixelSize: Int) -> UIImage? {
        if let cached = cachedImage(url: url, maxPixelSize: maxPixelSize) {
            return cached
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let image = UIImage(cgImage: cgImage)
        cache.setObject(image, forKey: key(url: url, maxPixelSize: maxPixelSize),
                        cost: cgImage.width * cgImage.height * 4)
        return image
    }
}

/// Shows an image file through `ImageCache`: cache hits render
/// immediately, misses decode off the main thread and fade in.
struct CachedFileImage: View {
    let url: URL
    var maxPixelSize: Int = 2560
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                Color.clear
            }
        }
        .task(id: url) {
            if let cached = ImageCache.cachedImage(url: url, maxPixelSize: maxPixelSize) {
                image = cached
                return
            }
            let loaded = await Task.detached(priority: .userInitiated) {
                ImageCache.loadImage(url: url, maxPixelSize: maxPixelSize)
            }.value
            if !Task.isCancelled {
                image = loaded
            }
        }
    }
}
