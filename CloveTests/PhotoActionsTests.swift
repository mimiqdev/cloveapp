import CloveCore
import Foundation
import Testing

@testable import Clove

@MainActor
struct PhotoActionsTests {
    @Test func moveRejectsToastShowsOnlyDetailsOnPartialFailureAndUndoOnSuccess() throws {
        let library = ControlledPhotoLibrary(rejected: ["a", "b"], stems: ["a", "b"])
        let browsing = BrowsingModel(library: library)
        browsing.openFolder()
        let a = library.identity("a")
        let b = library.identity("b")

        let fileA = RejectMoveFilePlan(
            role: .primary,
            source: URL(fileURLWithPath: "/Library/a.ARW"),
            destination: URL(fileURLWithPath: "/Library/_Rejected/a.ARW"))
        let fileB = RejectMoveFilePlan(
            role: .primary,
            source: URL(fileURLWithPath: "/Library/b.ARW"),
            destination: URL(fileURLWithPath: "/Library/_Rejected/b.ARW"))

        // 1. Full success: shows Undo action and no Details action.
        let successCompleted = CompletedRejectMove(
            result: RejectMoveResult(
                id: RejectMoveBatchID(),
                outcomes: [
                    .moved(
                        RejectMoveMovedSet(
                            identity: a, files: [fileA], removedStoredReject: true,
                            staleRejectRecord: nil)),
                    .moved(
                        RejectMoveMovedSet(
                            identity: b, files: [fileB], removedStoredReject: true,
                            staleRejectRecord: nil)),
                ]),
            rejectsFolderName: .defaultFolderName,
            folder: browsing.state.folder,
            openGeneration: browsing.openGeneration)

        let successPresentation = MoveRejectsToast.presentation(
            for: successCompleted, canUndo: true, language: .english)
        #expect(successPresentation.message == "Moved 2 to _Rejected")
        #expect(successPresentation.detail == nil)
        #expect(successPresentation.actionTitle == "Undo")
        #expect(successPresentation.actionKind == .undo)

        let disabledUndoPresentation = MoveRejectsToast.presentation(
            for: successCompleted, canUndo: false, language: .english)
        #expect(disabledUndoPresentation.actionTitle == nil)
        #expect(disabledUndoPresentation.actionKind == nil)

        // 2. Partial failure: shows only Details action and never Undo in the toast.
        let partialCompleted = CompletedRejectMove(
            result: RejectMoveResult(
                id: RejectMoveBatchID(),
                outcomes: [
                    .moved(
                        RejectMoveMovedSet(
                            identity: a, files: [fileA], removedStoredReject: true,
                            staleRejectRecord: nil)),
                    .failed(
                        RejectMoveFailedSet(
                            identity: b,
                            failure: RejectMoveFailure(
                                reason: .permissionLost, message: "Permission denied"),
                            files: [fileB])),
                ]),
            rejectsFolderName: .defaultFolderName,
            folder: browsing.state.folder,
            openGeneration: browsing.openGeneration)

        let partialPresentation = MoveRejectsToast.presentation(
            for: partialCompleted, canUndo: true, language: .english)
        #expect(partialPresentation.message == "Moved 1 to _Rejected")
        #expect(partialPresentation.detail == "1 couldn't be moved")
        #expect(partialPresentation.actionTitle == "Details")
        #expect(partialPresentation.actionKind == .details)

    }

    private func labelledGroupScenario() -> (
        BrowsingModel, ControlledPhotoLibrary, GroupFinishingPlan
    ) {
        let library = ControlledPhotoLibrary(rejected: [], stems: ["a", "b", "c", "d", "next"])
        let group = BrowsingGroup(
            id: GroupID(rawValue: "labelled-keep"),
            members: ["a", "b", "c", "d"].map { library.identity($0) })
        library.groups = [group]
        let model = BrowsingModel(library: library)
        model.openFolder()
        model.apply(.label(ColourLabel(colour: .green)), to: library.identity("a"))
        model.openGroup(group.id, on: library.identity("b"))
        let plan = GroupFinishingPlan(
            groupID: group.id, members: group.members, action: .rejectUnmarked,
            currentPhoto: library.identity("b"),
            marks: Dictionary(uniqueKeysWithValues: model.groupPhotos.map { ($0.id, $0.marks) }))
        return (model, library, plan)
    }

