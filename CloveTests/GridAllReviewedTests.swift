import CloveCore
import Foundation
import Testing

@testable import Clove

@Suite("Grid all-reviewed completion state", .serialized)
@MainActor
struct GridAllReviewedTests {
    @Test func unmarkedEmptyingResolvesAllReviewedWhileAllAndOtherFiltersDoNot() async throws {
        let folder = TestLibrary.sampleFolderKey
        let fourStars = try #require(Rating(rawValue: 4))
        let photos = [
            makePhoto(
                folder: folder, stem: "p1", seconds: 1,
                marks: PhotoMarks(rating: fourStars),
                metadata: PhotoFilterMetadata(camera: "ILCE-1M2")),
            makePhoto(
                folder: folder, stem: "p2", seconds: 2,
                marks: PhotoMarks(rating: .rejected),
                metadata: PhotoFilterMetadata(camera: "ILCE-7M4")),
            makePhoto(
                folder: folder, stem: "p3", seconds: 3,
                marks: PhotoMarks(),
                metadata: PhotoFilterMetadata(camera: "ILCE-1M2")),
        ]
        let library = TestLibrary(photos: photos, groups: [])
        let model = BrowsingModel(library: library, similarGroupsEnabled: false)
        model.openFolder()

        // While scanFinished has not yet arrived, folder is opening and must never show allReviewed.
        #expect(!GridEmptyStateKind.isAllReviewed(browsing: model))
        #expect(
            GridEmptyStateKind.resolve(browsing: model, moveRejectsEnabled: true)
                == .filteredEmpty(isOpening: true, canClearFilters: false))
        try await waitFor("folder did not finish opening") { !model.isFolderOpening }

