import Foundation

/// Strictly advisory relative sharpness hint for one photo within a similar group (#383).
///
/// These values are non-binding visual hints only — they never auto-reject, auto-rate, or
/// expose numeric scores/percentages as verdicts.
public enum GroupSharpnessAdvisory: String, Codable, Hashable, Sendable {
    /// Clearly sharpest photo in the group after all members finished scoring and the top
    /// photo leads the runner-up by at least ``GroupSharpnessPolicy/bestMarginRatio``.
    case best
    /// Clearly softer than the group's sharpest comparable peer (`score <= top * softThresholdRatio`).
    case soft
    /// No clear distinction, incomplete group, missing comparable region, or singleton.
    case neutral
}

/// Relative margin thresholds governing ``GroupSharpnessComparison`` (#383).
public struct GroupSharpnessPolicy: Equatable, Hashable, Codable, Sendable {
    public static let `default` = GroupSharpnessPolicy()

    /// Minimum `topScore / runnerUpScore` ratio required to emit ``GroupSharpnessAdvisory/best``.
    public var bestMarginRatio: Double
    /// Maximum `score / topScore` ratio at or below which a peer receives
    /// ``GroupSharpnessAdvisory/soft``.
    public var softThresholdRatio: Double

    public init(bestMarginRatio: Double = 1.25, softThresholdRatio: Double = 0.50) {
        precondition(bestMarginRatio.isFinite && bestMarginRatio > 1.0)
        precondition(
            softThresholdRatio.isFinite && softThresholdRatio >= 0.0 && softThresholdRatio < 1.0)
        self.bestMarginRatio = bestMarginRatio
        self.softThresholdRatio = softThresholdRatio
    }
}

/// Pure, deterministic within-group relative sharpness comparison over ordered photo IDs and
/// their available ``RegionSharpnessAnalysis`` snapshots (#383).
///
/// Rules enforced here:
/// 1. **Same-kind comparison only**, with precedence `eye > face > cameraAutofocus`: picks the
///    highest-precedence kind that has usable scores in at least 2 photos of the group, never
///    comparing an eye score on one photo against a face or autofocus score on another.
/// 2. **Deterministic per-photo extraction** for multi-face / multi-region photos:
///    - **Eye**: identifies the primary face (`groupIndex`) that has at least one usable eye by
///      largest normalized face area (breaking ties deterministically by `groupIndex`, eye
///      score, and normalized position), then selects the highest usable eye score on that
///      primary face (so a portrait with shallow depth of field compares its sharpest near eye).
///    - **Face**: selects the dominant usable face by largest normalized face area (breaking
///      ties deterministically by `groupIndex`, score, and position).
///    - **Camera AF**: selects the highest usable autofocus score.
/// 3. **Anti-flicker & graceful degradation**: singletons (`count < 2`), incomplete groups
///    (any member missing, transient/stale, or unscored), missing comparable regions, and
///    indeterminate/tied margins all degrade cleanly to ``GroupSharpnessAdvisory/neutral``.
public struct GroupSharpnessComparison<PhotoID: Hashable & Sendable>: Equatable, Sendable {
    /// Precedence order for same-kind relative comparison (#383).
    static var kindPrecedence: [SharpnessRegionKind] { [.eye, .face, .cameraAutofocus] }

    /// The common region kind used to compare members, or `nil` when comparison did not run
    /// (singleton, incomplete group, or fewer than 2 photos with usable scores of a common kind).
    public let comparedKind: SharpnessRegionKind?

    /// Whether every unique member in the group has a settled analysis snapshot ready for scoring.
    public let isComplete: Bool

    /// Advisory hint per unique photo ID in the evaluated group.
    public let advisories: [PhotoID: GroupSharpnessAdvisory]

    public init(
        comparedKind: SharpnessRegionKind?,
        isComplete: Bool,
        advisories: [PhotoID: GroupSharpnessAdvisory]
    ) {
        self.comparedKind = comparedKind
        self.isComplete = isComplete
        self.advisories = advisories
    }

    /// Returns the advisory hint for `photoID`, defaulting to ``GroupSharpnessAdvisory/neutral``.
    public func advisory(for photoID: PhotoID) -> GroupSharpnessAdvisory {
        advisories[photoID] ?? .neutral
    }

    /// The unique `.best` candidate when one is clearly distinguished, otherwise `nil`.
    public var bestCandidateID: PhotoID? {
        advisories.first { $0.value == .best }?.key
    }

