import CloveCore
import CloveImaging
import Foundation
import Testing

@testable import Clove

@Suite(.serialized)
@MainActor
struct FolderPreparationPresentationTests {
    @Test func gridSubtitleShowsPhotoCountAndFiltersInsteadOfFindingSimilarShotsDuringGrouping()
        async throws
    {
        let library = try #require(
            TestLibrary.forLaunch(
                environment: [
                    TestLibrary.launchVariable: "1",
                    "CLOVE_TEST_LIBRARY_OPENING": "grouping",
                ]) as? TestLibrary)
        let model = BrowsingModel(library: library)
        model.openFolder()
        try await waitFor("grouping progress applied to model") {
            model.isFindingSimilarShots
                && model.groupingProgress == .analyzing(completed: 12, total: 24)
                && model.readingProgress == nil
        }

        // Subtitle helper returns real photo count and active filter counts while grouping runs.
        #expect(
            GridScreen.subtitleText(browsing: model, isSelecting: false, isRegular: false)
                == "36 photos")
        #expect(
            GridScreen.subtitleText(browsing: model, isSelecting: false, isRegular: true)
                == "36 photos")

        model.setFilter(.rejected)
        let rejectedCount = model.photos.count
        #expect(
            GridScreen.subtitleText(browsing: model, isSelecting: false, isRegular: false)
                == "Rejected · \(rejectedCount)")
        model.setFilter(.all)

        // Grouping never renders a static 100% top progress line; only scanning shows the line.
        let activeLine = GridScreen.progressLineState(browsing: model, similarGroupsEnabled: true)
        #expect(activeLine.progress == nil)
        #expect(activeLine.tone == .reading)

        // Pausing via location loss / waitingReason also keeps progress line hidden.
        library.reportLocationLoss(.externalVolumeDisconnected)
        try await waitFor("waiting reason applied to model") {
            model.preparationStatus.waitingReason != nil
        }
        let pausedLine = GridScreen.progressLineState(browsing: model, similarGroupsEnabled: true)
        #expect(pausedLine.progress == nil)
        #expect(pausedLine.tone == .reading)

        // Scanning/reading progress still renders the top ProgressLine with tone .reading.
        let readingLibrary = try #require(
            TestLibrary.forLaunch(
                environment: [
                    TestLibrary.launchVariable: "1",
                    "CLOVE_TEST_LIBRARY_OPENING": "reading",
                ]) as? TestLibrary)
        let readingModel = BrowsingModel(library: readingLibrary)
        readingModel.openFolder()
        try await waitFor("reading progress applied to model") {
            readingModel.readingProgress != nil
        }
        let readingLine = GridScreen.progressLineState(
            browsing: readingModel, similarGroupsEnabled: true)
        let readingProgress = try #require(readingLine.progress)
        #expect(abs(readingProgress - (12.0 / 36.0)) < 0.001)
        #expect(readingLine.tone == .reading)
    }

    @Test func accessibilityAndSummaryTextReportHonestCountsAndStates() {
        let folder = FolderIdentity(rawValue: "presentation-states")

        let enumerating = FolderPreparationStatus(
            folder: folder,
            folderName: "Coastal light",
            generation: 1,
            isEnumerating: true,
            isPartialScan: false,
            waitingReason: nil,
            totalPhotos: 0,
            analysis: FolderPreparationTaskCounts(),
            previews: FolderPreparationTaskCounts(),
            readyForBothCount: 0,
            bothSettledCount: 0,
            issues: [])
        #expect(enumerating.phase == .enumeratingUnknown)
        #expect(
            FolderPreparationAccessibility.indicatorAccessibilityValue(for: enumerating)
                == "Scanning folder")
        #expect(FolderPreparationAccessibility.summaryText(for: enumerating) == "Scanning folder…")
        #expect(
            FolderPreparationAccessibility.detailsHeading() == "Preparing folder")
        #expect(
            FolderPreparationAccessibility.headerSummaryText(
                folderName: "Coastal light", status: enumerating)
                == "Coastal light · Scanning folder…")
        #expect(
            FolderPreparationAccessibility.readyForBothText(for: enumerating)
                == "Scanning folder…")
        #expect(
            FolderPreparationAccessibility.analysisRowTitle() == "Face & focus analysis")
        #expect(
            FolderPreparationAccessibility.previewsRowTitle() == "Preview optimization")
        #expect(
            FolderPreparationAccessibility.reassuranceFooterText()
                == "You can keep browsing. The current photo is prioritized. Originals are unchanged."
        )
        #expect(
            FolderPreparationAccessibility.analysisCountText(for: enumerating)
                == "Waiting for photo count")
        #expect(
            FolderPreparationAccessibility.previewsCountText(for: enumerating)
                == "Waiting for photo count")

        let preparing = FolderPreparationStatus(
            folder: folder,
            folderName: "Coastal light",
            generation: 1,
            isEnumerating: false,
            isPartialScan: false,
            waitingReason: nil,
            totalPhotos: 36,
            analysis: FolderPreparationTaskCounts(completed: 18),
            previews: FolderPreparationTaskCounts(completed: 29),
            readyForBothCount: 15,
            bothSettledCount: 15,
            issues: [])
        #expect(preparing.phase == .preparing)
        #expect(FolderPreparationAccessibility.summaryText(for: preparing) == "15 of 36 ready")
        #expect(
            FolderPreparationAccessibility.headerSummaryText(
                folderName: "Coastal light", status: preparing)
                == "Coastal light · 36 photos")
        #expect(
            FolderPreparationAccessibility.readyForBothText(for: preparing)
                == "15 photos ready for both")
        #expect(
            FolderPreparationAccessibility.analysisCountText(for: preparing) == "18 of 36 analyzed")
        #expect(
            FolderPreparationAccessibility.previewsCountText(for: preparing) == "29 of 36 prepared")

        let waitingMemory = FolderPreparationStatus(
            folder: folder,
            folderName: "Coastal light",
            generation: 1,
            isEnumerating: false,
            isPartialScan: false,
            waitingReason: .memoryPressure,
            totalPhotos: 36,
            analysis: FolderPreparationTaskCounts(completed: 18),
            previews: FolderPreparationTaskCounts(completed: 29),
            readyForBothCount: 15,
            bothSettledCount: 15,
            issues: [])
        #expect(waitingMemory.phase == .waiting(.memoryPressure))
        #expect(
            FolderPreparationAccessibility.indicatorAccessibilityValue(for: waitingMemory)
                == "Paused for memory, 15 of 36 ready")

        let waitingDisconnected = FolderPreparationStatus(
            folder: folder,
            folderName: "Coastal light",
            generation: 1,
            isEnumerating: false,
            isPartialScan: false,
            waitingReason: .folderUnavailable(.externalVolumeDisconnected),
            totalPhotos: 0,
            analysis: FolderPreparationTaskCounts(),
            previews: FolderPreparationTaskCounts(),
            readyForBothCount: 0,
            bothSettledCount: 0,
            issues: [])
        #expect(
            FolderPreparationAccessibility.indicatorAccessibilityValue(for: waitingDisconnected)
                == "Paused · drive disconnected")

        let complete = FolderPreparationStatus(
            folder: folder,
            folderName: "Coastal light",
            generation: 1,
            isEnumerating: false,
            isPartialScan: false,
            waitingReason: nil,
            totalPhotos: 36,
            analysis: FolderPreparationTaskCounts(completed: 36),
            previews: FolderPreparationTaskCounts(completed: 36),
            readyForBothCount: 36,
            bothSettledCount: 36,
            issues: [])
        #expect(complete.phase == .complete)
        #expect(
            FolderPreparationAccessibility.indicatorAccessibilityValue(for: complete)
                == "Complete, 36 of 36 ready")

        let withIssues = FolderPreparationStatus(
            folder: folder,
            folderName: "Coastal light",
            generation: 1,
            isEnumerating: false,
            isPartialScan: false,
            waitingReason: nil,
            totalPhotos: 36,
            analysis: FolderPreparationTaskCounts(completed: 34, failed: 1, deferred: 1),
            previews: FolderPreparationTaskCounts(completed: 35, unsupported: 1),
            readyForBothCount: 34,
            bothSettledCount: 36,
            issues: [])
        #expect(withIssues.phase == .completeWithIssues)
        #expect(
            FolderPreparationAccessibility.taskIssueSummary(withIssues.analysis)
                == "1 failed · 1 deferred")
        #expect(
            FolderPreparationAccessibility.taskIssueSummary(withIssues.previews) == "1 unsupported")
        #expect(
            FolderPreparationAccessibility.indicatorAccessibilityValue(for: withIssues).contains(
                "34 of 36 ready"))
        #expect(FolderPreparationAccessibility.canRetryIssues(for: withIssues))

        var pausedWithIssues = withIssues
        pausedWithIssues.waitingReason = .memoryPressure
        #expect(pausedWithIssues.hasRetryableIssues)
        #expect(!FolderPreparationAccessibility.canRetryIssues(for: pausedWithIssues))

        var disconnectedWithIssues = withIssues
        disconnectedWithIssues.waitingReason = .folderUnavailable(.externalVolumeDisconnected)
        #expect(!FolderPreparationAccessibility.canRetryIssues(for: disconnectedWithIssues))

        let unsupportedOnly = FolderPreparationStatus(
            folder: folder,
            folderName: "Coastal light",
            generation: 1,
            isEnumerating: false,
            isPartialScan: false,
            waitingReason: nil,
            totalPhotos: 36,
            analysis: FolderPreparationTaskCounts(completed: 36),
            previews: FolderPreparationTaskCounts(completed: 35, unsupported: 1),
            readyForBothCount: 35,
            bothSettledCount: 36,
            issues: [])
        #expect(!unsupportedOnly.hasRetryableIssues)
        #expect(!FolderPreparationAccessibility.canRetryIssues(for: unsupportedOnly))

        // Grouping reflects determinate, active, and paused VoiceOver states when prep is .complete or .idle.
        #expect(
            FolderPreparationAccessibility.indicatorAccessibilityValue(
                for: .idle, isFindingSimilarShots: true) == "Finding similar shots")
        #expect(
            FolderPreparationAccessibility.indicatorAccessibilityValue(
                for: .idle, isFindingSimilarShots: true,
                groupingProgress: .analyzing(completed: 12, total: 24))
                == "Finding similar shots, 12 of 24 analyzed")
        #expect(
            FolderPreparationAccessibility.indicatorAccessibilityValue(
                for: complete, isFindingSimilarShots: true) == "Finding similar shots")
        #expect(
            FolderPreparationAccessibility.indicatorAccessibilityValue(
                for: complete, isFindingSimilarShots: true,
                groupingProgress: .analyzing(completed: 5, total: 10))
                == "Finding similar shots, 5 of 10 analyzed")
        var pausedComplete = complete
        pausedComplete.waitingReason = .memoryPressure
        #expect(
            FolderPreparationAccessibility.indicatorAccessibilityValue(
                for: pausedComplete, isFindingSimilarShots: true,
                groupingProgress: .analyzing(completed: 5, total: 10)) == "Paused for memory")
        var disconnectedComplete = complete
        disconnectedComplete.waitingReason = .folderUnavailable(.externalVolumeDisconnected)
        #expect(
            FolderPreparationAccessibility.indicatorAccessibilityValue(
                for: disconnectedComplete, isFindingSimilarShots: true,
                groupingProgress: .analyzing(completed: 5, total: 10))
                == "Paused · drive disconnected")

        // Grouping status text covers scanning/.idle, determinate analyzing, paused, and complete.
        #expect(
            FolderPreparationAccessibility.groupingStatusText(
                for: enumerating, progress: .idle, groupCount: 0, isScanning: true)
                == "Waiting for photo count")
        #expect(
            FolderPreparationAccessibility.groupingStatusText(
                for: complete, progress: .idle, groupCount: 0, isScanning: false)
                == "Waiting for photo count")
        #expect(
            FolderPreparationAccessibility.groupingStatusText(
                for: complete, progress: .analyzing(completed: 12, total: 24))
                == "12 of 24 analyzed")
        #expect(
            FolderPreparationAccessibility.groupingStatusText(
                for: complete, progress: .analyzing(completed: 0, total: 0))
                == "Finding similar shots…")
        #expect(
            FolderPreparationAccessibility.groupingStatusText(
                for: pausedComplete, progress: .analyzing(completed: 12, total: 24))
                == "Paused")
        #expect(
            FolderPreparationAccessibility.groupingStatusText(
                for: complete, progress: .complete, groupCount: 0) == "0 groups")
        #expect(
            FolderPreparationAccessibility.groupingStatusText(
                for: complete, progress: .complete, groupCount: 1) == "1 group")
        #expect(
            FolderPreparationAccessibility.groupingStatusText(
                for: complete, progress: .complete, groupCount: 3) == "3 groups")

        // FolderGroupingProgress helpers report active state and clamped fractions cleanly.
        #expect(!FolderGroupingProgress.idle.isAnalyzing)
        #expect(FolderGroupingProgress.idle.fraction == nil)
        #expect(!FolderGroupingProgress.complete.isAnalyzing)
        #expect(FolderGroupingProgress.complete.fraction == nil)
        #expect(FolderGroupingProgress.analyzing(completed: 0, total: 0).isAnalyzing)
        #expect(FolderGroupingProgress.analyzing(completed: 0, total: 0).fraction == nil)
        #expect(FolderGroupingProgress.analyzing(completed: 6, total: 24).fraction == 0.25)
        #expect(FolderGroupingProgress.analyzing(completed: -2, total: 10).fraction == 0)
        #expect(FolderGroupingProgress.analyzing(completed: 15, total: 10).fraction == 1)
    }

    @Test func browsingModelRetryPreparationIssuesResolvesSampleIssuesAndBlocksWhenDisconnected()
        async throws
    {
        let library = try #require(
            TestLibrary.forLaunch(
                environment: [
                    TestLibrary.launchVariable: "1",
                    TestLibrary.preparationVariable: "issues",
                ]) as? TestLibrary)
        let browsing = BrowsingModel(library: library)
        browsing.openFolder()
        #expect(browsing.preparationStatus.phase == .completeWithIssues)
        #expect(browsing.preparationStatus.canRetryIssues)
        #expect(library.preparationRetryCount == 0)

        await browsing.retryPreparationIssues()
        try await waitFor("preparation issues resolved after retry") {
            browsing.preparationStatus.phase == .complete
                && browsing.preparationStatus.issues.isEmpty
        }
        #expect(library.preparationRetryCount == 1)
        #expect(!browsing.preparationStatus.canRetryIssues)

        // Disconnected library blocks retry even if issues exist.
        let disconnectedLibrary = try #require(
            TestLibrary.forLaunch(
                environment: [
                    TestLibrary.launchVariable: "1",
                    TestLibrary.preparationVariable: "issues",
                ]) as? TestLibrary)
        let disconnectedModel = BrowsingModel(library: disconnectedLibrary)
        disconnectedModel.openFolder()
        disconnectedLibrary.reportLocationLoss(.externalVolumeDisconnected)
        try await waitFor("location loss applied to browsing model") {
            disconnectedModel.folderLocationLoss != nil
        }
        await disconnectedModel.retryPreparationIssues()
        #expect(disconnectedLibrary.preparationRetryCount == 0)
    }

    @Test func completionDismissalSharedOnBrowsingModelAndResetsWhenNoLongerComplete() {
        let library = TestLibrary.forLaunch(
            environment: [
                TestLibrary.launchVariable: "1",
                TestLibrary.preparationVariable: "complete",
            ])
        let browsing = BrowsingModel(library: library)
        browsing.openFolder()
        #expect(browsing.preparationStatus.phase == .complete)
        #expect(browsing.showsPreparationIndicator)

        // Mismatched folder or generation cannot dismiss the active folder's indicator.
        browsing.dismissPreparationCompletion(
            folder: FolderIdentity(rawValue: "wrong"),
            generation: browsing.preparationStatus.generation)
        #expect(browsing.showsPreparationIndicator)

        browsing.dismissPreparationCompletion(
            folder: browsing.preparationStatus.folder,
            generation: browsing.preparationStatus.generation + 1)
        #expect(browsing.showsPreparationIndicator)

        // Matching dismissal withdraws indicator for both Grid and Detail.
        browsing.dismissPreparationCompletion(
            folder: browsing.preparationStatus.folder,
            generation: browsing.preparationStatus.generation)
        #expect(!browsing.showsPreparationIndicator)
    }

    @Test func groupingProgressKeepsPreparationIndicatorVisibleUntilGroupingEnds()
        async throws
    {
        let library = GroupingPresentationStubLibrary()
        let browsing = BrowsingModel(library: library)
        browsing.openFolder()
        try await waitFor("stub folder completed initial preparation") {
            browsing.preparationStatus.phase == .complete
        }

        // Dismiss completion first, as happens after the initial open finishes.
        browsing.dismissPreparationCompletion(
            folder: browsing.preparationStatus.folder,
            generation: browsing.preparationStatus.generation)
        #expect(!browsing.showsPreparationIndicator)

        // Running grouping again re-shows the indicator even while prep status is .complete.
        library.emit(.groupingProgress(.analyzing(completed: 2, total: 10)))
        try await waitFor("grouping progress started on browsing model") {
            browsing.isGroupingInProgress && browsing.groupingFraction == 0.2
        }
        #expect(browsing.showsPreparationIndicator)

        // Completion dismissal must not hide the indicator while grouping is running.
        browsing.dismissPreparationCompletion(
            folder: browsing.preparationStatus.folder,
            generation: browsing.preparationStatus.generation)
        #expect(browsing.showsPreparationIndicator)

        // Also stays visible when preparationStatus is .idle and grouping is active.
        let idleLibrary = GroupingPresentationStubLibrary(initialPhaseIdle: true)
        let idleModel = BrowsingModel(library: idleLibrary)
        idleModel.openFolder()
        #expect(idleModel.preparationStatus.phase == .idle)
        #expect(!idleModel.showsPreparationIndicator)
        idleLibrary.emit(.groupingProgress(.analyzing(completed: 1, total: 4)))
        try await waitFor("idle folder shows indicator during grouping") {
            idleModel.isGroupingInProgress && idleModel.showsPreparationIndicator
        }

        // Turning off similarGroupsEnabled stops showing grouping progress immediately.
        await idleModel.setSimilarGroupsEnabled(false)
        #expect(!idleModel.isGroupingInProgress)
        #expect(idleModel.groupingProgress == .idle)
        #expect(!idleModel.showsPreparationIndicator)

        // scanStarted resets groupingProgress back to .idle.
        idleLibrary.emit(.groupingProgress(.analyzing(completed: 2, total: 4)))
        await idleModel.setSimilarGroupsEnabled(true)
        try await waitFor("re-enabled grouping progress observed") {
            idleModel.isGroupingInProgress
        }
        idleLibrary.emit(.scanStarted)
        try await waitFor("scanStarted cleared grouping progress") {
            idleModel.groupingProgress == .idle && !idleModel.isGroupingInProgress
        }

        var pausedStatus = browsing.preparationStatus
        pausedStatus.waitingReason = .memoryPressure
        library.emit(.preparation(pausedStatus))
        try await waitFor("waiting reason applied to browsing model") {
            browsing.preparationStatus.waitingReason == .memoryPressure
        }
        pausedStatus.waitingReason = nil
        library.emit(.preparation(pausedStatus))
        library.emit(.groupingProgress(.complete))
        try await waitFor {
            !browsing.isGroupingInProgress && browsing.preparationStatus.waitingReason == nil
        }

        // Leaving the folder resets groupingProgress to .idle.
        library.emit(.groupingProgress(.analyzing(completed: 1, total: 4)))
        await browsing.setSimilarGroupsEnabled(true)
        try await waitFor("grouping active before leaveFolder") {
            browsing.isGroupingInProgress
        }
        browsing.back()
        #expect(browsing.groupingProgress == .idle)
    }

    @Test func preparationAccessibilityHelpersMatchActivePausedAndIssueStates() {
        let idle = FolderPreparationStatus.idle
        #expect(!FolderPreparationAccessibility.isActive(for: idle, isGroupingInProgress: false))
        #expect(
            !FolderPreparationAccessibility.shouldShowInfoSheetPreparationRow(
                for: idle, isGroupingInProgress: false))
        #expect(FolderPreparationAccessibility.isActive(for: idle, isGroupingInProgress: true))
        #expect(
            FolderPreparationAccessibility.shouldShowInfoSheetPreparationRow(
                for: idle, isGroupingInProgress: true))

        var preparing = FolderPreparationStatus.idle
        preparing.totalPhotos = 10
        preparing.readyForBothCount = 4
        #expect(
            FolderPreparationAccessibility.isActive(for: preparing, isGroupingInProgress: false))
        #expect(
            FolderPreparationAccessibility.inlineProgressFraction(
                for: preparing, isGroupingInProgress: false, groupingProgress: .idle) == 0.4)
        #expect(
            FolderPreparationAccessibility.infoSheetSummaryText(
                for: preparing, isGroupingInProgress: false, groupingProgress: .idle)
                == "4 of 10 ready")

        var paused = preparing
        paused.waitingReason = .memoryPressure
        #expect(!FolderPreparationAccessibility.isActive(for: paused, isGroupingInProgress: false))
        #expect(
            FolderPreparationAccessibility.shouldShowInfoSheetPreparationRow(
                for: paused, isGroupingInProgress: false))
        #expect(
            FolderPreparationAccessibility.infoSheetSummaryText(
                for: paused, isGroupingInProgress: false, groupingProgress: .idle)
                == "Paused for memory")

        var complete = FolderPreparationStatus.idle
        complete.totalPhotos = 10
        complete.readyForBothCount = 10
        complete.bothSettledCount = 10
        #expect(
            !FolderPreparationAccessibility.isActive(for: complete, isGroupingInProgress: false))
        #expect(
            !FolderPreparationAccessibility.shouldShowInfoSheetPreparationRow(
                for: complete, isGroupingInProgress: false))

        var completeWithIssues = complete
        completeWithIssues.analysis.failed = 2
        completeWithIssues.issues = [
            FolderPreparationIssue(
                photo: PhotoIdentity(
                    folderID: FolderIdentity(rawValue: "f"), relativeFolderPath: "", stem: "a"),
                fileName: "a.ARW",
                task: .analysis,
                reason: "Failed")
        ]
        #expect(
            !FolderPreparationAccessibility.isActive(
                for: completeWithIssues, isGroupingInProgress: false))
        #expect(
            FolderPreparationAccessibility.shouldShowInfoSheetPreparationRow(
                for: completeWithIssues, isGroupingInProgress: false))
        #expect(
            FolderPreparationAccessibility.infoSheetSummaryText(
                for: completeWithIssues, isGroupingInProgress: false, groupingProgress: .idle)
                == "2 issues")
    }
}

