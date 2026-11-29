import CloveCore
import CloveImaging
import CoreGraphics
import Foundation
import ImageIO
import UIKit

extension PhotoOrientation {
    /// ImageIO representation corresponding to this EXIF orientation tag (`1...8`).
    var cgOrientation: CGImagePropertyOrientation {
        CGImagePropertyOrientation(rawValue: UInt32(rawValue)) ?? .up
    }
}

/// Pairs a photo's scan-time EXIF baseline orientation with its effective display orientation
/// so pixels, full-resolution pixel dimensions, and normalized focus regions transform once.
struct PhotoDisplayOrientation: Hashable, Sendable {
    let base: PhotoOrientation
    let effective: PhotoOrientation

    static let identity = PhotoDisplayOrientation(base: .up, effective: .up)

    init(base: PhotoOrientation = .up, effective: PhotoOrientation = .up) {
        self.base = base
        self.effective = effective
    }

    init(photo: GridPhoto) {
        self.base = photo.exifOrientation
        self.effective = PhotoOrientation.effective(
            override: photo.marks.orientation,
            exifBase: photo.exifOrientation)
    }

    var needsTransform: Bool { base != effective }

    var delta: PhotoOrientation {
        let deltaCG = ImageOrientationTransform.deltaOrientation(
            from: base.cgOrientation,
            to: effective.cgOrientation)
        return PhotoOrientation(rawValue: Int(deltaCG.rawValue)) ?? .up
    }

    func transformedSize(_ size: CGSize) -> CGSize {
        ImageOrientationTransform.transformedSize(
            size,
            from: base.cgOrientation,
            to: effective.cgOrientation)
    }

    func transformedRegion(_ region: NormalizedRegion) -> NormalizedRegion {
        region.transformed(from: base.cgOrientation, to: effective.cgOrientation)
    }

    @MainActor
    func orientedImage(_ image: CGImage) -> CGImage {
        guard needsTransform else { return image }
        return OrientedImageCache.shared.image(for: image, from: base, to: effective)
    }

    @MainActor
    static func clearCache() {
        OrientedImageCache.shared.clear()
    }

    @MainActor
    static var detailCacheByteBudget: Int { OrientedImageCache.detailByteBudget }

    @MainActor
    static var detailCacheEntryCountForTesting: Int {
        OrientedImageCache.shared.detailEntryCount
    }

    @MainActor
    static var detailCacheTotalBytesForTesting: Int {
        OrientedImageCache.shared.detailTotalBytes
    }
}

/// Main-actor cache of delta-oriented bitmaps keyed by source `CGImage` identity and delta
/// orientation so SwiftUI redraws reuse identical `CGImage` instances without re-decoding RAWs.
@MainActor
private final class OrientedImageCache {
    static let shared = OrientedImageCache()
    static let detailByteBudget = 32 * 1024 * 1024
    static let thumbnailByteBudget = 32 * 1024 * 1024
    static let thumbnailCountLimit = 160

    private final class Entry {
        let source: CGImage
        let delta: PhotoOrientation
        let oriented: CGImage
        let cost: Int

        init(source: CGImage, delta: PhotoOrientation, oriented: CGImage, cost: Int) {
            self.source = source
            self.delta = delta
            self.oriented = oriented
            self.cost = cost
        }
    }

    private let thumbnailCache: NSCache<NSNumber, Entry> = {
        let cache = NSCache<NSNumber, Entry>()
        cache.countLimit = thumbnailCountLimit
        cache.totalCostLimit = thumbnailByteBudget
        return cache
    }()

    /// Least-recently-used order: index 0 is oldest; end is most recently used.
    private var detailEntries: [Entry] = []
    private(set) var detailTotalBytes = 0
    private var memoryWarningObserver: (any NSObjectProtocol)?

    var detailEntryCount: Int { detailEntries.count }

    private init() {
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.clear()
            }
        }
    }

    func clear() {
        thumbnailCache.removeAllObjects()
        detailEntries.removeAll()
        detailTotalBytes = 0
    }

    func image(
        for source: CGImage, from base: PhotoOrientation, to effective: PhotoOrientation
    ) -> CGImage {
        let deltaCG = ImageOrientationTransform.deltaOrientation(
            from: base.cgOrientation,
            to: effective.cgOrientation)
        guard deltaCG != .up,
            let delta = PhotoOrientation(rawValue: Int(deltaCG.rawValue))
        else {
            return source
        }

        let isThumbnail = max(source.width, source.height) <= 900
        if isThumbnail {
            let key = NSNumber(value: ObjectIdentifier(source).hashValue)
            if let entry = thumbnailCache.object(forKey: key), entry.source === source,
                entry.delta == delta
            {
                return entry.oriented
            }
            guard
                let transformed = ImageOrientationTransform.transform(
                    source,
                    from: base.cgOrientation,
                    to: effective.cgOrientation)
            else {
                return source
            }
            let cost = Self.pixelByteCost(of: source) + Self.pixelByteCost(of: transformed)
            thumbnailCache.setObject(
                Entry(source: source, delta: delta, oriented: transformed, cost: cost),
                forKey: key,
                cost: cost)
            return transformed
        }

        if let hitIndex = detailEntries.firstIndex(where: {
            $0.source === source && $0.delta == delta
        }) {
            let entry = detailEntries.remove(at: hitIndex)
            detailEntries.append(entry)
            return entry.oriented
        }

        guard
            let transformed = ImageOrientationTransform.transform(
                source,
                from: base.cgOrientation,
                to: effective.cgOrientation)
        else {
            return source
        }

        let cost = Self.pixelByteCost(of: source) + Self.pixelByteCost(of: transformed)
        // Drop any stale angle for the same source before enforcing the LRU byte budget.
        for index in detailEntries.indices.reversed() where detailEntries[index].source === source {
            let removed = detailEntries.remove(at: index)
            detailTotalBytes -= removed.cost
        }
        // Keep total detail pixels within the byte budget, retaining at most one oversized
        // full-resolution render when a single image exceeds the budget.
        while !detailEntries.isEmpty, detailTotalBytes + cost > Self.detailByteBudget {
            let evicted = detailEntries.removeFirst()
            detailTotalBytes -= evicted.cost
        }
        let entry = Entry(source: source, delta: delta, oriented: transformed, cost: cost)
        detailEntries.append(entry)
        detailTotalBytes += cost
        return transformed
    }

    private static func pixelByteCost(of image: CGImage) -> Int {
        max(image.bytesPerRow * image.height, 1)
    }
}
