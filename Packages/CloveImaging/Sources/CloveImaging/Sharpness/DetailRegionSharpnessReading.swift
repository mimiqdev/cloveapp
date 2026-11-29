import CoreGraphics
import Foundation
import ImageIO

/// The production ``RegionSharpnessReading``: metadata through ImageIO, pixels through the
/// app's existing detail pipeline, so the analysis decodes nothing on its own route (#208).
///
/// Preview reads ride the bounded embedded-preview lane and high-resolution acquisitions ride
/// the render lane via ``DetailPipeline/analysisImage(for:consumer:)``, so sharpness work
/// reuses the viewer's existing bounded execution instead of adding a competing decode route.
public struct DetailRegionSharpnessReading: RegionSharpnessReading {
    private let details: DetailPipeline

    public init(details: DetailPipeline) {
        self.details = details
    }

    public func properties(of url: URL) async -> ImageProperties? {
        await withTaskExecutorPreference(ImageWorkExecutor.current) {
            autoreleasepool {
                guard
                    let source = CGImageSourceCreateWithURL(
                        url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                    let properties = CGImageSourceCopyPropertiesAtIndex(
                        source, 0, [kCGImageSourceShouldCache: false] as CFDictionary
                    ) as? [String: Any]
                else { return nil }
                return ImageProperties(properties)
            }
        }
    }

    /// Face detection reads the photo's fit pixels through the preview lane. The request is
    /// display-sized, which the pipeline serves from an embedded preview or camera preview.
    public func preview(_ request: RegionSharpnessRequest) async -> Result<
        CGImage, RegionImageFailure
    > {
        await read(request, wantsNativeResolution: false)
    }

    /// Every scorable region's pixels come from one shared high-resolution read through the
    /// detail pipeline's render lane (#208, #383).
    public func highResolution(
        _ request: RegionSharpnessRequest
    ) async -> Result<CGImage, RegionImageFailure> {
        await read(request, wantsNativeResolution: true)
    }

    private func read(
        _ request: RegionSharpnessRequest, wantsNativeResolution: Bool
    ) async -> Result<CGImage, RegionImageFailure> {
        let detail = DetailRequest(
            raw: request.raw, jpeg: request.jpeg, heif: request.heif,
            displayPixels: wantsNativeResolution
                ? DetailPixelLimit.maximumEdge : RegionSharpnessAnalyzer.previewPixels,
            wantsNativeResolution: wantsNativeResolution,
            locationIdentity: request.locationIdentity)
        do {
            let result =
                wantsNativeResolution
                ? try await details.analysisImage(for: detail)
                : try await details.analysisPreview(for: detail)
            guard case .available(let image) = result else {
                return .failure(Self.failure(of: result))
            }
            if wantsNativeResolution {
                guard Self.isUsableHighResolution(image) else {
                    return .failure(.noUsablePreview)
                }
                return .success(image.image)
            }
            return await withTaskExecutorPreference(ImageWorkExecutor.current) {
                .success(Self.boundedForDetection(image.image))
            }
        } catch let error as DetailPipelineError {
            return .failure(Self.failure(of: error))
        } catch is CancellationError {
            return .failure(.closed)
        } catch {
            return .failure(.noUsablePreview)
        }
    }

    /// Rejects embedded-preview, screen-sized, or failed-RAW fallback results so relative
    /// scoring never compares preview-quality pixels against native decodes (#383).
    private static func isUsableHighResolution(_ image: DetailImage) -> Bool {
        guard image.limitation != .rawRenderFailed else { return false }
        switch image.quality {
        case .nativeRAW, .raster:
            return true
        case .preview, .screenRAW:
            return false
        }
    }

    /// The pipeline keeps its camera preview for interactive reuse. Detection gets a smaller
    /// bitmap from those same pixels, not another file decode or a different preview route.
    private static func boundedForDetection(_ image: CGImage) -> CGImage {
        let edge = max(image.width, image.height)
        guard edge > RegionSharpnessAnalyzer.previewPixels else { return image }
        let scale = CGFloat(RegionSharpnessAnalyzer.previewPixels) / CGFloat(edge)
        let width = max(1, Int((CGFloat(image.width) * scale).rounded()))
        let height = max(1, Int((CGFloat(image.height) * scale).rounded()))
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    private static func failure(of result: DetailResult) -> RegionImageFailure {
        guard case .unavailable(let failure) = result else {
            return .noUsablePreview
        }
        return Self.failure(of: failure)
    }

    private static func failure(of failure: DetailFailure) -> RegionImageFailure {
        switch failure {
        case .cannotOpen: return .cannotOpen
        case .noUsablePreview: return .noUsablePreview
        case .sourceChanged: return .staleSource
        }
    }

    private static func failure(of error: DetailPipelineError) -> RegionImageFailure {
        switch error {
        case .queueFull: return .queueFull
        case .closed: return .closed
        }
    }
}
