import CoreGraphics
import Foundation

/// A lightweight local sharpness measure over one region's pixels: the Tenengrad mean of
/// squared Sobel gradients on luminance (#208, #383).
///
/// The input is expected to be high-resolution, orientation-applied pixels of the region the
/// caller located; this type only measures what it is given. A region the Sobel kernel cannot
/// fit into reports nil rather than a meaningless number.
///
/// This is evidence, not a calibrated focus percentage or UI verdict: values are comparable
/// only between same-kind regions measured by the same scorer version.
public struct RegionSharpnessScorer: Sendable {
    /// The smallest pixel dimension that holds an interior pixel for a 3×3 Sobel kernel.
    public static let minimumEdge = 3

    /// Downsamples a region's luminance before scoring so a large region stays bounded.
    static let maximumSampledPixels = 512 * 512

    public init() {}

    /// Measures one region of an image, or nil when the region is outside the frame or too
    /// small to hold at least one 3×3 Sobel interior pixel.
    public func score(image: CGImage, region: NormalizedRegion) -> RegionSharpnessScore? {
        let imageSize = CGSize(width: image.width, height: image.height)
        guard let rect = region.pixelRect(in: imageSize) else { return nil }
        guard rect.width >= CGFloat(Self.minimumEdge), rect.height >= CGFloat(Self.minimumEdge)
        else { return nil }
        guard
            let sampled = Self.luminance(
                of: image, in: rect, maximum: Self.maximumSampledPixels)
        else { return nil }
        guard sampled.width >= Self.minimumEdge, sampled.height >= Self.minimumEdge else {
            return nil
        }

        var total = 0.0
        var count = 0
        let width = sampled.width
        let height = sampled.height
        sampled.values.withUnsafeBufferPointer { luma in
            for y in 1..<(height - 1) {
                let rowAbove = (y - 1) * width
                let row = y * width
                let rowBelow = (y + 1) * width
                for x in 1..<(width - 1) {
                    let topLeft = luma[rowAbove + x - 1]
                    let topMid = luma[rowAbove + x]
                    let topRight = luma[rowAbove + x + 1]
                    let midLeft = luma[row + x - 1]
                    let midRight = luma[row + x + 1]
                    let botLeft = luma[rowBelow + x - 1]
                    let botMid = luma[rowBelow + x]
                    let botRight = luma[rowBelow + x + 1]
                    let gx =
                        -topLeft + topRight
                        - 2 * midLeft + 2 * midRight
                        - botLeft + botRight
                    let gy =
                        -topLeft - 2 * topMid - topRight
                        + botLeft + 2 * botMid + botRight
                    total += gx * gx + gy * gy
                    count += 1
                }
            }
        }
        guard count > 0 else { return nil }
        return RegionSharpnessScore(
            tenengradMeanSquare: total / Double(count),
            sampledPixels: count,
            sampledWidth: width,
            sampledHeight: height)
    }

    /// Extracts the region's pixels as Rec.601 luminance, downsampling uniformly only when the
    /// region exceeds `maximum` pixels.
    private static func luminance(
        of image: CGImage, in rect: CGRect, maximum: Int
    ) -> (width: Int, height: Int, values: [Double])? {
        let scale = min(1, sqrt(Double(maximum) / Double(rect.width * rect.height)))
        let width = max(1, Int((Double(rect.width) * scale).rounded(.down)))
        let height = max(1, Int((Double(rect.height) * scale).rounded(.down)))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            if let cropped = image.cropping(to: rect) {
                context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
            } else {
                // CG draws with a bottom-left origin; the region's coordinates are top-left.
                context.draw(
                    image,
                    in: CGRect(
                        x: -Double(rect.minX) * scale,
                        y: -(Double(image.height) - Double(rect.maxY)) * scale,
                        width: Double(image.width) * scale, height: Double(image.height) * scale))
            }
            return true
        }
        guard drawn else { return nil }
        let pixelCount = width * height
        var values = [Double](repeating: 0, count: pixelCount)
        for index in 0..<pixelCount {
            let offset = index * 4
            let red = Double(pixels[offset])
            let green = Double(pixels[offset + 1])
            let blue = Double(pixels[offset + 2])
            values[index] = 0.299 * red + 0.587 * green + 0.114 * blue
        }
        return (width, height, values)
    }
}
