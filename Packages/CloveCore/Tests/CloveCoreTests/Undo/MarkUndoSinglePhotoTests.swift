import Foundation
import Testing

@testable import CloveCore

/// PRD P0-05's Undo row on one photo: rating, label and Reject are restored separately.
///
/// Every step goes through C4's queue, so the sidecar and Clove storage are checked on disk
/// instead of trusting the returned state alone (PRD P0-08; G1 decisions 5–6).
@Suite("Undo of one photo")
struct MarkUndoSinglePhotoTests {
    /// A rating undo restores the sidecar rating and leaves the label it did not set alone.
    @Test func aRatingUndoRestoresTheSidecarAndRedoReappliesIt() async throws {
        let fixture = try UndoTestFixture()
        defer { fixture.remove() }
        let set = try #require(fixture.photoSets.first)
        let before = PhotoMarks(rating: undoRating(2), label: undoGreen)
        await undoSeedSidecar(before, at: fixture.sidecar())

        let status = await fixture.record(.rating(undoRating(5)), on: set.id)
        #expect(status?.state == .savedInSidecar)
        #expect(await fixture.history.canUndo)
        #expect(await fixture.history.nextUndoActionName == "Rating")
        #expect(await fixture.history.nextUndo?.photoToReturnTo == set.id)
        #expect(try undoSidecarMarks(at: fixture.sidecar()).rating == .rated(undoRating(5)))

        let undoResult = try #require(await undoStep(fixture))
        #expect(undoResult.actionName == "Rating")
        #expect(undoResult.photoToReturnTo == set.id)
        #expect(undoResult.failedCount == 0)
        #expect(undoResult.outcomes.count == 1)
        #expect(undoResult.outcomes[0].isWritten)
        #expect(undoResult.outcomes[0].status?.state == .savedInSidecar)
        // PRD P0-05: the label was not part of the change, so it keeps its value.
        #expect(
            try undoSidecarMarks(at: fixture.sidecar())
                == XMPMarks(rating: .rated(undoRating(2)), label: undoGreen))
        #expect(await fixture.history.canUndo == false)
        #expect(await fixture.history.canRedo)

