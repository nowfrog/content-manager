import ImageIO
import OSLog
import SwiftUI
import UIKit

/// A 2:3 cover, or with `fitting` the whole image in its own proportions, as large as fits
/// that size. Without an image (or if its file is missing) it shows a grey tile with title and subtitle.
struct CoverImage: View {
    let fileName: String?
    let title: String
    let subtitle: String
    let thumbnail: Bool
    let fitting: CGSize?

    @State private var loaded: (url: URL, image: UIImage)?

    init(fileName: String?, title: String, subtitle: String, thumbnail: Bool, fitting: CGSize? = nil) {
        self.fileName = fileName
        self.title = title
        self.subtitle = subtitle
        self.thumbnail = thumbnail
        self.fitting = fitting
    }

    private var url: URL? {
        fileName.flatMap { CoverStore.shared.url(for: $0, thumbnail: thumbnail) }
    }

    /// The cover as already decoded for a screen, if it still is in memory.
    static func cachedImage(fileName: String, thumbnail: Bool) -> UIImage? {
        CoverStore.shared.url(for: fileName, thumbnail: thumbnail).flatMap { CoverCache.shared.image(for: $0) }
    }

    private var image: UIImage? {
        guard let url else { return nil }
        if let cached = CoverCache.shared.image(for: url) { return cached }
        return loaded?.url == url ? loaded?.image : nil
    }

    private var aspectRatio: CGFloat {
        guard fitting != nil, let size = image?.size, size.height > 0 else { return 2.0 / 3.0 }
        return size.width / size.height
    }

    var body: some View {
        Color.clear
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    placeholder
                }
            }
            // `clipped()` only clips the drawing: a filled image would still take the taps of
            // the covers beside it, so the overlay takes none and the box itself is the target.
            .allowsHitTesting(false)
            .clipped()
            .contentShape(.rect)
            // A width, not a maximum height: in a scroll view the height on offer is unlimited,
            // so only the width can keep a tall image inside the size.
            .frame(width: fitting.map { min($0.width, $0.height * aspectRatio) })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(subtitle.isEmpty ? title : "\(title), \(subtitle)")
            .accessibilityAddTraits(.isImage)
            .task(id: url) { await load() }
    }

    private var placeholder: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.bold())
                .lineLimit(4)
            Spacer(minLength: 0)
            Text(subtitle)
                .font(.caption)
                .lineLimit(2)
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(.primary)
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color(.systemGray4))
    }

    private func load() async {
        guard let url else { return }
        // Hold the image in view state: the cache may evict it at any time.
        if let cached = CoverCache.shared.image(for: url) {
            loaded = (url, cached)
            return
        }
        let maxPixelSize = thumbnail ? CoverStore.thumbnailPixelSize : CoverStore.maxPixelSize
        let image = await Task.detached(priority: .userInitiated) {
            CoverLoader.load(url, maxPixelSize: maxPixelSize)
        }.value
        guard let image else { return }
        CoverCache.shared.insert(image, for: url)
        // `task(id: url)` cancels this task when the URL changes: a late result must not replace the newer one.
        guard !Task.isCancelled else { return }
        loaded = (url, image)
    }
}

/// Reads and decodes a cover file; safe to call off the main actor.
enum CoverLoader {
    private static let logger = Logger(subsystem: "com.nowfrog.contentmanager", category: "covers")

    static func load(_ url: URL, maxPixelSize: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = thumbnail(of: source, maxPixelSize: maxPixelSize)
        else {
            logger.error("Cover file missing or unreadable: \(url.lastPathComponent, privacy: .public)")
            return nil
        }
        return image
    }

    /// Decodes image data that is not stored yet; nil if it is not an image.
    static func preview(_ data: Data, maxPixelSize: Int) -> UIImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { thumbnail(of: $0, maxPixelSize: maxPixelSize) }
    }

    private static func thumbnail(of source: CGImageSource, maxPixelSize: Int) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
            // Decode here, not on the main thread at first draw.
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

/// Decoded covers in memory. File names are unique per saved image, so entries never go stale.
private final class CoverCache: @unchecked Sendable {
    static let shared = CoverCache()

    // NSCache is thread-safe, which is what makes this class Sendable.
    private let cache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    func image(for url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    func insert(_ image: UIImage, for url: URL) {
        // The cost is the size of the decoded bitmap.
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        cache.setObject(image, forKey: url as NSURL, cost: cost)
    }
}
