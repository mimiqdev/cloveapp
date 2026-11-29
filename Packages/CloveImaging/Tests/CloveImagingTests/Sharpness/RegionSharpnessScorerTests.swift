import CoreGraphics
import Foundation
import Testing

@testable import CloveImaging

@Suite(.imageWork) struct RegionSharpnessScorerTests {
    let scorer = RegionSharpnessScorer()

    @Test func texturedRegionScoresHigherThanFlatRegion() throws {
        let whole = NormalizedRegion(x: 0, y: 0, width: 1, height: 1)
        let textured = try #require(
            scorer.score(
                image: SharpnessScene.checkerboard(width: 64, height: 64, cell: 4), region: whole))
        let flat = try #require(
            scorer.score(image: SharpnessScene.flat(width: 64, height: 64), region: whole))
        #expect(textured.tenengradMeanSquare > flat.tenengradMeanSquare + 100)
        #expect(flat.tenengradMeanSquare == 0)
    }

    @Test func sharpImageScoresSignificantlyHigherThanBlurredImage() throws {
        let sharp = SharpnessScene.checkerboard(width: 128, height: 128, cell: 6)
        let slightlyBlurred = SharpnessScene.blurred(sharp, radius: 1.5)
        let heavilyBlurred = SharpnessScene.blurred(sharp, radius: 5.0)
        let region = NormalizedRegion(x: 0.2, y: 0.2, width: 0.6, height: 0.6)

        let sharpScore = try #require(scorer.score(image: sharp, region: region))
        let slightScore = try #require(scorer.score(image: slightlyBlurred, region: region))
        let heavyScore = try #require(scorer.score(image: heavilyBlurred, region: region))

        #expect(sharpScore.tenengradMeanSquare > slightScore.tenengradMeanSquare * 1.5)
        #expect(slightScore.tenengradMeanSquare > heavyScore.tenengradMeanSquare * 2.0)
        #expect(sharpScore.sampledPixels == slightScore.sampledPixels)
    }

    @Test func sharpHalfScoresHigherThanFlatHalfOfTheSameImage() throws {
        let image = SharpnessScene.halfSharp()
        let leftHalf = NormalizedRegion(x: 0, y: 0, width: 0.5, height: 1)
        let rightHalf = NormalizedRegion(x: 0.5, y: 0, width: 0.5, height: 1)
        let sharp = try #require(scorer.score(image: image, region: leftHalf))
        let smooth = try #require(scorer.score(image: image, region: rightHalf))
        #expect(sharp.tenengradMeanSquare > smooth.tenengradMeanSquare + 100)
        #expect(smooth.tenengradMeanSquare == 0)
    }

    @Test func regionsTooSmallForTheKernelReturnNil() {
        let image = SharpnessScene.checkerboard(width: 64, height: 64, cell: 2)
        // 2x2 and smaller regions cannot hold a 3x3 Sobel interior pixel.
        #expect(
            scorer.score(
                image: image, region: NormalizedRegion(x: 0, y: 0, width: 0.02, height: 0.02))
                == nil)
        #expect(
            scorer.score(
                image: image, region: NormalizedRegion(x: 0.5, y: 0.5, width: 0.01, height: 0.01))
                == nil)
        // 3x3 and 4x4 regions can hold at least 1 interior pixel.
        #expect(
            scorer.score(
                image: image, region: NormalizedRegion(x: 0, y: 0, width: 0.05, height: 0.05))
                != nil)
        #expect(
            scorer.score(
                image: image, region: NormalizedRegion(x: 0, y: 0, width: 0.0625, height: 0.0625))
                != nil)
    }

    @Test func regionOutsideTheImageReturnsNil() {
        let image = SharpnessScene.flat(width: 32, height: 32)
        #expect(
            scorer.score(
                image: image, region: NormalizedRegion(x: 1.2, y: 1.2, width: 0.1, height: 0.1))
                == nil)
        #expect(
            scorer.score(
                image: image, region: NormalizedRegion(x: 0.5, y: 0.5, width: 0, height: 0))
                == nil)
    }

    @Test func largeRegionsAreDownsampledToTheBudget() throws {
        let image = SharpnessScene.checkerboard(width: 2048, height: 2048, cell: 32)
        let score = try #require(
            scorer.score(image: image, region: NormalizedRegion(x: 0, y: 0, width: 1, height: 1)))
        #expect(
            score.sampledWidth * score.sampledHeight <= RegionSharpnessScorer.maximumSampledPixels)
        #expect(score.sampledWidth <= 512 && score.sampledHeight <= 512)
        #expect(score.tenengradMeanSquare > 0)
    }

    @Test func scoringIsDeterministic() throws {
        let image = SharpnessScene.checkerboard(width: 128, height: 128, cell: 8)
        let region = NormalizedRegion(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        let first = try #require(scorer.score(image: image, region: region))
        let second = try #require(scorer.score(image: image, region: region))
        #expect(first == second)
    }
}