        _ = try #require(await undoRedoStep(fixture))
        #expect(try undoSidecarMarks(at: fixture.sidecar()).rating == .rated(undoRating(5)))
        #expect(await fixture.history.canUndo)
        #expect(await fixture.history.canRedo == false)
    }

    /// A label undo restores the sidecar label and leaves the rating it did not set alone.
    @Test func aLabelUndoRestoresTheSidecarAndRedoReappliesIt() async throws {
        let fixture = try UndoTestFixture()
        defer { fixture.remove() }
        let set = try #require(fixture.photoSets.first)
        await undoSeedSidecar(PhotoMarks(rating: undoRating(4)), at: fixture.sidecar())

        let status = await fixture.record(.label(undoGreen), on: set.id)
        #expect(status?.state == .savedInSidecar)
        #expect(await fixture.history.nextUndoActionName == "Label")

        let undoResult = try #require(await undoStep(fixture))
        #expect(undoResult.outcomes[0].leftAlone.isEmpty)
        #expect(
            try undoSidecarMarks(at: fixture.sidecar())
                == XMPMarks(rating: .rated(undoRating(4)), label: .clear))

        _ = try #require(await undoRedoStep(fixture))
        #expect(
            try undoSidecarMarks(at: fixture.sidecar())
                == XMPMarks(rating: .rated(undoRating(4)), label: undoGreen))
    }

    /// A Reject undo restores the stars it replaced, in the sidecar; redo writes −1 again.
    @Test func aRejectUndoRestoresTheStarsAndRedoRejectsAgain() async throws {
        let fixture = try UndoTestFixture()
        defer { fixture.remove() }
        let set = try #require(fixture.photoSets.first)
        await undoSeedSidecar(PhotoMarks(rating: undoRating(3)), at: fixture.sidecar())

        let status = await fixture.record(.rating(.rejected), on: set.id)
        #expect(status?.state == .savedInSidecar)
        #expect(try undoSidecarMarks(at: fixture.sidecar()).rating == .rated(.rejected))
        #expect(await fixture.history.nextUndoActionName == "Reject")

        let undoResult = try #require(await undoStep(fixture))
        #expect(undoResult.outcomes[0].status?.state == .savedInSidecar)
        #expect(try undoSidecarMarks(at: fixture.sidecar()).rating == .rated(undoRating(3)))
        #expect(try await fixture.queue.storedMarks(for: set.id) == nil)

        _ = try #require(await undoRedoStep(fixture))
        #expect(try undoSidecarMarks(at: fixture.sidecar()).rating == .rated(.rejected))
    }

    /// A rating replaces Reject; undo restores −1, and redo writes the stars again (C13).
    @Test func aRatingThatReplacedRejectRestoresItOnUndo() async throws {
        let fixture = try UndoTestFixture()
        defer { fixture.remove() }
        let set = try #require(fixture.photoSets.first)
        let before = PhotoMarks(rating: .rejected)
        _ = await fixture.queue.apply(.rating(.rejected), to: set)

        let marking = MarkingInputRules().result(forRating: undoRating(3), marks: before)
        guard case .mark(let change, _) = marking else {
            Issue.record("A rating on a rejected photo should replace Reject (C13)")
            return
        }
        #expect(change == MarkChange(rating: undoRating(3)))

        let status = await fixture.record(change, on: set.id)
        #expect(status?.state == .savedInSidecar)
        #expect(try undoSidecarMarks(at: fixture.sidecar()).rating == .rated(undoRating(3)))
        #expect(try await fixture.queue.storedMarks(for: set.id) == nil)

        let undoResult = try #require(await undoStep(fixture))
        #expect(undoResult.outcomes[0].isWritten)
        // PRD P0-05: undo restores the Reject rating the change replaced.
        #expect(try undoSidecarMarks(at: fixture.sidecar()).rating == .rated(.rejected))

        _ = try #require(await undoRedoStep(fixture))
        #expect(try undoSidecarMarks(at: fixture.sidecar()).rating == .rated(undoRating(3)))
        #expect(try await fixture.queue.storedMarks(for: set.id) == nil)
    }

    /// PRD Undo row: undo after auto-advance returns to the photo whose mark was undone.
    @Test func undoAfterAutoAdvanceReturnsTheMarkedPhoto() async throws {
        let fixture = try UndoTestFixture(stems: ["A", "B"])
        defer { fixture.remove() }
        let marked = fixture.photoSets[0]
        let next = fixture.photoSets[1]
        // The detail view moved on after the mark; the plan keeps the photo it marked.
        let plan = AutoAdvancePlan(target: .nextPhoto(next.id), markedPhoto: marked.id)
        #expect(plan.advances)

        await fixture.record(
            .rating(undoRating(4)), on: marked.id, photoToReturnTo: plan.markedPhoto)
        #expect(await fixture.history.nextUndo?.photoToReturnTo == plan.markedPhoto)

        let result = try #require(await undoStep(fixture))
        #expect(result.photoToReturnTo == marked.id)
        #expect(result.photoToReturnTo != next.id)
    }

    @Test func aKeywordUndoRestoresPreviousKeywordsAndRespectsNewerMarks() async throws {
        let fixture = try UndoTestFixture()
        defer { fixture.remove() }
        let set = try #require(fixture.photoSets.first)
        await undoSeedSidecar(
            PhotoMarks(rating: undoRating(4), label: undoGreen, keywords: ["harbour"]),
            at: fixture.sidecar())

        let status = await fixture.record(
            .keywords(["harbour", "winter", "harbour", ""]), on: set.id)
        #expect(status?.state == .savedInSidecar)
        #expect(await fixture.history.nextUndoActionName == "Keywords")
        #expect(try undoSidecarMarks(at: fixture.sidecar()).keywords == ["harbour", "winter"])

        let undoResult = try #require(await undoStep(fixture))
        #expect(undoResult.actionName == "Keywords")
        #expect(undoResult.outcomes[0].leftAlone.isEmpty)
        #expect(
            try undoSidecarMarks(at: fixture.sidecar())
                == XMPMarks(rating: .rated(undoRating(4)), label: undoGreen, keywords: ["harbour"]))

        _ = try #require(await undoRedoStep(fixture))
        #expect(try undoSidecarMarks(at: fixture.sidecar()).keywords == ["harbour", "winter"])

        // An external keyword edit is never overwritten on undo.
        _ = await fixture.queue.apply(.keywords(["external"]), to: set)
        let skippedUndo = try #require(await undoStep(fixture))
        #expect(
            skippedUndo.outcomes[0].leftAlone
                == [MarkUndoLeftAloneField(field: .keywords, reason: .newerMark)])
        #expect(try undoSidecarMarks(at: fixture.sidecar()).keywords == ["external"])
    }

    @Test func anOrientationUndoRemovesOrRestoresTiffOrientationAndRespectsNewerEdits()
        async throws
    {
        let fixture = try UndoTestFixture()
        defer { fixture.remove() }
        let set = try #require(fixture.photoSets.first)
        await undoSeedSidecar(
            PhotoMarks(rating: undoRating(4), label: undoGreen), at: fixture.sidecar())

        // Rotating from nil (absent tiff:Orientation) sets tiff:Orientation="6".
        let firstStatus = await fixture.record(.orientation(.right), on: set.id)
        #expect(firstStatus?.state == .savedInSidecar)
        #expect(await fixture.history.nextUndoActionName == "Orientation")
        #expect(try undoSidecarMarks(at: fixture.sidecar()).orientation == .oriented(.right))

        // Rotating again to .down sets tiff:Orientation="3".
        _ = await fixture.record(.orientation(.down), on: set.id)
        #expect(try undoSidecarMarks(at: fixture.sidecar()).orientation == .oriented(.down))

        // First undo restores .right while leaving rating and label untouched.
        let undoToRight = try #require(await undoStep(fixture))
        #expect(undoToRight.outcomes[0].leftAlone.isEmpty)
        #expect(
            try undoSidecarMarks(at: fixture.sidecar())
                == XMPMarks(
                    rating: .rated(undoRating(4)), label: undoGreen, orientation: .oriented(.right))
        )

        // Second undo removes tiff:Orientation completely because it was absent before.
        let undoToNil = try #require(await undoStep(fixture))
        #expect(undoToNil.outcomes[0].leftAlone.isEmpty)
        #expect(
            try undoSidecarMarks(at: fixture.sidecar())
                == XMPMarks(rating: .rated(undoRating(4)), label: undoGreen, orientation: .unset))
        let sidecarText = try String(contentsOf: fixture.sidecar(), encoding: .utf8)
        #expect(!sidecarText.contains("tiff:Orientation"))

        // Redo reapplies .right.
        _ = try #require(await undoRedoStep(fixture))
        #expect(try undoSidecarMarks(at: fixture.sidecar()).orientation == .oriented(.right))

        // An external orientation change is never overwritten by undo.
        _ = await fixture.queue.apply(.orientation(.left), to: set)
        let skippedUndo = try #require(await undoStep(fixture))
        #expect(
            skippedUndo.outcomes[0].leftAlone
                == [MarkUndoLeftAloneField(field: .orientation, reason: .newerMark)])
        #expect(try undoSidecarMarks(at: fixture.sidecar()).orientation == .oriented(.left))
    }

    @Test func standaloneOrientationUndoClearsAndRestoresCloveMarkStore() async throws {
        let folder = try WriteTestFolder()
        defer { folder.remove() }
        let double = WriteFileSystemDouble()
        let queue = MarkWriteQueue(storeDirectory: folder.file("store"), fileSystem: double)
        let history = MarkUndoHistory(queue: queue)
        let jpegSet = try makeScannedSet(
            folder: makeFolderIdentity("standalone-undo"), root: folder.url, stem: "IMG_0001",
            formats: [.jpeg])
        let sets = UndoPhotoSetSource([jpegSet])
        let reader = UndoFolderReader(queue: queue, sets: [jpegSet])

        let before = await reader.marks(for: jpegSet.id)
        #expect(before.orientation == nil)
        let status = await queue.apply(.orientation(.right), to: jpegSet)
        #expect(status.state == .savedInCloveOnly)
        await history.record(status, marksBefore: before)
        #expect(try await queue.storedMarks(for: jpegSet.id)?.orientation == .right)

        let undoResult = try #require(
            await history.undo(
                photoSet: { await sets.set(for: $0) },
                latestMarks: { await reader.marks(for: $0) }))
        #expect(undoResult.outcomes[0].status?.state == .savedInCloveOnly)
        #expect(try await queue.storedMarks(for: jpegSet.id) == nil)

        let redoResult = try #require(
            await history.redo(
                photoSet: { await sets.set(for: $0) },
                latestMarks: { await reader.marks(for: $0) }))
        #expect(redoResult.outcomes[0].status?.state == .savedInCloveOnly)
        #expect(try await queue.storedMarks(for: jpegSet.id)?.orientation == .right)
    }

    @Test func anOrientationUndoRestoresExternalValueAndProtectsNewerEdits() async throws {
        let fixture = try UndoTestFixture()
        defer { fixture.remove() }
        let set = try #require(fixture.photoSets.first)
        await undoSeedSidecar(
            PhotoMarks(
                rating: undoRating(4), label: undoGreen, orientationState: .external(9)),
            at: fixture.sidecar())
        #expect(try undoSidecarMarks(at: fixture.sidecar()).orientation == .external(9))
        #expect(await fixture.reader.marks(for: set.id).orientation == nil)
        #expect(await fixture.reader.marks(for: set.id).orientationState == .external(9))

        // Rotating replaces tiff:Orientation="9" with "6".
        let rotateStatus = await fixture.record(.orientation(.right), on: set.id)
        #expect(rotateStatus?.state == .savedInSidecar)
        #expect(try undoSidecarMarks(at: fixture.sidecar()).orientation == .oriented(.right))

        // Undo restores tiff:Orientation="9" verbatim instead of removing it.
        let undoResult = try #require(await undoStep(fixture))
        #expect(undoResult.outcomes[0].isWritten)
        #expect(undoResult.outcomes[0].leftAlone.isEmpty)
        #expect(
            try undoSidecarMarks(at: fixture.sidecar())
                == XMPMarks(
                    rating: .rated(undoRating(4)), label: undoGreen, orientation: .external(9)))
        #expect(
            try String(contentsOf: fixture.sidecar(), encoding: .utf8)
                .contains("<tiff:Orientation>9</tiff:Orientation>"))

        // If external tiff:Orientation is removed (.unset) or edited before Redo, Redo does not overwrite it.
        _ = await fixture.queue.apply(.orientation(nil), to: set)
        let skippedRedo = try #require(await undoRedoStep(fixture))
        #expect(
            skippedRedo.outcomes[0].leftAlone
                == [MarkUndoLeftAloneField(field: .orientation, reason: .newerMark)])
        #expect(try undoSidecarMarks(at: fixture.sidecar()).orientation == .unset)

        // When external value 9 is still intact, Redo reapplies .right.
        let fixture2 = try UndoTestFixture()
        defer { fixture2.remove() }
        let set2 = try #require(fixture2.photoSets.first)
        await undoSeedSidecar(
            PhotoMarks(orientationState: .external(9)), at: fixture2.sidecar())
        _ = await fixture2.record(.orientation(.right), on: set2.id)
        _ = try #require(await undoStep(fixture2))
        #expect(try undoSidecarMarks(at: fixture2.sidecar()).orientation == .external(9))
        let redoApplied = try #require(await undoRedoStep(fixture2))
        #expect(redoApplied.outcomes[0].isWritten)
        #expect(try undoSidecarMarks(at: fixture2.sidecar()).orientation == .oriented(.right))
    }
}