        // Default All filter: marking the last unmarked photo never triggers completion state.
        #expect(model.state.filter == .all)
        model.apply(.rating(fourStars), to: photos[2].id)
        await model.drainActions()
        #expect(model.photos.count == 3)
        #expect(model.state.filter == .all)
        #expect(!GridEmptyStateKind.isAllReviewed(browsing: model))
        #expect(
            GridEmptyStateKind.resolve(browsing: model, moveRejectsEnabled: true)
                == .filteredEmpty(isOpening: false, canClearFilters: false))
        #expect(
            GridScreen.showsMoveRejectsControl(
                moveRejectsEnabled: true,
                rejectedPhotoCount: model.rejectedPhotoCount,
                isFolderOpening: model.isFolderOpening,
                isMovingRejects: model.isMovingRejects,
                isSelecting: model.isSelecting,
                isShowingAllReviewed: GridEmptyStateKind.isAllReviewed(browsing: model)))
        #expect(
            GridScreen.showsFloatingMoveRejectsControl(
                isRegular: false,
                usesVerticalGridDock: false,
                route: .grid,
                showsMoveRejects: true))
        #expect(
            !GridScreen.showsFloatingMoveRejectsControl(
                isRegular: false,
                usesVerticalGridDock: false,
                route: .detail,
                showsMoveRejects: true))

        // Restore p3 to unmarked and switch to Unmarked filter.
        model.apply(.rating(.unrated), to: photos[2].id)
        await model.drainActions()
        model.setFilter(.unmarked)
        #expect(model.photos.map(\.id.stem) == ["p3"])
        #expect(!GridEmptyStateKind.isAllReviewed(browsing: model))

        // Unmarked + metadata filter emptying is a generic no-match, not all-reviewed.
        model.toggleCameraFilter("ILCE-7M4")
        #expect(model.photos.isEmpty)
        #expect(!GridEmptyStateKind.isAllReviewed(browsing: model))
        #expect(
            GridEmptyStateKind.resolve(browsing: model, moveRejectsEnabled: true)
                == .filteredEmpty(isOpening: false, canClearFilters: true))

        // Clear metadata filter so only Unmarked is active, then mark the last unmarked photo.
        model.clearMetadataFilter()
        #expect(model.photos.map(\.id.stem) == ["p3"])
        model.apply(.rating(fourStars), to: photos[2].id)
        await model.drainActions()
        #expect(model.photos.isEmpty)
        #expect(GridEmptyStateKind.isAllReviewed(browsing: model))
        #expect(
            !GridScreen.showsMoveRejectsControl(
                moveRejectsEnabled: true,
                rejectedPhotoCount: model.rejectedPhotoCount,
                isFolderOpening: model.isFolderOpening,
                isMovingRejects: model.isMovingRejects,
                isSelecting: model.isSelecting,
                isShowingAllReviewed: GridEmptyStateKind.isAllReviewed(browsing: model)))

        let expectedSummary = GridReviewSummary(
            totalCount: 3,
            highRatedCount: 2,
            ratedCount: 2,
            labelledOnlyCount: 0,
            rejectedCount: 1,
            moveRejectsEnabled: true)
        #expect(
            GridEmptyStateKind.resolve(browsing: model, moveRejectsEnabled: true)
                == .allReviewed(expectedSummary))

        // Unmarked + labelFilter synthetic guard never shows allReviewed.
        #expect(
            !GridEmptyStateKind.isAllReviewed(
                isFolderOpening: false,
                hasFolderContents: true,
                visiblePhotoCount: 0,
                filter: .unmarked,
                labelFilter: .green,
                metadataFilter: .none,
                placedPhotoCount: 3))
        #expect(
            GridEmptyStateKind.resolve(
                isFolderOpening: false,
                hasFolderContents: true,
                visiblePhotoCount: 0,
                filter: .unmarked,
                labelFilter: .green,
                metadataFilter: .none,
                hasActiveFilter: true,
                placedPhotos: model.allPlacedPhotos,
                rejectedPhotoCount: 1,
                moveRejectsEnabled: true)
                == .filteredEmpty(isOpening: false, canClearFilters: true))

        // Other empty filters (e.g. Rated 5★ when none are 5★) stay generic filteredEmpty.
        let fiveStars = try #require(Rating(rawValue: 5))
        model.setFilter(.ratedAtLeast(fiveStars))
        #expect(model.photos.isEmpty)
        #expect(!GridEmptyStateKind.isAllReviewed(browsing: model))
        #expect(
            GridEmptyStateKind.resolve(browsing: model, moveRejectsEnabled: true)
                == .filteredEmpty(isOpening: false, canClearFilters: true))

        // Show all photos behavior via setFilter(.all) restores full folder grid.
        model.setFilter(.all)
        #expect(model.state.filter == .all)
        #expect(!model.hasActiveFilter)
        #expect(model.photos.count == 3)
        #expect(!GridEmptyStateKind.isAllReviewed(browsing: model))

        // Empty folder and opening folder states never resolve to allReviewed.
        #expect(
            !GridEmptyStateKind.isAllReviewed(
                isFolderOpening: false,
                hasFolderContents: false,
                visiblePhotoCount: 0,
                filter: .unmarked,
                labelFilter: nil,
                metadataFilter: .none,
                placedPhotoCount: 0))
        #expect(
            GridEmptyStateKind.resolve(
                isFolderOpening: false,
                hasFolderContents: false,
                visiblePhotoCount: 0,
                filter: .unmarked,
                labelFilter: nil,
                metadataFilter: .none,
                hasActiveFilter: true,
                placedPhotos: [],
                rejectedPhotoCount: 0,
                moveRejectsEnabled: true) == .emptyFolder)

        #expect(
            !GridEmptyStateKind.isAllReviewed(
                isFolderOpening: true,
                hasFolderContents: true,
                visiblePhotoCount: 0,
                filter: .unmarked,
                labelFilter: nil,
                metadataFilter: .none,
                placedPhotoCount: 3))
        #expect(
            GridEmptyStateKind.resolve(
                isFolderOpening: true,
                hasFolderContents: true,
                visiblePhotoCount: 0,
                filter: .unmarked,
                labelFilter: nil,
                metadataFilter: .none,
                hasActiveFilter: true,
                placedPhotos: model.allPlacedPhotos,
                rejectedPhotoCount: 1,
                moveRejectsEnabled: true)
                == .filteredEmpty(isOpening: true, canClearFilters: false))
    }

    @Test func summaryCopyHandlesAllMarkBucketsPluralsAndLocalizations() {
        let single = GridReviewSummary(
            totalCount: 1, highRatedCount: 1, ratedCount: 1, labelledOnlyCount: 0,
            rejectedCount: 0, moveRejectsEnabled: true)
        #expect(single.localizedTitle(language: .english) == "1 photo reviewed")
        #expect(single.localizedTitle(language: .simplifiedChinese) == "1 张照片已审阅")
        #expect(single.localizedTitle(language: .traditionalChinese) == "1 張相片已審閱")
        #expect(single.localizedSubtitle(language: .english) == "1 ★4+")
        #expect(single.localizedSubtitle(language: .simplifiedChinese) == "1 张 ★4+")
        #expect(!single.offersMoveRejects)

        let standard = GridReviewSummary(
            totalCount: 24, highRatedCount: 12, ratedCount: 16, labelledOnlyCount: 0,
            rejectedCount: 5, moveRejectsEnabled: true)
        #expect(standard.localizedTitle(language: .english) == "All 24 photos reviewed")
        #expect(standard.localizedTitle(language: .simplifiedChinese) == "全部 24 张照片已审阅")
        #expect(standard.localizedTitle(language: .traditionalChinese) == "全部 24 張相片已審閱")
        #expect(standard.localizedSubtitle(language: .english) == "12 ★4+ · 5 rejected")
        #expect(standard.localizedSubtitle(language: .simplifiedChinese) == "12 张 ★4+ · 5 张已淘汰")
        #expect(standard.localizedSubtitle(language: .traditionalChinese) == "12 張 ★4+ · 5 張已淘汰")
        #expect(standard.localizedMoveRejectsTitle(language: .english) == "Move 5 rejects")
        #expect(standard.localizedMoveRejectsTitle(language: .simplifiedChinese) == "整理 5 张淘汰片")
        #expect(standard.localizedMoveRejectsTitle(language: .traditionalChinese) == "整理 5 張淘汰片")
        #expect(standard.localizedShowAllTitle(language: .english) == "Show all photos")
        #expect(standard.localizedShowAllTitle(language: .simplifiedChinese) == "显示全部照片")
        #expect(standard.localizedShowAllTitle(language: .traditionalChinese) == "顯示全部相片")
        #expect(standard.offersMoveRejects)

        let formattedLarge = GridReviewSummary(
            totalCount: 1240, highRatedCount: 300, ratedCount: 300, labelledOnlyCount: 0,
            rejectedCount: 1, moveRejectsEnabled: true)
        #expect(formattedLarge.localizedTitle(language: .english) == "All 1,240 photos reviewed")
        #expect(
            formattedLarge.localizedTitle(language: .simplifiedChinese) == "全部 1,240 张照片已审阅")
        #expect(formattedLarge.localizedMoveRejectsTitle(language: .english) == "Move 1 reject")
        #expect(
            formattedLarge.localizedMoveRejectsTitle(language: .simplifiedChinese)
                == "整理 1 张淘汰片")

        let rejectsOnly = GridReviewSummary(
            totalCount: 5, highRatedCount: 0, ratedCount: 0, labelledOnlyCount: 0,
            rejectedCount: 5, moveRejectsEnabled: false)
        #expect(rejectsOnly.localizedSubtitle(language: .english) == "5 rejected")
        #expect(rejectsOnly.localizedSubtitle(language: .simplifiedChinese) == "5 张已淘汰")
        #expect(!rejectsOnly.offersMoveRejects)

        let lowRatedAndRejects = GridReviewSummary(
            totalCount: 13, highRatedCount: 0, ratedCount: 8, labelledOnlyCount: 0,
            rejectedCount: 5, moveRejectsEnabled: true)
        #expect(lowRatedAndRejects.localizedSubtitle(language: .english) == "8 rated · 5 rejected")
        #expect(
            lowRatedAndRejects.localizedSubtitle(language: .simplifiedChinese)
                == "8 张已评分 · 5 张已淘汰")

        let lowRatedOnly = GridReviewSummary(
            totalCount: 8, highRatedCount: 0, ratedCount: 8, labelledOnlyCount: 0,
            rejectedCount: 0, moveRejectsEnabled: true)
        #expect(lowRatedOnly.localizedSubtitle(language: .english) == "8 rated")
        #expect(lowRatedOnly.localizedSubtitle(language: .simplifiedChinese) == "8 张已评分")

        let labelledOnly = GridReviewSummary(
            totalCount: 6, highRatedCount: 0, ratedCount: 0, labelledOnlyCount: 6,
            rejectedCount: 0, moveRejectsEnabled: true)
        #expect(labelledOnly.localizedSubtitle(language: .english) == "6 labeled")
        #expect(labelledOnly.localizedSubtitle(language: .simplifiedChinese) == "6 张已加标签")
        #expect(labelledOnly.localizedSubtitle(language: .traditionalChinese) == "6 張已加標籤")

        let labelledAndRejected = GridReviewSummary(
            totalCount: 11, highRatedCount: 0, ratedCount: 0, labelledOnlyCount: 6,
            rejectedCount: 5, moveRejectsEnabled: true)
        #expect(
            labelledAndRejected.localizedSubtitle(language: .english) == "6 labeled · 5 rejected")
        #expect(
            labelledAndRejected.localizedSubtitle(language: .simplifiedChinese)
                == "6 张已加标签 · 5 张已淘汰")
    }

    @Test func moveRejectsFlowFromCompletionPreparesConfirmationForRemainingRejects()
        async throws
    {
        let folder = TestLibrary.sampleFolderKey
        let fourStars = try #require(Rating(rawValue: 4))
        let p1 = makePhoto(
            folder: folder, stem: "p1", seconds: 1, marks: PhotoMarks(rating: fourStars))
        let p2 = makePhoto(
            folder: folder, stem: "p2", seconds: 2, marks: PhotoMarks(rating: .rejected))
        let library = TestLibrary(photos: [p1, p2], groups: [])
        let model = BrowsingModel(library: library, similarGroupsEnabled: false)
        model.openFolder()
        try await waitFor("folder did not finish opening") { !model.isFolderOpening }
        model.setFilter(.unmarked)
        #expect(model.photos.isEmpty)
        #expect(model.rejectedPhotoCount == 1)

        let flow = MoveRejectsFlow(browsing: model)
        await flow.planIfNeeded(
            configuration: RejectMoveConfiguration(settings: SettingsStore.sample.settings))
        guard case .confirming(let plan) = flow.stage else {
            Issue.record("Expected MoveRejectsFlow to enter confirming stage")
            return
        }
        #expect(plan.photoCount == 1)

        await withCheckedContinuation { continuation in
            flow.move(plan) {
                continuation.resume()
            }
        }
        #expect(model.rejectedPhotoCount == 0)
        #expect(model.lastRejectMove != nil)
    }

    private func makePhoto(
        folder: FolderIdentity,
        stem: String,
        seconds: TimeInterval,
        marks: PhotoMarks = PhotoMarks(),
        metadata: PhotoFilterMetadata = .empty
    ) -> GridPhoto {
        GridPhoto(
            id: PhotoIdentity(folderID: folder, relativeFolderPath: "", stem: stem),
            fileName: "\(stem).ARW",
            time: .known(
                PhotoTime(
                    captureTime: Date(timeIntervalSince1970: 1_760_000_000 + seconds),
                    hasUTCOffset: true)),
            marks: marks,
            metadata: metadata)
    }
}