    @Test func aLabelledOnlyKeepFinishesInDetail() async {
        let (model, library, plan) = labelledGroupScenario()
        #expect(model.currentPhoto?.id == library.identity("b"))
        model.runGroupFinishing(plan)
        #expect(model.groupPhotos.allSatisfy { !$0.marks.isUnmarked })
        #expect(
            model.shownMarks(for: library.identity("a"))
                == PhotoMarks(label: ColourLabel(colour: .green)))
        #expect(model.state.route == .detail)
        #expect(model.state.currentPhoto == library.identity("b"))
        await model.drainActions()
        #expect(
            library.photos.first { $0.id == library.identity("a") }?.marks.label.colour == .green)
    }

    @Test func finishingUndoRestoresAllUnmarkedPhotosAndReturnsAfterAnAdvance() async {
        let (model, library, plan) = labelledGroupScenario()
        model.runGroupFinishing(plan)
        model.openPhoto(library.identity("next"))
        model.undoLastMark()
        #expect(model.currentPhoto?.id == library.identity("b"))
        #expect(
            model.groupPhotos.filter { $0.marks.isUnmarked }.map(\.id)
                == ["b", "c", "d"].map { library.identity($0) })
        #expect(model.shownMarks(for: library.identity("a")).label.colour == .green)
        #expect(!model.canUndoMark)
        await model.drainActions()
        #expect(library.photos.filter { $0.marks.isRejected }.isEmpty)
    }

    @Test func applyReturnsWhetherMarkHidPhotoFromActiveFilterAndFinishingReturnsCount()
        async throws
    {
        let library = ControlledPhotoLibrary(rejected: [], stems: ["a", "b", "c", "d"])
        let group = BrowsingGroup(
            id: GroupID(rawValue: "burst"),
            members: ["a", "b", "c"].map { library.identity($0) })
        library.groups = [group]
        let model = BrowsingModel(library: library)
        model.openFolder()
        model.openPhoto(library.identity("d"))

        // Under All filter, marking keeps the photo visible.
        #expect(!model.apply(.rating(.rejected), to: library.identity("d")))
        #expect(model.apply(.rating(.unrated), to: library.identity("d")) == false)

        // Under Unmarked filter, marking a photo hides it from the filtered list.
        model.setFilter(.unmarked)
        model.openPhoto(library.identity("d"))
        #expect(model.apply(.rating(.rejected), to: library.identity("d")))
        model.undoLastMark(restoringNavigation: true)
        #expect(model.currentPhoto?.id == library.identity("d"))

        // Under Green label filter, rating the photo stars keeps it visible.
        model.setFilter(.all)
        let fourStars = try #require(Rating(rawValue: 4))
        model.apply(.label(ColourLabel(colour: .green)), to: library.identity("a"))
        model.setLabelFilter(.green)
        #expect(!model.apply(.rating(fourStars), to: library.identity("a")))

        // Under >= 4 stars filter, clearing the rating hides it.
        model.setLabelFilter(.green)
        model.setFilter(.ratedAtLeast(fourStars))
        #expect(model.apply(.rating(.unrated), to: library.identity("a")))

        // Finishing returns the exact number of newly rejected photos.
        model.setFilter(.all)
        model.openGroup(group.id, on: library.identity("a"))
        let plan = GroupFinishingPlan(
            groupID: group.id, members: group.members, action: .rejectUnmarked,
            currentPhoto: library.identity("a"),
            marks: Dictionary(uniqueKeysWithValues: model.groupPhotos.map { ($0.id, $0.marks) }))
        #expect(model.runGroupFinishing(plan) == 2)
        #expect(model.runGroupFinishing(plan) == 0)
        await model.drainActions()
    }

    @Test func selectGroupPhotoIsANoOpWhenNotInGroupFocus() async throws {
        let library = ControlledPhotoLibrary(rejected: [], stems: ["a", "b", "c", "next"])
        let group = BrowsingGroup(
            id: GroupID(rawValue: "burst"),
            members: ["a", "b", "c"].map { library.identity($0) })
        library.groups = [group]
        let model = BrowsingModel(library: library)
        model.openFolder()
        library.reportScanFinished()
        try await waitFor { !model.isFolderOpening && model.photos.count == 4 }
        model.openGroup(group.id, on: library.identity("a"))
        #expect(model.expandedGroup == group.id)
        model.selectGroupPhoto(library.identity("b"))
        #expect(model.state.currentPhoto == library.identity("b"))

        model.collapseGroup()
        #expect(model.expandedGroup == nil)
        #expect(model.state.currentPhoto == library.identity("a"))

        // A stale group-member selection after collapse must never overwrite the Representative
        // Photo in Timeline (matches TLA+ SelectGroupPhoto expandedGroup /= None guard).
        model.selectGroupPhoto(library.identity("c"))
        #expect(model.expandedGroup == nil)
        #expect(model.state.currentPhoto == library.identity("a"))
        await model.drainActions()
    }

    @Test func detailUndoRecordsTheActionAndABatchReplacesItWithItsOwnUndoStep() async {
        let library = ControlledPhotoLibrary()
        let model = BrowsingModel(library: library)
        model.openFolder()
        let photo = library.identity("a")
        model.openPhoto(photo)
        model.apply(.label(ColourLabel(colour: .blue)), to: photo)
        #expect(model.canUndoMark)
        model.openPhoto(library.identity("b"))
        model.undoLastMark()
        #expect(model.currentPhoto?.id == photo)
        #expect(model.shownMarks(for: photo).label.isClear)
        #expect(!model.canUndoMark)
        model.apply(.rating(.rejected), to: photo)
        #expect(model.canUndoMark)
        model.toggleSelection(photo)
        model.applyBatch(.rating(.unrated), settings: AppSettings())
        #expect(model.canUndoMark)
        model.undoLastMark()
        #expect(model.shownMarks(for: photo).isRejected)
        #expect(!model.canUndoMark)
        await model.drainActions()
    }

    @Test func continuousSwipeWritesAndUndoesOncePerRelease() async throws {
        let library = ControlledPhotoLibrary()
        let model = BrowsingModel(library: library)
        model.openFolder()
        let photo = try #require(model.photos.first)
        model.openPhoto(photo.id)
        let three = try #require(Rating(rawValue: 3))
        model.apply(.rating(three), to: photo.id)
        await model.drainActions()
        let writesBefore = library.writes.count
        var advances = 0
        let detail = markingView(model, photo: photo, advanced: { advances += 1 })
        var session = MarkingSwipeSession(startingRating: three)
        session.update(travel: -10)
        session.update(travel: -120)
        session.update(travel: 75)
        session.update(travel: -40)
        #expect(model.shownMarks(for: photo.id).rating == three)
        #expect(library.writes.count == writesBefore)
        session.release(travel: -40)
        detail.applyMarkingSwipe(session.rating)
        #expect(model.shownMarks(for: photo.id).rating == .unrated)
        #expect(advances == 1)
        await model.drainActions()
        #expect(library.writes.count == writesBefore + 1)
        model.undoLastMark()
        #expect(model.shownMarks(for: photo.id).rating == three)
        #expect(!model.canUndoMark)
        await model.drainActions()
    }

    @Test func aTapShowsImmediatelyAndTwoQuickMarksWriteInOrder() async throws {
        let library = ControlledPhotoLibrary()
        let model = BrowsingModel(library: library)
        model.openFolder()
        let photo = library.identity("a")
        let three = try #require(Rating(rawValue: 3))
        library.heldPhoto = photo
        model.apply(.rating(three), to: photo)
        #expect(model.shownMarks(for: photo).rating == three)
        #expect(library.photos.first?.marks.rating == .unrated)
        try await waitFor { library.writing == photo }
        model.apply(.label(ColourLabel(colour: .blue)), to: photo)
        #expect(model.shownMarks(for: photo).label.colour == .blue)
        library.heldPhoto = nil
        await model.drainActions()
        #expect(
            library.writes.map(\.change) == [.rating(three), .label(ColourLabel(colour: .blue))])
        #expect(model.shownMarks(for: photo) == library.photos.first?.marks)
    }

    @Test func repeatedEqualEditsKeepTheNewestMarkWhileItsWriteWaits() async throws {
        let library = ControlledPhotoLibrary()
        let model = BrowsingModel(library: library)
        model.openFolder()
        let photo = library.identity("a")
        let three = try #require(Rating(rawValue: 3))
        library.heldPhoto = photo
        model.apply(.rating(three), to: photo)
        try await waitFor { library.writing == photo }
        model.apply(.rating(.unrated), to: photo)
        model.apply(.rating(three), to: photo)
        library.heldWriteNumber = 3
        library.heldPhoto = nil
        try await waitFor { library.writes.count == 2 }
        #expect(library.photos.first?.marks.rating == .unrated)
        #expect(model.shownMarks(for: photo).rating == three)
        library.heldWriteNumber = nil
        await model.drainActions()
        #expect(model.shownMarks(for: photo).rating == three)
        #expect(
            library.writes.map(\.change) == [.rating(three), .rating(.unrated), .rating(three)])
    }

    @Test func aFailedWriteRereadsTheFileAndDoesNotCarryItsFieldsForward() async throws {
        let library = ControlledPhotoLibrary()
        let model = BrowsingModel(library: library)
        model.openFolder()
        let photo = library.identity("a")
        let disk = PhotoMarks(rating: try #require(Rating(rawValue: 2)))
        library.failNext.insert(photo)
        library.rereadValues[photo] = disk
        model.apply(.label(ColourLabel(colour: .red)), to: photo)
        #expect(model.shownMarks(for: photo).label.colour == .red)
        await model.drainActions()
        #expect(library.rereads == [photo])
        #expect(model.shownMarks(for: photo) == disk)
        #expect(model.failureToastMessage == BrowsingModel.saveFailureToastMessage)
        #expect(BrowsingModel.saveFailureToastMessage == "Couldn't save the mark.")
        #expect(BrowsingModel.readFailureToastMessage == "Couldn't read some marks.")
        model.apply(.rating(.rejected), to: photo)
        await model.drainActions()
        #expect(library.writes.last?.change == .rating(.rejected))
        #expect(model.shownMarks(for: photo).label.isClear)
    }

    @Test func aBatchFailureShowsOneToastAndRestoresOnlyItsFailedPhoto() async throws {
        let library = ControlledPhotoLibrary()
        let model = BrowsingModel(library: library)
        model.openFolder()
        let a = library.identity("a")
        let b = library.identity("b")
        model.toggleSelection(a)
        model.toggleSelection(b)
        library.failNext = [a]
        let three = try #require(Rating(rawValue: 3))
        model.applyBatch(.rating(three), settings: AppSettings())
        await model.drainActions()
        #expect(model.shownMarks(for: a).rating == .unrated)
        #expect(model.shownMarks(for: b).rating == three)
        #expect(model.failureToastMessage == BrowsingModel.saveFailureToastMessage)
        #expect(model.failureToastBurst == 1)
        library.failNext = [a]
        model.apply(.label(ColourLabel(colour: .red)), to: a)
        await model.drainActions()
        #expect(model.failureToastBurst == 1)
        model.dismissFailureToast()
        library.failNext = [a]
        model.apply(.label(ColourLabel(colour: .blue)), to: a)
        await model.drainActions()
        #expect(model.failureToastBurst == 2)
    }

    @Test func leavingWithAHeldWriteShowsEntryWithoutWaiting() async throws {
        let library = ControlledPhotoLibrary()
        let model = BrowsingModel(library: library)
        model.openFolder()
        let photo = library.identity("a")
        library.heldPhoto = photo
        model.apply(.rating(.rejected), to: photo)
        try await waitFor { library.writing == photo }
        model.back()
        #expect(model.state.route == .entry)
        #expect(model.state.folder == nil)
        #expect(library.closeCount == 0)
        library.heldPhoto = nil
        await model.drainActions()
        try await waitFor { library.closeCount == 1 }
    }

    @Test func disconnectDropsPendingMarksAndStopsTheRemainingActions() async throws {
        let library = ControlledPhotoLibrary()
        let model = BrowsingModel(library: library)
        model.openFolder()
        let a = library.identity("a")
        let b = library.identity("b")
        library.heldPhoto = a
        model.apply(.rating(.rejected), to: a)
        try await waitFor { library.writing == a }
        model.apply(.label(ColourLabel(colour: .blue)), to: b)
        library.reportDriveLoss()
        try await waitFor { model.folderLocationLoss != nil }
        #expect(model.shownMarks(for: a) == PhotoMarks())
        #expect(model.shownMarks(for: b) == PhotoMarks())
        #expect(!model.canMark)
        library.failNext.insert(a)
        library.heldPhoto = nil
        await model.drainActions()
        #expect(library.writes.map(\.photo) == [a])
        #expect(model.failureToastMessage == nil)
    }

    @Test func disconnectedSwipesCannotMarkOrAdvanceAndReopenUsesFreshDiskMarks() async throws {
        let library = ControlledPhotoLibrary()
        let model = BrowsingModel(library: library)
        model.openFolder()
        let photo = try #require(model.photos.first)
        model.openPhoto(photo.id)
        library.reportDriveLoss()
        try await waitFor { model.folderLocationLoss != nil }
        var advances = 0
        let detail = markingView(model, photo: photo, advanced: { advances += 1 })
        detail.applyMarkingSwipe(.unrated)
        detail.applyMarkingSwipe(.rejected)
        #expect(!model.canMark)
        #expect(advances == 0)
        #expect(library.writes.isEmpty)
        library.reopenFailure = .locationUnavailable(FolderErrorChain(CocoaError(.fileNoSuchFile)))
        await model.reopenOpenFolder()
        #expect(!model.canMark)
        library.reopenFailure = nil
        let disk = PhotoMarks(rating: try #require(Rating(rawValue: 2)))
        library.rereadValues[photo.id] = disk
        await model.reopenOpenFolder()
        #expect(model.shownMarks(for: photo.id) == disk)
        #expect(model.canMark)
    }

    @Test func aSwipeDuringAMoveDoesNotMarkOrStartAutoAdvance() async throws {
        let library = ControlledPhotoLibrary()
        let model = BrowsingModel(library: library)
        model.openFolder()
        let photo = try #require(model.photos.first)
        let plan = try await model.planRejectMove(configuration: RejectMoveConfiguration())
        library.holdsMove = true
        model.runRejectMove(plan) { _ in }
        try await waitFor { library.isRunningMove }
        model.openPhoto(photo.id)
        var advances = 0
        let detail = markingView(model, photo: photo, advanced: { advances += 1 })
        detail.applyMarkingSwipe(.rejected)
        #expect(!model.canMark)
        #expect(advances == 0)
        library.holdsMove = false
        await model.drainActions()
        #expect(model.canMark)
    }

    @Test(arguments: [false, true])
    func disconnectLeavesARunningMoveToCompleteOnItsOwn(fails: Bool) async throws {
        let library = ControlledPhotoLibrary()
        let model = BrowsingModel(library: library)
        model.openFolder()
        let plan = try await model.planRejectMove(configuration: RejectMoveConfiguration())
        library.holdsMove = true
        library.failsMove = fails
        var results: [Result<RejectMoveResult, any Error>] = []
        model.runRejectMove(plan) { results.append($0) }
        try await waitFor { library.isRunningMove }
        defer { library.holdsMove = false }
        library.reportDriveLoss()
        try await waitFor { model.folderLocationLoss != nil }
        #expect(results.isEmpty)
        library.holdsMove = false
        await model.drainActions()
        #expect(results.count == 1)
        if fails {
            if case .failure(let error) = results.first {
                #expect(error is PhotoActionMoveFailure)
            } else {
                Issue.record("The running move must report its own error")
            }
        } else {
            #expect(try results.first?.get().movedIdentities == [library.identity("c")])
            let completed = try #require(model.lastRejectMove)
            #expect(completed.canUndo)
            #expect(model.isRejectMoveToastVisible)
            #expect(!model.canUndoRejectMove(completed))
        }
    }

    @Test func disconnectFailsAQueuedMoveWithoutRunningIt() async throws {
        let library = ControlledPhotoLibrary()
        let model = BrowsingModel(library: library)
        model.openFolder()
        let photo = library.identity("a")
        library.heldPhoto = photo
        model.apply(.rating(.rejected), to: photo)
        try await waitFor { library.writing == photo }
        defer { library.heldPhoto = nil }
        let plan = try await model.planRejectMove(configuration: RejectMoveConfiguration())
        var results: [Result<RejectMoveResult, any Error>] = []
        model.runRejectMove(plan) { results.append($0) }
        library.reportDriveLoss()
        try await waitFor { !results.isEmpty }
        #expect(results.count == 1)
        if case .failure(let error) = results.first {
            #expect(error as? RejectMoveRefusal == .disabled)
        } else {
            Issue.record("The dropped move must fail")
        }
        library.heldPhoto = nil
        await model.drainActions()
        #expect(library.moves.isEmpty)
        #expect(results.count == 1)
    }

    @Test func queuedMoveCannotConsumeALaterRejectOrMoveAPhotoWithALaterEdit() async throws {
        let library = ControlledPhotoLibrary(rejected: ["b", "c"])
        let model = BrowsingModel(library: library)
        model.openFolder()
        let a = library.identity("a")
        let b = library.identity("b")
        library.heldPhoto = a
        model.apply(.label(ColourLabel(colour: .red)), to: a)
        try await waitFor { library.writing == a }
        let preview = try await model.planRejectMove(configuration: RejectMoveConfiguration())
        model.runRejectMove(preview) { _ in }
        model.apply(.rating(.rejected), to: a)
        model.apply(.label(ColourLabel(colour: .blue)), to: b)
        library.heldPhoto = nil
        await model.drainActions()
        #expect(library.moves == [[library.identity("c")]])
        #expect(model.shownMarks(for: a).isRejected)
        #expect(model.shownMarks(for: b).label.colour == .blue)
    }

    @Test func aFailedClearDoesNotHoldBackARejectedPhotoFromALaterMove() async throws {
        let library = ControlledPhotoLibrary(rejected: ["a"])
        let model = BrowsingModel(library: library)
        model.openFolder()
        let a = library.identity("a")
        library.failNext.insert(a)
        model.apply(.rating(.unrated), to: a)
        await model.drainActions()
        #expect(model.shownMarks(for: a).isRejected)
        let preview = try await model.planRejectMove(configuration: RejectMoveConfiguration())
        model.runRejectMove(preview) { _ in }
        await model.drainActions()
        #expect(library.moves == [[a]])
    }

    @Test func toastUndoRestoresMovedSamplePhotos() async throws {
        let model = BrowsingModel(library: TestLibrary.sample)
        model.openFolder()
        let rejected = model.allPlacedPhotos.filter(\.marks.isRejected).map(\.id)
        #expect(!rejected.isEmpty)
        let plan = try await model.planRejectMove(configuration: RejectMoveConfiguration())
        model.runRejectMove(plan) { _ in }
        await model.drainActions()
        let completed = try #require(model.lastRejectMove)
        #expect(model.canUndoRejectMove(completed))
        for photo in rejected {
            #expect(!model.photos.contains { $0.id == photo })
        }
        model.undoRejectMove(completed)
        await model.drainActions()
        for photo in rejected {
            #expect(model.photos.contains { $0.id == photo && $0.marks.isRejected })
        }
    }

    @Test func leavingAndResumingTheSampleReadsItsStoredMarks() async throws {
        let library = TestLibrary.sample
        let model = BrowsingModel(library: library)
        model.openFolder()
        let photo = try #require(model.photos.first?.id)
        let recent = try #require(library.recents.first)
        model.apply(.label(ColourLabel(colour: .blue)), to: photo)
        model.back()
        #expect(model.state.route == .entry)
        await model.resume(recent)
        #expect(model.hasFolderContents)
        #expect(model.shownMarks(for: photo).label.colour == .blue)
    }

    @Test func aReopenRefusesNewMarksUntilItsGenerationIsInstalled() async throws {
        let library = ControlledPhotoLibrary()
        let model = BrowsingModel(library: library)
        model.openFolder()
        library.holdsReopen = true
        let reopen = Task { await model.reopenOpenFolder() }
        try await waitFor { library.isReopening }
        #expect(!model.canMark)
        model.apply(.rating(.rejected), to: library.identity("a"))
        #expect(library.writes.isEmpty)
        library.holdsReopen = false
        await reopen.value
        #expect(model.canMark)
    }

    private func markingView(
        _ model: BrowsingModel, photo: GridPhoto, advanced: @escaping () -> Void
    ) -> DetailMarkingView {
        DetailMarkingView(
            browsing: model, photo: photo, settings: AppSettings(), images: model.detailImages,
            order: model.photos,
            actions: DetailMarkingActions(
                apply: { change, photo in model.apply(change, to: photo.id) },
                marked: { _, _, _ in advanced() }, step: { _ in }, markingSwipeBegan: {}))
    }

    /// Issue #309: a filter that leaves at least two members visible keeps Group Focus, and one
    /// that drops the group below the two-visible-member threshold closes it.
    @Test func aFilterKeepsAValidGroupFocusAndClosesOneBelowTwoVisibleMembers() async throws {
        let library = ControlledPhotoLibrary(rejected: [], stems: ["a", "b", "c", "d"])
        let group = BrowsingGroup(
            id: GroupID(rawValue: "burst"),
            members: ["a", "b", "c"].map { library.identity($0) })
        library.groups = [group]
        let model = BrowsingModel(library: library)
        model.openFolder()
        library.reportScanFinished()
        try await waitFor { !model.isFolderOpening && model.photos.count == 4 }
        model.openGroup(group.id, on: library.identity("a"))
        #expect(model.expandedGroup == group.id)

        // Filtering alone never resets a group that still has two visible members.
        model.setFilter(.unmarked)
        #expect(model.expandedGroup == group.id)
        #expect(
            model.photos.map(\.id) == ["a", "b", "c", "d"].map { library.identity($0) })

        // One marked member still leaves two visible, so Group Focus stays.
        let three = try #require(Rating(rawValue: 3))
        model.apply(.rating(three), to: library.identity("a"))
        await model.drainActions()
        #expect(model.photos.map(\.id) == ["b", "c", "d"].map { library.identity($0) })
        #expect(model.expandedGroup == group.id)

        // A second marked member narrows the group to one visible member, below the threshold,
        // and Detail leaves Group Focus for Timeline.
        model.apply(.rating(three), to: library.identity("b"))
        await model.drainActions()
        #expect(model.photos.map(\.id) == ["c", "d"].map { library.identity($0) })
        #expect(model.expandedGroup == nil)
    }

    @Test func aMoveThatMovedNothingCannotUndoAndShowsDetails() async throws {
        let model = BrowsingModel(library: TestLibrary.sample(failingMoveStemSuffix: ""))
        model.openFolder()
        let plan = try await model.planRejectMove(configuration: RejectMoveConfiguration())
        model.runRejectMove(plan) { _ in }
        await model.drainActions()
        let completed = try #require(model.lastRejectMove)
        #expect(!completed.canUndo)
        #expect(!model.canUndoRejectMove(completed))
        #expect(model.isRejectMoveToastVisible)
        let copy = RejectMoveToast(
            result: completed.result, rejectsFolderName: completed.rejectsFolderName)
        #expect(copy.showsDetails)
    }

    @Test func clearingMarkCancelsPendingAdvanceAndStaysOnCurrentPhoto() async throws {
        let library = ControlledPhotoLibrary(rejected: [], stems: ["a", "b", "c"])
        let model = BrowsingModel(library: library)
        model.openFolder()
        let a = library.identity("a")
        let b = library.identity("b")
        model.openPhoto(a)

        let three = try #require(Rating(rawValue: 3))
        let timeline = DetailTimeline(photos: model.photos, groups: model.groups)
        let rules = MarkingInputRules(
            settings: AppSettings(
                autoAdvance: AutoAdvance(
                    destination: .nextPhoto,
                    triggers: AutoAdvanceTriggers(rating: true, reject: true, colourLabel: true))))
        let autoAdvance = MarkAutoAdvance()

        let positivePlan = timeline.autoAdvancePlan(
            after: .rating, change: MarkChange(rating: three), from: a, expandedGroup: nil,
            rules: rules)
        #expect(positivePlan.advances)
        autoAdvance.schedule(positivePlan) { target in
            if case .nextPhoto(let next) = target {
                model.openPhoto(next)
            }
        }
        model.apply(MarkChange(rating: three), to: a)

        try await Task.sleep(for: .milliseconds(80))

        // Clearing the rating before AutoAdvance.pause fires cancels the pending advance and stays.
        let clearPlan = timeline.autoAdvancePlan(
            after: .rating, change: MarkChange(rating: .unrated), from: a, expandedGroup: nil,
            rules: rules)
        #expect(!clearPlan.advances)
        autoAdvance.schedule(clearPlan) { target in
            if case .nextPhoto(let next) = target {
                model.openPhoto(next)
            }
        }
        model.apply(MarkChange(rating: .unrated), to: a)

        try await Task.sleep(for: .milliseconds(400))
        #expect(model.state.currentPhoto == a)
        #expect(model.state.currentPhoto != b)
        #expect(model.shownMarks(for: a).rating == .unrated)
        await model.drainActions()
    }
}
private struct PhotoActionMoveFailure: Error {}

