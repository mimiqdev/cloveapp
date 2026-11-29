import CoreGraphics
import Foundation
import Testing

@testable import CloveImaging

/// The production reading seam against the real detail pipeline: the analysis's preview
/// reads ride the pipeline's existing preview lane, so one photo is decoded once and the
/// analysis adds no route of its own (#208).
@Suite(.serialized, .imageWork)
struct DetailRegionSharpnessReadingTests {
    @Test func readingDeliversOrientationAppliedPixelsForARaster() async throws {
        let directory = try DetailTestDirectory()
        defer { directory.remove() }
        // Orientation 6, so delivered pixels are axis-swapped from the stored raster.
        let file = try directory.image(name: "photo.jpg", orientation: 6, width: 1200, height: 800)
        let request = RegionSharpnessRequest(
            jpeg: try detailSource(file), locationIdentity: "test")
        let details = DetailPipeline(cache: directory.cache())
        defer { Task { await details.close() } }
        let reading = DetailRegionSharpnessReading(details: details)

        let properties = await reading.properties(of: file)
        #expect(properties != nil)

        let preview = await reading.preview(request)
        guard case .success(let previewImage) = preview else {
            Issue.record("Expected preview pixels")
            return
        }
        // Orientation 6 swaps the stored 1200×800 into portrait display bounds.
        #expect(previewImage.width < previewImage.height)
        #expect(
            max(previewImage.width, previewImage.height) <= RegionSharpnessAnalyzer.previewPixels)

        let highResolution = await reading.highResolution(request)
        guard case .success(let fullImage) = highResolution else {
            Issue.record("Expected full-resolution pixels")
            return
        }
        // Orientation 6 swaps the stored 1200×800 to 800×1200 display pixels.
        #expect(fullImage.width == 800 && fullImage.height == 1200)
    }

    @Test(.enabled(if: DetailFixtures.hasFormats))
    func facePreviewUsesOnlyTheBoundedPreviewLaneAndHighResolutionSharesPipeline() async throws {
        let directory = try DetailTestDirectory()
        defer { directory.remove() }
        let gate = DetailReadGate()
        let pipeline = DetailPipeline(
            cache: directory.cache(), reader: GatedDetailReader(gate: gate),
            sizes: StubDetailNativeSizeReader(size: CGSize(width: 4000, height: 3000)))
        defer { Task { await pipeline.close() } }
        let reading = DetailRegionSharpnessReading(details: pipeline)
        let request = RegionSharpnessRequest(
            raw: try detailSource(DetailFixtures.file("sony-ilce-7s.ARW")),
            locationIdentity: "test")

        let preview = await reading.preview(request)
        guard case .success(let pixels) = preview else {
            Issue.record("Expected bounded preview pixels")
            return
        }
        #expect(max(pixels.width, pixels.height) <= RegionSharpnessAnalyzer.previewPixels)
        #expect(await gate.previewPaths.count == 1)
        #expect(await gate.nativePaths.isEmpty)

        let highRes = await reading.highResolution(request)
        guard case .success = highRes else {
            Issue.record("Expected high-resolution pixels")
            return
        }
        #expect(await gate.previewPaths.count == 1)
        #expect(await gate.nativePaths.count == 1)
    }

    @Test func unreadableFilesReportExplicitFailures() async throws {
        let directory = try DetailTestDirectory()
        defer { directory.remove() }
        let file = try directory.notAnImage()
        let request = RegionSharpnessRequest(
            jpeg: try detailSource(file), locationIdentity: "test")
        let details = DetailPipeline(cache: directory.cache())
        defer { Task { await details.close() } }
        let reading = DetailRegionSharpnessReading(details: details)

        let preview = await reading.preview(request)
        guard case .failure(let previewFailure) = preview else {
            Issue.record("Expected an explicit preview failure")
            return
        }
        #expect(previewFailure == .cannotOpen || previewFailure == .noUsablePreview)

        let highResolution = await reading.highResolution(request)
        guard case .failure(let fullFailure) = highResolution else {
            Issue.record("Expected an explicit high-resolution failure")
            return
        }
        #expect(fullFailure == .cannotOpen || fullFailure == .noUsablePreview)
    }

    @Test func highResolutionRejectsPreviewQualityFallbacksFromRAWAndStandaloneHIF() async throws {
        let directory = try DetailTestDirectory()
        defer { directory.remove() }
        let gate = DetailReadGate()
        await gate.configure(behaviour: .fail, holdNative: false, holdPreview: false)

        let rawFile = try directory.image(name: "raw-fallback.arw", width: 1200, height: 800)
        let heifFile = try directory.image(name: "hif-fallback.heic", width: 1200, height: 800)
        let pipeline = DetailPipeline(
            cache: directory.cache(),
            reader: GatedDetailReader(
                gate: gate,
                substitutions: [
                    DetailPreviewSubstitution(file: "raw-fallback.arw", width: 1200, height: 800),
                    DetailPreviewSubstitution(file: "hif-fallback.heic", width: 1200, height: 800),
                ],
                failedRasterFiles: ["hif-fallback.heic"]),
            sizes: StubDetailNativeSizeReader(size: CGSize(width: 4000, height: 3000)))
        defer { Task { await pipeline.close() } }
        let reading = DetailRegionSharpnessReading(details: pipeline)

        // Failed native RAW render falls back to an embedded preview (.rawRenderFailed) for display,
        // which highResolution must refuse to score.
        let rawReq = RegionSharpnessRequest(
            raw: try detailSource(rawFile), locationIdentity: "test")
        guard case .success = await reading.preview(rawReq) else {
            Issue.record("Expected embedded preview for detection")
            return
        }
        guard case .failure(let rawFailure) = await reading.highResolution(rawReq) else {
            Issue.record("Expected RAW preview fallback to be rejected for high-res scoring")
            return
        }
        #expect(rawFailure == .noUsablePreview)

        // Standalone HIF whose full raster decode fails falls back to embedded preview
        // (.noHigherResolution, quality: .preview), which highResolution must also reject.
        let heifReq = RegionSharpnessRequest(
            heif: try detailSource(heifFile), locationIdentity: "test")
        guard case .success = await reading.preview(heifReq) else {
            Issue.record("Expected HIF embedded preview for detection")
            return
        }
        guard case .failure(let heifFailure) = await reading.highResolution(heifReq) else {
            Issue.record("Expected HIF preview fallback to be rejected for high-res scoring")
            return
        }
        #expect(heifFailure == .noUsablePreview)
    }
}
