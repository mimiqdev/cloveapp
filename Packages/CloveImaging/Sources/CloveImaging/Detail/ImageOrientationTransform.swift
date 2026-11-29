import CoreGraphics
import CoreImage
import ImageIO

/// Pure dihedral-group (`D4`) transforms for already-oriented pixels, sizes, and coordinates.
///
/// Images delivered by `ThumbnailExtractor` and `DetailRenderer` already have their EXIF base
/// orientation applied. When a user overrides the orientation in Clove, this helper computes the
/// single display-to-display delta `M(effective) * M(base)^(-1)` so previews, full-resolution
/// renders, and focus-region overlays rotate immediately without re-decoding source files.
public enum ImageOrientationTransform: Sendable {
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static let highPrecisionContext = CIContext(options: [
        .cacheIntermediates: false,
        .workingFormat: CIFormat.RGBAf.rawValue,
    ])

    private struct Matrix: Equatable {
        let m00: Int
        let m01: Int
        let m10: Int
        let m11: Int

        var transposed: Matrix {
            Matrix(m00: m00, m01: m10, m10: m01, m11: m11)
        }

        static func * (lhs: Matrix, rhs: Matrix) -> Matrix {
            Matrix(
                m00: lhs.m00 * rhs.m00 + lhs.m01 * rhs.m10,
                m01: lhs.m00 * rhs.m01 + lhs.m01 * rhs.m11,
                m10: lhs.m10 * rhs.m00 + lhs.m11 * rhs.m10,
                m11: lhs.m10 * rhs.m01 + lhs.m11 * rhs.m11)
        }
    }

    private static func matrix(for orientation: CGImagePropertyOrientation) -> Matrix {
        switch orientation {
        case .up: Matrix(m00: 1, m01: 0, m10: 0, m11: 1)
        case .upMirrored: Matrix(m00: -1, m01: 0, m10: 0, m11: 1)
        case .down: Matrix(m00: -1, m01: 0, m10: 0, m11: -1)
        case .downMirrored: Matrix(m00: 1, m01: 0, m10: 0, m11: -1)
        case .leftMirrored: Matrix(m00: 0, m01: 1, m10: 1, m11: 0)
        case .right: Matrix(m00: 0, m01: -1, m10: 1, m11: 0)
        case .rightMirrored: Matrix(m00: 0, m01: -1, m10: -1, m11: 0)
        case .left: Matrix(m00: 0, m01: 1, m10: -1, m11: 0)
        @unknown default: Matrix(m00: 1, m01: 0, m10: 0, m11: 1)
        }
    }

    private static func orientation(for matrix: Matrix) -> CGImagePropertyOrientation {
        switch (matrix.m00, matrix.m01, matrix.m10, matrix.m11) {
        case (1, 0, 0, 1): .up
        case (-1, 0, 0, 1): .upMirrored
        case (-1, 0, 0, -1): .down
        case (1, 0, 0, -1): .downMirrored
        case (0, 1, 1, 0): .leftMirrored
        case (0, -1, 1, 0): .right
        case (0, -1, -1, 0): .rightMirrored
        case (0, 1, -1, 0): .left
        default: .up
        }
    }

    /// Computes the display-space EXIF delta orientation that maps pixels or regions already
    /// oriented at `base` into `effective`.
    public static func deltaOrientation(
        from base: CGImagePropertyOrientation,
        to effective: CGImagePropertyOrientation
    ) -> CGImagePropertyOrientation {
        guard base != effective else { return .up }
        let delta = matrix(for: effective) * matrix(for: base).transposed
        return orientation(for: delta)
    }

    /// Returns the number of 90° clockwise turns (`0...3`) mapping `base` to `effective`,
    /// or `nil` when mirror parity differs.
    public static func quarterTurnsClockwise(
        from base: CGImagePropertyOrientation,
        to effective: CGImagePropertyOrientation
    ) -> Int? {
        switch deltaOrientation(from: base, to: effective) {
        case .up: 0
        case .right: 1
        case .down: 2
        case .left: 3
        case .upMirrored, .downMirrored, .leftMirrored, .rightMirrored: nil
        @unknown default: nil
        }
    }