@MainActor
final class ControlledPhotoLibrary: FolderLibrary {
    let folder: FolderIdentity
    private let recentID = UUID()
    var photos: [GridPhoto] = []
    var groups: [BrowsingGroup] = []
    let updates: AsyncStream<FolderLibraryUpdate>
    private let continuation: AsyncStream<FolderLibraryUpdate>.Continuation
    var openGeneration = 0
    var closeCount = 0
    var heldPhoto: PhotoIdentity?
    var heldWriteNumber: Int?
    var writing: PhotoIdentity?
    var failNext: Set<PhotoIdentity> = []
    var rereadValues: [PhotoIdentity: PhotoMarks] = [:]
    var rereads: [PhotoIdentity] = []
    var writes: [BatchMarkItem] = []
    var moves: [[PhotoIdentity]] = []
    var holdsMove = false
    var failsMove = false
    var isRunningMove = false
    var holdsReopen = false
    var isReopening = false
    var reopenFailure: FolderAccessFailure?

    init(rejected: Set<String> = ["c"], stems: [String] = ["a", "b", "c"]) {
        folder = FolderIdentity(rawValue: recentID.uuidString)
        (updates, continuation) = AsyncStream.makeStream()
        photos = stems.map { stem in
            GridPhoto(
                id: identity(stem), fileName: "\(stem).ARW", time: .unavailable,
                marks: PhotoMarks(rating: rejected.contains(stem) ? .rejected : .unrated))
        }
    }

