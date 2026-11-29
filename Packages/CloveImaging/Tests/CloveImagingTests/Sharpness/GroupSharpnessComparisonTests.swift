import Foundation
import Testing

@testable import CloveImaging

@Suite struct GroupSharpnessComparisonTests {
    private static let emptyAFEvidence = AutofocusMetadataEvidence(
        inspected: [], cameraMake: nil, exifOrientation: 1)

    private func score(_ value: Double, pixels: Int = 100) -> RegionSharpnessScore {
        RegionSharpnessScore(
            tenengradMeanSquare: value,
            sampledPixels: pixels,
            sampledWidth: 12,
            sampledHeight: 12)
    }

    private func evidence(
        _ kind: SharpnessRegionKind,
        groupIndex: Int? = nil,
        region: NormalizedRegion = NormalizedRegion(x: 0.2, y: 0.2, width: 0.2, height: 0.2),
        score value: Double? = nil,
        unavailableBecause: RegionScoreUnavailable? = nil
    ) -> RegionSharpnessEvidence {
        RegionSharpnessEvidence(
            kind: kind,
            groupIndex: groupIndex,
            region: region,
            score: value.map { score($0) },
            unavailableBecause: unavailableBecause)
    }

    private func analysis(
        autofocus: [RegionSharpnessEvidence]? = nil,
        faces: [RegionSharpnessEvidence]? = nil,
        acquisitionFailure: RegionImageFailure? = nil,
        previewFailure: RegionImageFailure? = nil
    ) -> RegionSharpnessAnalysis {
        let afResult: RegionSharpnessPathResult =
            if let autofocus {
                .regions(autofocus)
            } else {
                .unavailable(.noAutofocusMetadata(Self.emptyAFEvidence))
            }
        let faceResult: RegionSharpnessPathResult =
            if let previewFailure {
                .unavailable(.previewFailed(previewFailure))
            } else if let faces {
                .regions(faces)
            } else {
                .unavailable(.noFacesDetected)
            }
        return RegionSharpnessAnalysis(
            autofocus: afResult,
            faces: faceResult,
            acquisitionFailure: acquisitionFailure,
            timings: RegionSharpnessTimings())
    }

    @Test func eyePrecedesFaceAndAutofocusWhenAtLeastTwoPhotosHaveUsableEyes() {
        let a = analysis(
            autofocus: [evidence(.cameraAutofocus, score: 20)],
            faces: [
                evidence(.face, groupIndex: 0, score: 30),
                evidence(.eye, groupIndex: 0, score: 220),
            ])
        let b = analysis(
            autofocus: [evidence(.cameraAutofocus, score: 90)],
            faces: [
                evidence(.face, groupIndex: 0, score: 80),
                evidence(.eye, groupIndex: 0, score: 100),
            ])

        let result = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b"],
            analyses: ["a": a, "b": b])

