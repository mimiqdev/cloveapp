import CloveCore
import CloveImaging
import CoreGraphics
import Foundation
import ImageIO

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
}

/// Main-actor cache of delta-oriented bitmaps keyed by source `CGImage` identity and delta
/// orientation so SwiftUI redraws reuse identical `CGImage` instances without re-decoding RAWs.
@MainActor
private final class OrientedImageCache {
    static let shared = OrientedImageCache()

    private final class Entry {
        let source: CGImage
        let delta: PhotoOrientation
        let oriented: CGImage

        init(source: CGImage, delta: PhotoOrientation, oriented: CGImage) {
            self.source = source
            self.delta = delta
            self.oriented = oriented
        }
    }

    private let thumbnailCache: NSCache<NSNumber, Entry> = {
        let cache = NSCache<NSNumber, Entry>()
        cache.countLimit = 160
        return cache
    }()

    private let detailCache: NSCache<NSNumber, Entry> = {
        let cache = NSCache<NSNumber, Entry>()
        cache.countLimit = 4
        return cache
    }()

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
        let cache = max(source.width, source.height) <= 900 ? thumbnailCache : detailCache
        let key = NSNumber(value: ObjectIdentifier(source).hashValue)
        if let entry = cache.object(forKey: key), entry.source === source, entry.delta == delta {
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
        cache.setObject(Entry(source: source, delta: delta, oriented: transformed), forKey: key)
        return transformed
    }
}