    var recents: [RecentFolder] {
        [RecentFolder(id: recentID, bookmark: Data(), pathSummary: "/Library", lastOpened: Date())]
    }

    func identity(_ stem: String) -> PhotoIdentity {
        PhotoIdentity(folderID: folder, relativeFolderPath: "", stem: stem)
    }

    func apply(_ items: [BatchMarkItem]) async -> MarkBatchResult {
        var outcomes: [MarkChangeStatus] = []
        for item in items {
            writing = item.photo
            try? await waitFor { heldPhoto != item.photo && heldWriteNumber != writes.count + 1 }
            writes.append(item)
            let fails = heldPhoto == item.photo || failNext.remove(item.photo) != nil
            if !fails, let index = photos.firstIndex(where: { $0.id == item.photo }) {
                photos[index].marks = photos[index].marks.applying(item.change)
            }
            outcomes.append(
                MarkChangeStatus(
                    id: MarkChangeID(), identity: item.photo, requested: item.change,
                    state: fails
                        ? .failed(MarkWriteFailure(reason: .unknown, message: "Controlled failure"))
                        : .savedInSidecar))
        }
        writing = nil
        return MarkBatchResult(
            id: MarkBatchID(), change: items.first?.change ?? MarkChange(), outcomes: outcomes)
    }