    /// Evaluates relative sharpness advisories across `orderedPhotoIDs` using the provided
    /// per-photo `analyses` snapshots and `policy`.
    public static func evaluate(
        orderedPhotoIDs: [PhotoID],
        analyses: [PhotoID: RegionSharpnessAnalysis],
        policy: GroupSharpnessPolicy = .default
    ) -> GroupSharpnessComparison<PhotoID> {
        var uniqueIDs: [PhotoID] = []
        var seen: Set<PhotoID> = []
        for photoID in orderedPhotoIDs where seen.insert(photoID).inserted {
            uniqueIDs.append(photoID)
        }

        let neutralAdvisories = Dictionary(
            uniqueKeysWithValues: uniqueIDs.map { ($0, GroupSharpnessAdvisory.neutral) })
        let isComplete =
            !uniqueIDs.isEmpty
            && uniqueIDs.allSatisfy { photoID in
                guard let analysis = analyses[photoID] else { return false }
                return isSettledForScoring(analysis)
            }

        guard uniqueIDs.count >= 2, isComplete else {
            return GroupSharpnessComparison(
                comparedKind: nil,
                isComplete: isComplete,
                advisories: neutralAdvisories)
        }

        for kind in kindPrecedence {
            let candidates: [(id: PhotoID, score: Double)] = uniqueIDs.compactMap { photoID in
                guard let analysis = analyses[photoID],
                    let score = representativeScore(in: analysis, for: kind)
                else { return nil }
                return (photoID, score)
            }
            guard candidates.count >= 2 else { continue }

            let sorted = candidates.sorted { lhs, rhs in
                lhs.score > rhs.score
            }
            let top = sorted[0]
            let runnerUp = sorted[1]
            guard top.score > 0 else {
                return GroupSharpnessComparison(
                    comparedKind: kind,
                    isComplete: true,
                    advisories: neutralAdvisories)
            }

            var advisories = neutralAdvisories
            if top.score > runnerUp.score, top.score >= runnerUp.score * policy.bestMarginRatio {
                advisories[top.id] = .best
            }
            for candidate in candidates where candidate.id != top.id {
                if candidate.score <= top.score * policy.softThresholdRatio {
                    advisories[candidate.id] = .soft
                }
            }
            return GroupSharpnessComparison(
                comparedKind: kind,
                isComplete: true,
                advisories: advisories)
        }

        return GroupSharpnessComparison(
            comparedKind: nil,
            isComplete: true,
            advisories: neutralAdvisories)
    }

    // MARK: - Completeness & Extraction

    private static func isSettledForScoring(_ analysis: RegionSharpnessAnalysis) -> Bool {
        if let acquisitionFailure = analysis.acquisitionFailure,
            isTransientFailure(acquisitionFailure)
        {
            return false
        }
        if case .unavailable(.previewFailed(let failure)) = analysis.faces,
            isTransientFailure(failure)
        {
            return false
        }
        if case .unavailable(.previewFailed(let failure)) = analysis.autofocus,
            isTransientFailure(failure)
        {
            return false
        }
        return arePathRegionsSettled(analysis.autofocus) && arePathRegionsSettled(analysis.faces)
    }

    private static func isTransientFailure(_ failure: RegionImageFailure) -> Bool {
        switch failure {
        case .staleSource, .closed, .queueFull:
            return true
        case .cannotOpen, .noUsablePreview:
            return false
        }
    }

    private static func arePathRegionsSettled(_ path: RegionSharpnessPathResult) -> Bool {
        guard case .regions(let items) = path else { return true }
        for item in items {
            if item.unavailableBecause == .staleSource { return false }
            if item.score == nil && item.unavailableBecause == nil { return false }
        }
        return true
    }

    private static func representativeScore(
        in analysis: RegionSharpnessAnalysis, for kind: SharpnessRegionKind
    ) -> Double? {
        switch kind {
        case .eye:
            guard case .regions(let faceItems) = analysis.faces else { return nil }
            return primaryEyeScore(from: faceItems)
        case .face:
            guard case .regions(let faceItems) = analysis.faces else { return nil }
            return dominantFaceScore(from: faceItems)
        case .cameraAutofocus:
            guard case .regions(let afItems) = analysis.autofocus else { return nil }
            return highestAutofocusScore(from: afItems)
        }
    }

