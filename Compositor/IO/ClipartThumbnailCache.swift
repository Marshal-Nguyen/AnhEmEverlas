import AppKit
import CoreGraphics
import Foundation
import ImageIO

/// Thread-safe, memory-bounded async thumbnail decoder (`CGImageSourceCreateThumbnailAtIndex`)
/// so visual grids with 850+ dog breeds or 711 Lark previews scroll smoothly with zero main-thread I/O.
final class ClipartThumbnailCache: @unchecked Sendable {
    static let shared = ClipartThumbnailCache()

    private let cache = NSCache<NSString, NSImage>()
    private let semaphore = DispatchSemaphore(value: 4)

    private init() {
        cache.countLimit = 600
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    func cachedImage(for url: URL, maxPixel: Int = 112) -> NSImage? {
        cache.object(forKey: key(url, maxPixel))
    }

    func thumbnail(for url: URL, maxPixel: Int = 112) async -> NSImage? {
        let k = key(url, maxPixel)
        if let hit = cache.object(forKey: k) { return hit }
        return await Task.detached(priority: .utility) { [weak self] () -> NSImage? in
            guard let self else { return nil }
            self.semaphore.wait()
            defer { self.semaphore.signal() }
            if let hit = self.cache.object(forKey: k) { return hit }
            guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
                return nil
            }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
                return nil
            }
            let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            let cost = cg.width * cg.height * 4
            self.cache.setObject(img, forKey: k, cost: cost)
            return img
        }.value
    }

    private func key(_ url: URL, _ maxPixel: Int) -> NSString {
        "\(maxPixel):\(url.path)" as NSString
    }
}