    /// Whether transforming from `base` to `effective` swaps pixel width and height.
    public static func swapsAxes(
        from base: CGImagePropertyOrientation,
        to effective: CGImagePropertyOrientation
    ) -> Bool {
        switch deltaOrientation(from: base, to: effective) {
        case .leftMirrored, .right, .rightMirrored, .left: true
        default: false
        }
    }

    /// Returns `size` adjusted for the orientation delta from `base` to `effective`.
    public static func transformedSize(
        _ size: CGSize,
        from base: CGImagePropertyOrientation,
        to effective: CGImagePropertyOrientation
    ) -> CGSize {
        swapsAxes(from: base, to: effective)
            ? CGSize(width: size.height, height: size.width)
            : size
    }

    /// Applies the orientation delta from `base` to `effective` on a `CIImage`.
    public static func transform(
        _ image: CIImage,
        from base: CGImagePropertyOrientation,
        to effective: CGImagePropertyOrientation
    ) -> CIImage {
        let delta = deltaOrientation(from: base, to: effective)
        guard delta != .up else { return image }
        return image.oriented(forExifOrientation: Int32(delta.rawValue))
    }

    /// Transforms an already-upright `CGImage` from `base` orientation into `effective`
    /// orientation. Returns `image` unchanged without allocating when `base == effective`.
    public static func transform(
        _ image: CGImage,
        from base: CGImagePropertyOrientation,
        to effective: CGImagePropertyOrientation
    ) -> CGImage? {
        let delta = deltaOrientation(from: base, to: effective)
        guard delta != .up else { return image }
        let oriented = CIImage(cgImage: image).oriented(forExifOrientation: Int32(delta.rawValue))
        let format = outputFormat(for: image)
        let activeContext =
            (image.bitsPerComponent > 8 || image.bitmapInfo.contains(.floatComponents))
            ? highPrecisionContext
            : context
        for colorSpace in outputColorSpaces(for: image) {
            if let rendered = activeContext.createCGImage(
                oriented, from: oriented.extent, format: format, colorSpace: colorSpace)
            {
                return rendered
            }
        }
        return activeContext.createCGImage(oriented, from: oriented.extent)
    }

    private static func outputFormat(for image: CGImage) -> CIFormat {
        if image.bitmapInfo.contains(.floatComponents) {
            return image.bitsPerComponent >= 32 ? .RGBAf : .RGBAh
        }
        return image.bitsPerComponent > 8 ? .RGBA16 : .RGBA8
    }

    private static func outputColorSpaces(for image: CGImage) -> [CGColorSpace] {
        var candidates: [CGColorSpace] = []
        if let colorSpace = image.colorSpace, colorSpace.model == .rgb {
            candidates.append(colorSpace)
        }
        if image.colorSpace?.isWideGamutRGB == true,
            let displayP3 = CGColorSpace(name: CGColorSpace.displayP3),
            !candidates.contains(where: { $0 == displayP3 })
        {
            candidates.append(displayP3)
        }
        if let srgb = CGColorSpace(name: CGColorSpace.sRGB),
            !candidates.contains(where: { $0 == srgb })
        {
            candidates.append(srgb)
        }
        return candidates
    }

    /// Rotates an already-upright `CGImage` clockwise by `turns` 90° steps (modulo 4).
    public static func rotated(_ image: CGImage, quarterTurnsClockwise turns: Int) -> CGImage? {
        let target: CGImagePropertyOrientation =
            switch ((turns % 4) + 4) % 4 {
            case 1: .right
            case 2: .down
            case 3: .left
            default: .up
            }
        return transform(image, from: .up, to: target)
    }
}