    /// Selects the primary face (`groupIndex`) that carries at least one usable eye, ranked by
    /// largest normalized face area, then returns the highest usable eye score on that face.
    private static func primaryEyeScore(from items: [RegionSharpnessEvidence]) -> Double? {
        let usableEyes = items.filter { $0.kind == .eye && isUsable($0) }
        guard !usableEyes.isEmpty else { return nil }

        var faceAreaByGroup: [Int: Double] = [:]
        for item in items where item.kind == .face {
            guard let groupIndex = item.groupIndex else { continue }
            let area = normalizedArea(item.region)
            if let existing = faceAreaByGroup[groupIndex] {
                faceAreaByGroup[groupIndex] = max(existing, area)
            } else {
                faceAreaByGroup[groupIndex] = area
            }
        }

        var eyesByGroup: [Int?: [RegionSharpnessEvidence]] = [:]
        for eye in usableEyes {
            eyesByGroup[eye.groupIndex, default: []].append(eye)
        }

        let summaries: [(groupIndex: Int?, primaryArea: Double, bestEye: RegionSharpnessEvidence)] =
            eyesByGroup.compactMap { groupIndex, groupEyes in
                guard let bestEye = groupEyes.max(by: eyeEvidencePrecedes) else { return nil }
                let area =
                    if let groupIndex, let faceArea = faceAreaByGroup[groupIndex] {
                        faceArea
                    } else {
                        groupEyes.map { normalizedArea($0.region) }.max() ?? 0
                    }
                return (groupIndex: groupIndex, primaryArea: area, bestEye: bestEye)
            }

        let primary = summaries.max { lhs, rhs in
            if lhs.primaryArea != rhs.primaryArea {
                return lhs.primaryArea < rhs.primaryArea
            }
            let lhsGroup = lhs.groupIndex ?? Int.max
            let rhsGroup = rhs.groupIndex ?? Int.max
            if lhsGroup != rhsGroup {
                return lhsGroup > rhsGroup
            }
            return eyeEvidencePrecedes(lhs.bestEye, rhs.bestEye)
        }
        return primary?.bestEye.score?.tenengradMeanSquare
    }

    /// Selects the dominant usable face box by largest normalized area, breaking ties
    /// deterministically by `groupIndex`, score, and position.
    private static func dominantFaceScore(from items: [RegionSharpnessEvidence]) -> Double? {
        let usableFaces = items.filter { $0.kind == .face && isUsable($0) }
        return usableFaces.max(by: regionEvidencePrecedes)?.score?.tenengradMeanSquare
    }

    /// Selects the highest usable camera autofocus score, breaking ties deterministically.
    private static func highestAutofocusScore(from items: [RegionSharpnessEvidence]) -> Double? {
        let usableAF = items.filter { $0.kind == .cameraAutofocus && isUsable($0) }
        return usableAF.max { lhs, rhs in
            let lhsScore = lhs.score?.tenengradMeanSquare ?? 0
            let rhsScore = rhs.score?.tenengradMeanSquare ?? 0
            if lhsScore != rhsScore { return lhsScore < rhsScore }
            return regionEvidencePrecedes(lhs, rhs)
        }?.score?.tenengradMeanSquare
    }

    private static func isUsable(_ evidence: RegionSharpnessEvidence) -> Bool {
        guard evidence.unavailableBecause == nil, let score = evidence.score else { return false }
        return score.tenengradMeanSquare.isFinite
            && score.tenengradMeanSquare >= 0
            && score.sampledPixels > 0
    }

    private static func normalizedArea(_ region: NormalizedRegion) -> Double {
        guard region.width.isFinite, region.height.isFinite else { return 0 }
        return max(0, region.width) * max(0, region.height)
    }

    /// Ordering predicate returning true when `lhs` is strictly lower priority than `rhs`
    /// (for use with `max(by:)`: higher score wins, then larger area, then earlier position).
    private static func eyeEvidencePrecedes(
        _ lhs: RegionSharpnessEvidence, _ rhs: RegionSharpnessEvidence
    ) -> Bool {
        let lhsScore = lhs.score?.tenengradMeanSquare ?? 0
        let rhsScore = rhs.score?.tenengradMeanSquare ?? 0
        if lhsScore != rhsScore { return lhsScore < rhsScore }
        return positionPrecedes(lhs.region, rhs.region)
    }

    /// Ordering predicate returning true when `lhs` is strictly lower priority than `rhs`
    /// (larger area wins, then smaller `groupIndex`, then higher score, then earlier position).
    private static func regionEvidencePrecedes(
        _ lhs: RegionSharpnessEvidence, _ rhs: RegionSharpnessEvidence
    ) -> Bool {
        let lhsArea = normalizedArea(lhs.region)
        let rhsArea = normalizedArea(rhs.region)
        if lhsArea != rhsArea { return lhsArea < rhsArea }
        let lhsGroup = lhs.groupIndex ?? Int.max
        let rhsGroup = rhs.groupIndex ?? Int.max
        if lhsGroup != rhsGroup { return lhsGroup > rhsGroup }
        let lhsScore = lhs.score?.tenengradMeanSquare ?? 0
        let rhsScore = rhs.score?.tenengradMeanSquare ?? 0
        if lhsScore != rhsScore { return lhsScore < rhsScore }
        return positionPrecedes(lhs.region, rhs.region)
    }

    private static func positionPrecedes(_ lhs: NormalizedRegion, _ rhs: NormalizedRegion) -> Bool {
        if coordinateLoses(lhs.centerX, to: rhs.centerX) { return true }
        if coordinateLoses(rhs.centerX, to: lhs.centerX) { return false }
        return coordinateLoses(lhs.centerY, to: rhs.centerY)
    }

    private static func coordinateLoses(_ lhs: Double, to rhs: Double) -> Bool {
        if lhs.isNaN != rhs.isNaN { return lhs.isNaN }
        if lhs.isNaN { return false }
        return lhs > rhs
    }
}