        #expect(result.isComplete)
        #expect(result.comparedKind == .eye)
        #expect(result.advisory(for: "a") == .best)
        #expect(result.advisory(for: "b") == .soft)
        #expect(result.bestCandidateID == "a")
    }

    @Test func fallsBackToFaceThenAutofocusWhenHigherPrecedenceKindHasFewerThanTwoPhotos() {
        // Only photo A has a usable eye; B has only a face score (eye was too small).
        let a = analysis(
            autofocus: [evidence(.cameraAutofocus, score: 10)],
            faces: [
                evidence(.face, groupIndex: 0, score: 90),
                evidence(.eye, groupIndex: 0, score: 300),
            ])
        let b = analysis(
            autofocus: [evidence(.cameraAutofocus, score: 500)],
            faces: [
                evidence(.face, groupIndex: 0, score: 180),
                evidence(.eye, groupIndex: 0, score: nil, unavailableBecause: .regionTooSmall),
            ])

        let faceResult = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b"],
            analyses: ["a": a, "b": b])
        #expect(faceResult.comparedKind == .face)
        #expect(faceResult.advisory(for: "b") == .best)
        #expect(faceResult.advisory(for: "a") == .soft)

        // Only photo A has faces; both have camera AF -> compare cameraAutofocus.
        let c = analysis(
            autofocus: [evidence(.cameraAutofocus, score: 100)],
            faces: nil)
        let afResult = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "c"],
            analyses: ["a": a, "c": c])
        #expect(afResult.comparedKind == .cameraAutofocus)
        #expect(afResult.advisory(for: "c") == .best)
        #expect(afResult.advisory(for: "a") == .soft)
    }

    @Test func neverComparesDifferentRegionKindsAcrossPhotos() {
        // Photo A and B share usable eyes; C has no face/eye, only a very high AF score.
        // C must stay neutral instead of mixing AF against A/B's eyes.
        let a = analysis(
            autofocus: [evidence(.cameraAutofocus, score: 40)],
            faces: [
                evidence(.face, groupIndex: 0, score: 80),
                evidence(.eye, groupIndex: 0, score: 200),
            ])
        let b = analysis(
            autofocus: [evidence(.cameraAutofocus, score: 40)],
            faces: [
                evidence(.face, groupIndex: 0, score: 80),
                evidence(.eye, groupIndex: 0, score: 100),
            ])
        let c = analysis(
            autofocus: [evidence(.cameraAutofocus, score: 999)],
            faces: nil)

        let group = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b", "c"],
            analyses: ["a": a, "b": b, "c": c])
        #expect(group.isComplete)
        #expect(group.comparedKind == .eye)
        #expect(group.advisory(for: "a") == .best)
        #expect(group.advisory(for: "b") == .soft)
        #expect(group.advisory(for: "c") == .neutral)

        // Photo 1 only has eye/face; Photo 2 only has AF -> no common kind across >= 2 photos.
        let one = analysis(
            autofocus: nil,
            faces: [
                evidence(.face, groupIndex: 0, score: 200),
                evidence(.eye, groupIndex: 0, score: 250),
            ])
        let two = analysis(
            autofocus: [evidence(.cameraAutofocus, score: 100)],
            faces: nil)
        let disjoint = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["one", "two"],
            analyses: ["one": one, "two": two])
        #expect(disjoint.isComplete)
        #expect(disjoint.comparedKind == nil)
        #expect(disjoint.advisory(for: "one") == .neutral)
        #expect(disjoint.advisory(for: "two") == .neutral)
    }

    @Test func multiFaceExtractionPicksDominantFaceAndHighestUsableEyeDeterministically() {
        let smallBackgroundFace = NormalizedRegion(x: 0.05, y: 0.05, width: 0.08, height: 0.08)
        let largeForegroundFace = NormalizedRegion(x: 0.30, y: 0.20, width: 0.35, height: 0.45)

        // Photo A puts background bystander at index 0 and main subject at index 1;
        // main subject has near eye (240) sharp and far eye (90) soft.
        let photoA = analysis(
            faces: [
                evidence(.face, groupIndex: 0, region: smallBackgroundFace, score: 15),
                evidence(.eye, groupIndex: 0, region: smallBackgroundFace, score: 12),
                evidence(.face, groupIndex: 1, region: largeForegroundFace, score: 180),
                evidence(
                    .eye, groupIndex: 1,
                    region: NormalizedRegion(x: 0.38, y: 0.32, width: 0.05, height: 0.05),
                    score: 90),
                evidence(
                    .eye, groupIndex: 1,
                    region: NormalizedRegion(x: 0.52, y: 0.32, width: 0.05, height: 0.05),
                    score: 240),
            ])

        // Photo B has main subject blurred (eye = 100), even though background face happened
        // to be in focus (eye = 260). Dominant foreground face determines comparison.
        let photoB = analysis(
            faces: [
                evidence(.face, groupIndex: 0, region: largeForegroundFace, score: 80),
                evidence(
                    .eye, groupIndex: 0,
                    region: NormalizedRegion(x: 0.38, y: 0.32, width: 0.05, height: 0.05),
                    score: 100),
                evidence(
                    .eye, groupIndex: 0,
                    region: NormalizedRegion(x: 0.52, y: 0.32, width: 0.05, height: 0.05),
                    score: nil, unavailableBecause: .regionTooSmall),
                evidence(.face, groupIndex: 1, region: smallBackgroundFace, score: 250),
                evidence(.eye, groupIndex: 1, region: smallBackgroundFace, score: 260),
            ])

        let forward = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b"],
            analyses: ["a": photoA, "b": photoB])
        #expect(forward.comparedKind == .eye)
        #expect(forward.advisory(for: "a") == .best)
        #expect(forward.advisory(for: "b") == .soft)

        // Order of input evidence on Photo A reversed produces the exact same outcome.
        let reversedA = analysis(
            faces: {
                guard case .regions(let items) = photoA.faces else { return [] }
                return items.reversed()
            }())
        let reversed = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b"],
            analyses: ["a": reversedA, "b": photoB])
        #expect(reversed == forward)
    }

    @Test func bestMarginTiesAndSoftThresholdsBehavePredictably() {
        // 1.24x is below default 1.25x margin -> all neutral.
        let nearTie = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b"],
            analyses: [
                "a": analysis(autofocus: [evidence(.cameraAutofocus, score: 124)]),
                "b": analysis(autofocus: [evidence(.cameraAutofocus, score: 100)]),
            ])
        #expect(nearTie.advisory(for: "a") == .neutral)
        #expect(nearTie.advisory(for: "b") == .neutral)
        #expect(nearTie.bestCandidateID == nil)

        // Exact 1.25x awards .best without marking 100 as .soft (> 0.50x).
        let clearBest = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b"],
            analyses: [
                "a": analysis(autofocus: [evidence(.cameraAutofocus, score: 125)]),
                "b": analysis(autofocus: [evidence(.cameraAutofocus, score: 100)]),
            ])
        #expect(clearBest.advisory(for: "a") == .best)
        #expect(clearBest.advisory(for: "b") == .neutral)

        // Tie at the top (150 vs 150) suppresses .best, while clearly blurred 75 (<= 0.50x) is .soft.
        let tiedTopWithSoft = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b", "c", "d"],
            analyses: [
                "a": analysis(autofocus: [evidence(.cameraAutofocus, score: 150)]),
                "b": analysis(autofocus: [evidence(.cameraAutofocus, score: 150)]),
                "c": analysis(autofocus: [evidence(.cameraAutofocus, score: 76)]),
                "d": analysis(autofocus: [evidence(.cameraAutofocus, score: 75)]),
            ])
        #expect(tiedTopWithSoft.bestCandidateID == nil)
        #expect(tiedTopWithSoft.advisory(for: "a") == .neutral)
        #expect(tiedTopWithSoft.advisory(for: "b") == .neutral)
        #expect(tiedTopWithSoft.advisory(for: "c") == .neutral)
        #expect(tiedTopWithSoft.advisory(for: "d") == .soft)

        // All-zero flat burst degrades cleanly to neutral (never division by zero).
        let flatBurst = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b"],
            analyses: [
                "a": analysis(autofocus: [evidence(.cameraAutofocus, score: 0)]),
                "b": analysis(autofocus: [evidence(.cameraAutofocus, score: 0)]),
            ])
        #expect(flatBurst.advisory(for: "a") == .neutral)
        #expect(flatBurst.advisory(for: "b") == .neutral)

        // Custom policy thresholds.
        let strict = GroupSharpnessPolicy(bestMarginRatio: 1.50, softThresholdRatio: 0.40)
        let customResult = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b", "c"],
            analyses: [
                "a": analysis(autofocus: [evidence(.cameraAutofocus, score: 140)]),
                "b": analysis(autofocus: [evidence(.cameraAutofocus, score: 100)]),
                "c": analysis(autofocus: [evidence(.cameraAutofocus, score: 56)]),
            ],
            policy: strict)
        #expect(customResult.advisory(for: "a") == .neutral)
        #expect(customResult.advisory(for: "b") == .neutral)
        #expect(customResult.advisory(for: "c") == .soft)
    }

    @Test func singletonsIncompleteAndStaleSnapshotsDegradeToNeutral() {
        let strong = analysis(autofocus: [evidence(.cameraAutofocus, score: 300)])
        let weak = analysis(autofocus: [evidence(.cameraAutofocus, score: 50)])

        // Empty, singleton, and duplicate IDs.
        #expect(
            GroupSharpnessComparison<String>.evaluate(orderedPhotoIDs: [], analyses: [:])
                .comparedKind == nil)
        let singleton = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a"],
            analyses: ["a": strong])
        #expect(singleton.isComplete)
        #expect(singleton.comparedKind == nil)
        #expect(singleton.advisory(for: "a") == .neutral)

        let duplicate = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "a"],
            analyses: ["a": strong])
        #expect(duplicate.comparedKind == nil)
        #expect(duplicate.advisory(for: "a") == .neutral)

        // Missing member mid-scan suppresses both .best and .soft to avoid flicker.
        let incomplete = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b", "c"],
            analyses: ["a": strong, "b": weak])
        #expect(!incomplete.isComplete)
        #expect(incomplete.comparedKind == nil)
        #expect(incomplete.advisory(for: "a") == .neutral)
        #expect(incomplete.advisory(for: "b") == .neutral)
        #expect(incomplete.advisory(for: "c") == .neutral)

        // Transient staleSource / closed failure or unscored regions count as incomplete.
        let stale = analysis(
            autofocus: [evidence(.cameraAutofocus, unavailableBecause: .staleSource)],
            acquisitionFailure: .staleSource)
        let withStale = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b", "c"],
            analyses: ["a": strong, "b": weak, "c": stale])
        #expect(!withStale.isComplete)
        #expect(withStale.advisory(for: "a") == .neutral)
        #expect(withStale.advisory(for: "b") == .neutral)

        let unscoredPresentation = analysis(
            autofocus: [evidence(.cameraAutofocus, score: nil, unavailableBecause: nil)])
        let withUnscored = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b", "c"],
            analyses: ["a": strong, "b": weak, "c": unscoredPresentation])
        #expect(!withUnscored.isComplete)
        #expect(withUnscored.advisory(for: "a") == .neutral)
    }

    @Test func completeGroupWithDurableFailureOnOneMemberStillComparesRemainingPeers() {
        let a = analysis(autofocus: [evidence(.cameraAutofocus, score: 240)])
        let b = analysis(autofocus: [evidence(.cameraAutofocus, score: 80)])
        let c = analysis(
            autofocus: [evidence(.cameraAutofocus, unavailableBecause: .pixelsUnavailable)],
            acquisitionFailure: .noUsablePreview)

        let result = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["a", "b", "c"],
            analyses: ["a": a, "b": b, "c": c])
        #expect(result.isComplete)
        #expect(result.comparedKind == .cameraAutofocus)
        #expect(result.advisory(for: "a") == .best)
        #expect(result.advisory(for: "b") == .soft)
        #expect(result.advisory(for: "c") == .neutral)
    }

    @Test func nearEqualSubjectAreasUseStrictWeakOrderingAcrossPermutations() {
        // Three areas within 1e-9 previously could cycle under epsilon tolerance (A ~ B, B ~ C,
        // C > A). Strict exact comparison must always select the strictly largest area, and exact
        // equal areas tie-break deterministically by ascending groupIndex.
        let faces: [(groupIndex: Int, width: Double, eyeScore: Double, faceScore: Double)] = [
            (0, 0.2, 50, 50),  // area = 0.04
            (1, sqrt(0.04 + 0.6e-9), 150, 150),
            (2, sqrt(0.04 + 1.2e-9), 300, 300),
        ]
        let peer = analysis(
            faces: [
                evidence(
                    .face, groupIndex: 0,
                    region: NormalizedRegion(x: 0.2, y: 0.2, width: 0.2, height: 0.2), score: 150),
                evidence(
                    .eye, groupIndex: 0,
                    region: NormalizedRegion(x: 0.25, y: 0.25, width: 0.05, height: 0.05),
                    score: 150),
            ])

        let permutations: [[Int]] = [
            [0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0],
        ]
        for order in permutations {
            let regions = order.flatMap { idx -> [RegionSharpnessEvidence] in
                let spec = faces[idx]
                return [
                    evidence(
                        .face, groupIndex: spec.groupIndex,
                        region: NormalizedRegion(
                            x: 0.2, y: 0.2, width: spec.width, height: spec.width),
                        score: spec.faceScore),
                    evidence(
                        .eye, groupIndex: spec.groupIndex,
                        region: NormalizedRegion(x: 0.25, y: 0.25, width: 0.05, height: 0.05),
                        score: spec.eyeScore),
                ]
            }
            let subject = analysis(faces: regions)
            let compared = GroupSharpnessComparison.evaluate(
                orderedPhotoIDs: ["subject", "peer"],
                analyses: ["subject": subject, "peer": peer])
            #expect(compared.advisory(for: "subject") == .best)
            #expect(compared.advisory(for: "peer") == .soft)
        }

        // Exact equal area selects ascending groupIndex deterministically.
        let equalAreaSubject = analysis(
            faces: [
                evidence(
                    .face, groupIndex: 2,
                    region: NormalizedRegion(x: 0.5, y: 0.2, width: 0.2, height: 0.2), score: 300),
                evidence(
                    .eye, groupIndex: 2,
                    region: NormalizedRegion(x: 0.55, y: 0.25, width: 0.05, height: 0.05),
                    score: 300),
                evidence(
                    .face, groupIndex: 0,
                    region: NormalizedRegion(x: 0.1, y: 0.2, width: 0.2, height: 0.2), score: 60),
                evidence(
                    .eye, groupIndex: 0,
                    region: NormalizedRegion(x: 0.15, y: 0.25, width: 0.05, height: 0.05),
                    score: 60),
            ])
        let tieResult = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: ["subject", "peer"],
            analyses: ["subject": equalAreaSubject, "peer": peer])
        #expect(tieResult.advisory(for: "subject") == .soft)
        #expect(tieResult.advisory(for: "peer") == .best)
    }

    @Test func nanCoordinatesRankConsistentlyAfterFiniteValues() {
        let peer = analysis(
            faces: [
                evidence(.face, groupIndex: 0, score: 120),
                evidence(.eye, groupIndex: 0, score: 120),
            ])

        // Distinct scores on NaN-dimension vs finite-dimension subjects prove finite regions win
        // regardless of region ordering and score magnitude.
        let lowNanEye = evidence(
            .eye, groupIndex: 0,
            region: NormalizedRegion(x: 0.2, y: 0.2, width: .nan, height: 0.05), score: 40)
        let highFiniteEye = evidence(
            .eye, groupIndex: 1,
            region: NormalizedRegion(x: 0.2, y: 0.2, width: 0.05, height: 0.05), score: 250)
        for ordered in [[lowNanEye, highFiniteEye], [highFiniteEye, lowNanEye]] {
            let result = GroupSharpnessComparison.evaluate(
                orderedPhotoIDs: ["s", "p"],
                analyses: ["s": analysis(faces: ordered), "p": peer])
            #expect(result.advisory(for: "s") == .best)
            #expect(result.advisory(for: "p") == .soft)
        }

        let highNanEye = evidence(
            .eye, groupIndex: 0,
            region: NormalizedRegion(x: 0.2, y: 0.2, width: .nan, height: 0.05), score: 400)
        let lowFiniteEye = evidence(
            .eye, groupIndex: 1,
            region: NormalizedRegion(x: 0.2, y: 0.2, width: 0.05, height: 0.05), score: 40)
        for ordered in [[highNanEye, lowFiniteEye], [lowFiniteEye, highNanEye]] {
            let result = GroupSharpnessComparison.evaluate(
                orderedPhotoIDs: ["s", "p"],
                analyses: ["s": analysis(faces: ordered), "p": peer])
            #expect(result.advisory(for: "s") == .soft)
            #expect(result.advisory(for: "p") == .best)
        }

        // Strict weak ordering axioms for coordinate tie-breaking including NaN.
        let nanRegion = NormalizedRegion(x: .nan, y: 0.5, width: 0.1, height: 0.1)
        let leftRegion = NormalizedRegion(x: 0.1, y: 0.5, width: 0.1, height: 0.1)
        let rightRegion = NormalizedRegion(x: 0.6, y: 0.5, width: 0.1, height: 0.1)
        let regions = [nanRegion, leftRegion, rightRegion]
        for a in regions {
            #expect(!GroupSharpnessComparison<String>.positionPrecedes(a, a))
            for b in regions {
                if GroupSharpnessComparison<String>.positionPrecedes(a, b) {
                    #expect(!GroupSharpnessComparison<String>.positionPrecedes(b, a))
                }
            }
        }
        // Precedence order: leftRegion > rightRegion > nanRegion (`precedes(worse, better)`).
        #expect(GroupSharpnessComparison<String>.positionPrecedes(nanRegion, rightRegion))
        #expect(GroupSharpnessComparison<String>.positionPrecedes(nanRegion, leftRegion))
        #expect(GroupSharpnessComparison<String>.positionPrecedes(rightRegion, leftRegion))
        #expect(!GroupSharpnessComparison<String>.positionPrecedes(leftRegion, nanRegion))
    }
}
