import CoreGraphics
import CoreImage
import Foundation

/// Generated pixel scenes for sharpness and preview tests: no camera binaries, so these
/// never depend on the shared fixture cache (#208).
enum SharpnessScene {
    private static let blurContext = CIContext(options: [.cacheIntermediates: false])

    /// A checkerboard with the given cell size — strong Sobel gradients everywhere.
    static func checkerboard(width: Int, height: Int, cell: Int) -> CGImage {
        image(width: width, height: height) { context in
            for y in 0..<height {
                for x in 0..<width {
                    let on = ((x / cell) + (y / cell)).isMultiple(of: 2)
                    context.setFillColor(
                        CGColor(gray: on ? 0.9 : 0.1, alpha: 1))
                    context.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
    }

    /// Gaussian-blurred copy of a scene, preserving extent without edge darkening.
    static func blurred(_ source: CGImage, radius: Double) -> CGImage {
        let input = CIImage(cgImage: source)
        let extent = input.extent
        let blurred = input.clampedToExtent()
            .applyingGaussianBlur(sigma: radius)
            .cropped(to: extent)
        guard let output = blurContext.createCGImage(blurred, from: extent) else {
            fatalError("Cannot blur test scene")
        }
        return output
    }

    /// A flat image — zero gradients.
    static func flat(width: Int, height: Int) -> CGImage {
        image(width: width, height: height) { context in
            context.setFillColor(CGColor(gray: 0.5, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// A scene sharp on the left half and flat on the right half.
    /// Cells are 2 px so the 3×3 Sobel kernel captures strong gradients below Nyquist.
    static func halfSharp(width: Int = 256, height: Int = 128) -> CGImage {
        image(width: width, height: height) { context in
            context.setFillColor(CGColor(gray: 0.5, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            for x in 0..<(width / 2) {
                for y in 0..<height {
                    let on = (x / 2 + y / 2).isMultiple(of: 2)
                    context.setFillColor(CGColor(gray: on ? 0.9 : 0.1, alpha: 1))
                    context.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
    }

    private static func image(width: Int, height: Int, draw: (CGContext) -> Void) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        guard let context else { fatalError("Cannot create a test bitmap") }
        draw(context)
        guard let image = context.makeImage() else { fatalError("Cannot render a test scene") }
        return image
    }
}