    func rereadMarks(for identities: [PhotoIdentity]) async {
        rereads.append(contentsOf: identities)
        for index in photos.indices where identities.contains(photos[index].id) {
            if let marks = rereadValues[photos[index].id] { photos[index].marks = marks }
        }
    }

    func scannedSet(for photo: PhotoIdentity) -> ScannedPhotoSet? {
        guard
            let set = try? PhotoSet(
                folderID: folder, relativeFolderPath: "",
                rawURL: URL(fileURLWithPath: "/Library/\(photo.stem).ARW"))
        else { return nil }
        return ScannedPhotoSet(photoSet: set, sidecar: .absent, imageFiles: [])
    }

    func planRejectMove(
        configuration: RejectMoveConfiguration, rejected: [PhotoIdentity]
    ) async throws -> RejectMovePlan {
        let root = URL(fileURLWithPath: "/Library")
        let destination = root.appendingPathComponent("_Rejected")
        let sets = rejected.compactMap { scannedSet(for: $0) }
        return RejectMovePlan(
            rootURL: root, configuration: configuration, sets: sets,
            entries: sets.map { set in
                .ready(
                    RejectMoveSetPlan(
                        identity: set.id, relativeFolderPath: "", destinationFolder: destination,
                        files: [
                            RejectMoveFilePlan(
                                role: .primary, source: set.photoSet.primary.url,
                                destination: destination.appendingPathComponent(
                                    set.photoSet.primary.url.lastPathComponent))
                        ]))
            }, destinationURL: destination)
    }

