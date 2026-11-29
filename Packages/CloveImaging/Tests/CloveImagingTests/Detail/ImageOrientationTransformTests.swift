import CoreGraphics
import CoreImage
import ImageIO
import Testing

@testable import CloveImaging

@Suite struct ImageOrientationTransformTests {
    private static let allOrientations: [CGImagePropertyOrientation] = [
        .up, .upMirrored, .down, .downMirrored, .leftMirrored, .right, .rightMirrored, .left,
    ]

    @Test func deltaMatchesExactCompositionAcrossAllSixtyFourPairs() throws {
        // Asymmetric 6x4 storage image with 4 distinct quadrant colors:
        // top-left = red, top-right = green, bottom-left = blue, bottom-right = yellow.
        let raw = try makeAsymmetricCornerImage(width: 6, height: 4)
        let rawCI = CIImage(cgImage: raw)

        for base in Self.allOrientations {
            let baseImage = try #require(
                render(rawCI.oriented(forExifOrientation: Int32(base.rawValue))))
            for effective in Self.allOrientations {
                let expected = try #require(
                    render(rawCI.oriented(forExifOrientation: Int32(effective.rawValue))))
                let actual = try #require(
                    ImageOrientationTransform.transform(baseImage, from: base, to: effective))
                #expect(
                    actual.width == expected.width && actual.height == expected.height,
                    "size mismatch for \(base.rawValue) -> \(effective.rawValue)")
                #expect(
                    pixelsEqual(actual, expected),
                    "pixel mismatch for \(base.rawValue) -> \(effective.rawValue)")

                let viaCI = try #require(
                    render(
                        ImageOrientationTransform.transform(
                            CIImage(cgImage: baseImage), from: base, to: effective)))
                #expect(
                    pixelsEqual(viaCI, expected),
                    "CIImage pixel mismatch for \(base.rawValue) -> \(effective.rawValue)")
            }
        }
    }

    @Test func identityTransformReturnsOriginalCGImageWithoutReallocating() throws {
        let image = try makeAsymmetricCornerImage(width: 6, height: 4)
        for orientation in Self.allOrientations {
            #expect(
                ImageOrientationTransform.deltaOrientation(from: orientation, to: orientation)
                    == .up)
            #expect(
                ImageOrientationTransform.quarterTurnsClockwise(from: orientation, to: orientation)
                    == 0)
            #expect(
                ImageOrientationTransform.swapsAxes(from: orientation, to: orientation) == false)
            let result = try #require(
                ImageOrientationTransform.transform(image, from: orientation, to: orientation))
            #expect(result === image)
        }
    }

    @Test func quarterTurnsSizeSwapsAndNormalizedRegionOverlayAlignment() throws {
        let raw = try makeAsymmetricCornerImage(width: 8, height: 4)
        // Red occupies the storage top-left quadrant.
        let redStorageRegion = NormalizedRegion(x: 0.0, y: 0.0, width: 0.5, height: 0.5)

        for orientation in [.up, .right, .down, .left] as [CGImagePropertyOrientation] {
            let expectedTurns: Int? =
                switch orientation {
                case .up: 0
                case .right: 1
                case .down: 2
                case .left: 3
                default: nil
                }
            #expect(
                ImageOrientationTransform.quarterTurnsClockwise(from: .up, to: orientation)
                    == expectedTurns)
            #expect(
                ImageOrientationTransform.quarterTurnsClockwise(from: orientation, to: .upMirrored)
                    == nil)
        }

        for base in Self.allOrientations {
            let baseImage = try #require(
                render(CIImage(cgImage: raw).oriented(forExifOrientation: Int32(base.rawValue))))
            let baseRegion = redStorageRegion.oriented(forExifOrientation: Int(base.rawValue))

            for effective in Self.allOrientations {
                let effectiveImage = try #require(
                    ImageOrientationTransform.transform(baseImage, from: base, to: effective))
                let expectedSize = ImageOrientationTransform.transformedSize(
                    CGSize(width: baseImage.width, height: baseImage.height),
                    from: base, to: effective)
                #expect(Int(expectedSize.width) == effectiveImage.width)
                #expect(Int(expectedSize.height) == effectiveImage.height)

                let effectiveRegion = baseRegion.transformed(from: base, to: effective)
                let rect = try #require(
                    effectiveRegion.pixelRect(
                        in: CGSize(width: effectiveImage.width, height: effectiveImage.height)))
                let centerX = Int(rect.midX)
                let centerY = Int(rect.midY)
                let pixel = try pixelRGBA(in: effectiveImage, x: centerX, y: centerY)
                #expect(
                    pixel == RGBA(255, 0, 0, 255),
                    "red quadrant overlay landed on \(pixel) for \(base.rawValue) -> \(effective.rawValue)"
                )
            }
        }
    }

    @Test func rotatedCGImageNormalizesModuloFourAndNegativeTurns() throws {
        let raw = try makeAsymmetricCornerImage(width: 6, height: 4)
        let cwOnce = try #require(ImageOrientationTransform.rotated(raw, quarterTurnsClockwise: 1))
        let cwFive = try #require(ImageOrientationTransform.rotated(raw, quarterTurnsClockwise: 5))
        let ccwThree = try #require(
            ImageOrientationTransform.rotated(raw, quarterTurnsClockwise: -3))
        #expect(pixelsEqual(cwOnce, cwFive))
        #expect(pixelsEqual(cwOnce, ccwThree))

        let fourTurns = try #require(
            ImageOrientationTransform.rotated(raw, quarterTurnsClockwise: 4))
        #expect(fourTurns === raw)
    }

    @Test func preservesDisplayP3WideGamutColorSpaceAndValues() throws {
        let displayP3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        // 4x2 asymmetric Display P3 8-bit image: left half is pure Display P3 red (out of sRGB gamut),
        // right half is pure Display P3 green.
        let width = 4
        let height = 2
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                if x < width / 2 {
                    bytes[offset] = 255
                    bytes[offset + 1] = 0
                    bytes[offset + 2] = 0
                    bytes[offset + 3] = 255
                } else {
                    bytes[offset] = 0
                    bytes[offset + 1] = 255
                    bytes[offset + 2] = 0
                    bytes[offset + 3] = 255
                }
            }
        }
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let p3Image = try #require(
            CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: displayP3,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false,
                intent: .defaultIntent))

        let rotated = try #require(
            ImageOrientationTransform.transform(p3Image, from: .up, to: .right))
        #expect(rotated.width == 2)
        #expect(rotated.height == 4)
        #expect(rotated.bitsPerComponent == 8)
        #expect(rotated.colorSpace?.name == CGColorSpace.displayP3)

        // Read back in Display P3 (no sRGB conversion) to confirm P3 red did not clip to sRGB.
        let topRed = try pixelRGBA(in: rotated, x: 0, y: 0, colorSpace: displayP3)
        let bottomGreen = try pixelRGBA(in: rotated, x: 0, y: 3, colorSpace: displayP3)
        #expect(topRed == RGBA(255, 0, 0, 255))
        #expect(bottomGreen == RGBA(0, 255, 0, 255))
    }

    @Test func preservesSixteenBitDepthInDisplayP3() throws {
        let displayP3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let width = 4
        let height = 2
        // Use fine 16-bit levels that cannot be represented exactly in 8-bit quantization.
        let fineR: UInt16 = 40001
        let fineG: UInt16 = 12345
        let fineB: UInt16 = 54321
        let maxVal: UInt16 = 65535
        var samples = [UInt16](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                if x < width / 2 {
                    samples[offset] = fineR
                    samples[offset + 1] = fineG
                    samples[offset + 2] = fineB
                    samples[offset + 3] = maxVal
                } else {
                    samples[offset] = maxVal
                    samples[offset + 1] = 0
                    samples[offset + 2] = 0
                    samples[offset + 3] = maxVal
                }
            }
        }
        let data = samples.withUnsafeBytes { Data($0) }
        let provider = try #require(CGDataProvider(data: data as CFData))
        let bitmapInfo = CGBitmapInfo(
            rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
                | CGImageByteOrderInfo.order16Little.rawValue)
        let image16 = try #require(
            CGImage(
                width: width, height: height, bitsPerComponent: 16, bitsPerPixel: 64,
                bytesPerRow: width * 8, space: displayP3, bitmapInfo: bitmapInfo,
                provider: provider, decode: nil, shouldInterpolate: false,
                intent: .defaultIntent))

        let rotated = try #require(
            ImageOrientationTransform.transform(image16, from: .up, to: .right))
        #expect(rotated.width == 2)
        #expect(rotated.height == 4)
        #expect(rotated.bitsPerComponent == 16)
        #expect(rotated.colorSpace?.name == CGColorSpace.displayP3)

        var outSamples = [UInt16](repeating: 0, count: 2 * 4 * 4)
        try outSamples.withUnsafeMutableBytes { ptr in
            let ctx = try #require(
                CGContext(
                    data: ptr.baseAddress, width: 2, height: 4, bitsPerComponent: 16,
                    bytesPerRow: 2 * 8, space: displayP3, bitmapInfo: bitmapInfo.rawValue))
            ctx.draw(rotated, in: CGRect(x: 0, y: 0, width: 2, height: 4))
        }
        // Row 0 (formerly left column): fine 16-bit color.
        #expect(abs(Int(outSamples[0]) - Int(fineR)) <= 2)
        #expect(abs(Int(outSamples[1]) - Int(fineG)) <= 2)
        #expect(abs(Int(outSamples[2]) - Int(fineB)) <= 2)
        #expect(outSamples[3] == maxVal)
        // Row 3 (formerly right column): full P3 red.
        let row3 = 3 * 2 * 4
        #expect(outSamples[row3] == maxVal)
        #expect(outSamples[row3 + 1] == 0)
        #expect(outSamples[row3 + 2] == 0)
    }

    @Test func monochromeColorSpaceFallsBackCleanly() throws {
        let gray = CGColorSpaceCreateDeviceGray()
        let bytes: [UInt8] = [10, 200, 10, 200, 50, 100, 50, 100]
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let grayImage = try #require(
            CGImage(
                width: 4, height: 2, bitsPerComponent: 8, bitsPerPixel: 8,
                bytesPerRow: 4, space: gray,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false,
                intent: .defaultIntent))
        let rotated = try #require(
            ImageOrientationTransform.transform(grayImage, from: .up, to: .right))
        #expect(rotated.width == 2)
        #expect(rotated.height == 4)
    }

    private struct RGBA: Equatable {
        let r: UInt8
        let g: UInt8
        let b: UInt8
        let a: UInt8

        init(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) {
            self.r = r
            self.g = g
            self.b = b
            self.a = a
        }
    }

    private func makeAsymmetricCornerImage(width: Int, height: Int) throws -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let isRight = x >= width / 2
                let isBottom = y >= height / 2
                let offset = (y * width + x) * 4
                let color: RGBA =
                    switch (isRight, isBottom) {
                    case (false, false): RGBA(255, 0, 0, 255)
                    case (true, false): RGBA(0, 255, 0, 255)
                    case (false, true): RGBA(0, 0, 255, 255)
                    case (true, true): RGBA(255, 255, 0, 255)
                    }
                bytes[offset] = color.r
                bytes[offset + 1] = color.g
                bytes[offset + 2] = color.b
                bytes[offset + 3] = color.a
            }
        }
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        return try #require(
            CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false,
                intent: .defaultIntent))
    }

    private func render(_ image: CIImage) -> CGImage? {
        CIContext(options: [.cacheIntermediates: false]).createCGImage(image, from: image.extent)
    }

    private func rgbaBytes(of image: CGImage, colorSpace: CGColorSpace? = nil) -> [UInt8]? {
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard
            let context = CGContext(
                data: &bytes, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return bytes
    }

    private func pixelsEqual(_ lhs: CGImage, _ rhs: CGImage) -> Bool {
        guard lhs.width == rhs.width, lhs.height == rhs.height,
            let a = rgbaBytes(of: lhs), let b = rgbaBytes(of: rhs)
        else { return false }
        return a == b
    }

    private func pixelRGBA(
        in image: CGImage, x: Int, y: Int, colorSpace: CGColorSpace? = nil
    ) throws -> RGBA {
        let bytes = try #require(rgbaBytes(of: image, colorSpace: colorSpace))
        let offset = (y * image.width + x) * 4
        return RGBA(bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
    }
}