@MainActor
private final class GroupingPresentationStubLibrary: FolderLibrary {
    let folder = FolderIdentity(rawValue: "stub-grouping-prep")
    let openGeneration = 1
    let photos: [GridPhoto] = []
    let groups: [BrowsingGroup] = []
    private(set) var preparationStatus: FolderPreparationStatus
    let updates: AsyncStream<FolderLibraryUpdate>
    private let continuation: AsyncStream<FolderLibraryUpdate>.Continuation

    init(initialPhaseIdle: Bool = false) {
        (updates, continuation) = AsyncStream.makeStream(of: FolderLibraryUpdate.self)
        if initialPhaseIdle {
            preparationStatus = .idle
        } else {
            preparationStatus = FolderPreparationStatus(
                folder: folder,
                folderName: "Coastal light",
                generation: 1,
                isEnumerating: false,
                isPartialScan: false,
                waitingReason: nil,
                totalPhotos: 12,
                analysis: FolderPreparationTaskCounts(completed: 12),
                previews: FolderPreparationTaskCounts(completed: 12),
                readyForBothCount: 12,
                bothSettledCount: 12,
                issues: [])
        }
        continuation.yield(.scanStarted)
        continuation.yield(.preparation(preparationStatus))
        continuation.yield(.scanFinished(FolderScanSummary(photoCount: 12, status: .complete)))
    }

    func emit(_ update: FolderLibraryUpdate) {
        if case .preparation(let status) = update {
            preparationStatus = status
        }
        continuation.yield(update)
    }
}