    func runRejectMove(_ plan: RejectMovePlan) async throws -> RejectMoveResult {
        isRunningMove = true
        defer { isRunningMove = false }
        try await waitFor { !holdsMove }
        if failsMove { throw PhotoActionMoveFailure() }
        let ids = plan.readyEntries.map(\.identity)
        moves.append(ids)
        photos.removeAll { ids.contains($0.id) }
        return RejectMoveResult(
            id: RejectMoveBatchID(),
            outcomes: plan.readyEntries.map {
                .moved(
                    RejectMoveMovedSet(
                        identity: $0.identity, files: $0.files, removedStoredReject: false,
                        staleRejectRecord: nil))
            })
    }

    func reportDriveLoss() {
        continuation.yield(
            .locationLost(
                folder: folder,
                loss: FolderLocationLoss(reason: .externalVolumeDisconnected, date: Date()),
                generation: openGeneration))
    }

    /// Publishes the finished scan, so the model enables grouping and detail actions.
    func reportScanFinished() {
        continuation.yield(
            .scanFinished(FolderScanSummary(photoCount: photos.count, status: .complete)))
    }

    func closeFolder() async {
        closeCount += 1
        photos = []
        openGeneration += 1
    }

    func reopen(_ recent: RecentFolder) async -> FolderAccessFailure? {
        isReopening = true
        defer { isReopening = false }
        if let reopenFailure { return reopenFailure }
        try? await waitFor { !holdsReopen }
        await rereadMarks(for: photos.map(\.id))
        openGeneration += 1
        return nil
    }
}
