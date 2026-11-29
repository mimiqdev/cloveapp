import CloveCore
import Foundation

/// Progress of visual similarity grouping for the currently open folder.
enum FolderGroupingProgress: Hashable, Sendable {
    /// Grouping has not started for the active scan, was disabled, or the folder closed.
    case idle
    /// Visual similarity analysis is running on `total` candidate photos with `completed` settled.
    case analyzing(completed: Int, total: Int)
    /// Grouping finished for the current open folder (visual pass completed, cache hit,
    /// time-only mode, or zero candidate bursts).
    case complete

    var isAnalyzing: Bool {
        if case .analyzing = self { return true }
        return false
    }

    var fraction: Double? {
        guard case .analyzing(let completed, let total) = self, total > 0 else { return nil }
        return min(max(Double(completed) / Double(total), 0), 1)
    }
}

/// One change a library publishes while a folder is open (PRD P0-02, P0-03, P0-08).
///
/// The screens never poll the library: ``BrowsingModel`` consumes the one stream a library
/// publishes and keeps its own values current. A case that carries values lets a reader apply it
/// without reading the library again; a case that carries none only asks for a refresh.
enum FolderLibraryUpdate: Hashable, Sendable {
    /// The scan delivered photos, with their C8 values; their time is `.pending` until its read
    /// finishes, so the grid withholds them instead of showing a filename order (G1 decision 3).
    case photos([GridPhoto])

    /// What one batch's metadata and mark reads found (PRD P0-03, P0-05, P0-07).
    ///
    /// A photo's state can be ``PhotoTimeState/unavailable`` when its metadata read failed, and
    /// its marks combine its sidecar packet with Clove's stored marks. Sending one batch per scan
    /// batch keeps a reader from re-reading every photo once per file.
    case reads(times: [PhotoIdentity: PhotoTimeState], marks: [PhotoIdentity: PhotoMarks])

    /// A sidecar could not be read. Its marks were left out of the read publication.
    case markReadFailed

    /// The folder's scan finished with the count and completeness Recents shows (PRD P0-01,
    /// P0-02). A scan that could not read everything finishes as `.partial`.
    case scanFinished(FolderScanSummary)

    /// A new open started scanning, so the previous scan's finished state no longer applies
    /// (PRD P0-01, design handoff: Move Rejects hides while opening).
    case scanStarted

    /// At least one uncached primary file entered metadata parsing during the active scan.
    case readingUncachedMetadata

    /// The open folder's location was reported gone while it was open (PRD P0-02, P0-08).
    ///
    /// C11's watch reports one loss and stops. The folder stays open so the user can reopen it,
    /// and the folder shows the disconnected-drive or missing-location copy. The update names
    /// the folder it belongs to and the open it came from, because a buffered loss can reach a
    /// reader after another folder opened — or after the same folder opened again — and no view
    /// may explain one open's loss over another open's photos.
    case locationLost(folder: FolderIdentity, loss: FolderLocationLoss, generation: Int)

    /// Grouping published the folder's groups (PRD P0-11).
    ///
    /// A publication carries the folder's first result, a refinement or a Run again, and only
    /// arrives when it changed something.
    case groups([BrowsingGroup])

    /// Progress of the visual grouping pass, including idle, analyzing counts, and completion.
    case groupingProgress(FolderGroupingProgress)

    /// The open folder's combined analysis and preview-preparation status.
    case preparation(FolderPreparationStatus)
}

/// What the browsing screens read and change, behind one seam (PRD P0-08, P0-13, P0-14).
///
/// Folder access (C11), the scan (C2), the order (C8), writes (C4) and grouping (C9) arrive with
/// U2 and U3. U2's library opens real folders and publishes its scan, metadata reads and write
/// transitions as one ``updates`` stream, which ``BrowsingModel`` consumes on the main actor;
/// the seam still speaks C4's `MarkChange` and `MarkChangeStatus`, so those tasks replace the
/// implementation without changing a screen or the shape of these calls.
@MainActor
protocol FolderLibrary: AnyObject {
    /// The open folder's durable key, never a path or a name (G1 folder access, PRD P0-01).
    ///
    /// A library with no folder open answers with its own placeholder key, which no saved state
    /// and no photo identity ever uses.
    var folder: FolderIdentity { get }

    /// The open folder's current preparation progress across analysis and grid previews.
    var preparationStatus: FolderPreparationStatus { get }

    /// Re-queues failed or deferred folder preparation tasks without rescanning the folder.
    func retryPreparationIssues() async

    /// The folder's photos with their marks, in any order: the browsing state orders and filters
    /// them through its C8 order and C1 marks (PRD P0-03).
    var photos: [GridPhoto] { get }

    /// The groups grouping published for the folder, empty when grouping is off (PRD P0-11).
    ///
    /// They arrive on ``updates`` as ``FolderLibraryUpdate/groups(_:)`` when they change.
    var groups: [BrowsingGroup] { get }

    /// Runs similar groups again for the open folder without the group cache (PRD P0-11).
    ///
    /// PRD P0-11 keeps Run again beside the published groups: the current photos are grouped
    /// again and the result arrives on ``updates``. A library that cannot group does nothing.
    func runGroupingAgain() async

    /// Applies C12's similar-groups setting to the open folder (PRD P0-11).
    ///
    /// Off means no groups and no feature work; on publishes the cached or time-only result and
    /// refines again. The settings screen calls this one method; persistence stays with the
    /// settings store. A library that cannot group ignores it.
    func setSimilarGroupsEnabled(_ enabled: Bool) async

    /// Applies updated grouping thresholds to the open folder without rescanning files on disk.
    ///
    /// The settings screen calls this when the user changes grouping sensitivity or time window;
    /// persistence stays with the settings store. A library that cannot group ignores it.
    func setGroupingThresholds(_ thresholds: GroupingThresholds) async

    /// Applies the Group sharpness hints opt-in setting to the open folder.
    ///
    /// Enabling queues background `.scored` analysis for known similar groups; disabling stops
    /// background `.scored` work cleanly. A library without background preparation ignores it.
    func setGroupSharpnessHintsEnabled(_ enabled: Bool) async

    /// The grid's window on the folder's files: preview pixels and companion badges by identity
    /// (PRD P0-03, G1 preview row).
    ///
    /// The grid reads this source, never the folder library, the scan or a file path. The real
    /// library answers with a source bound to the open folder's pipeline and C11 session; the
    /// test library answers with its generated tiles. A library that supplies none draws no tiles.
    var thumbnails: any GridThumbnailSource { get }

    /// The detail view's window on the folder's pixels (PRD P0-04, G1 "Preview, detail (I2)").
    ///
    /// One pipeline serves the open folder and is closed when the folder ends, so a quality
    /// change and the neighbours' prefetch share its cache without outliving C11's scope. The
    /// real library admits every read through that scope and answers unavailable for a photo
    /// from an earlier folder; the test library answers with its generated images.
    var detailImages: any DetailImageSource { get }

    /// The one stream of updates this library publishes while it is open (PRD P0-03, P0-08).
    ///
    /// It carries the scan's batches, the metadata reads that finish each photo's time, the mark
    /// reads and completed writes, and the finished scan, in the
    /// order they happen. ``BrowsingModel`` reads it on the main actor; the library keeps no
    /// second consumer.
    var updates: AsyncStream<FolderLibraryUpdate> { get }

    /// Applies one bar action's per-photo changes in one batch and reports each photo's result
    /// (PRD P0-09).
    ///
    /// One call is one batch for one action: C4's `apply(_:to sets:)` admits every photo before
    /// awaiting any result. The returned ``MarkBatchResult`` reports each photo's outcome;
    /// caller rereads failed photos from disk. Items can name different changes because C13
    /// resolves the action per photo, and the library applies them together. Confirmed marks
    /// arrive through ``updates``; a photo the folder no longer holds is reported as failed instead of
    /// being written somewhere else. The result's ``MarkBatchResult/change`` names the first
    /// item's change, because a mixed batch has no single one, while its outcomes and counts
    /// cover every item.
    func apply(_ items: [BatchMarkItem]) async -> MarkBatchResult

    /// Plans Move rejects for the open folder's rejected photos (PRD P0-10).
    ///
    /// The plan is the confirmation sheet's input: how many photos, JPEG/HIF companions and XMP
    /// files travel, the destination and the sets that cannot move. The library reads the
    /// rejected photos from its current marks, and `configuration` carries the folder name and
    /// switch the caller read from settings at move time (PRD Move rejects, C12). Nothing moves:
    /// building a plan only checks existence. A library that cannot move a folder refuses with
    /// ``RejectMoveRefusal``, which the sheet explains.
    func planRejectMove(
        configuration: RejectMoveConfiguration, rejected: [PhotoIdentity]
    ) async throws -> RejectMovePlan

    /// Runs a confirmed Move rejects plan under the open folder's session (PRD P0-10).
    ///
    /// The call waits for C4's admitted writes, moves every ready set as one unit and reports one
    /// outcome per requested set. Moved sets leave the library's photos and their Reject records
    /// with them; failed and skipped sets stay where they are.
    /// Progress arrives on ``rejectMoveProgress()`` while the call runs.
    func runRejectMove(_ plan: RejectMovePlan) async throws -> RejectMoveResult

    func planBatchRename(
        order: [PhotoIdentity], template: RenameTemplate, destination: RenameDestination,
        rejectsFolderName: RejectsFolderName
    ) async throws -> BatchRenamePlan

    func runBatchRename(
        _ plan: BatchRenamePlan,
        progress: @escaping @MainActor @Sendable (BatchRenameProgress) -> Void
    ) async throws -> BatchRenameResult

    /// Reads the files again after any completed rename, including a partial failure.
    func rescanAfterRename() async throws

    /// Saves existing JPEG or HEIF files to the system Photos library under the folder's session.
    func saveToPhotos(fileURLs: [URL]) async throws

    /// The progress steps of the next or running Move rejects (PRD P0-10).
    ///
    /// The stream yields each set as it starts and finishes, then the run's result. A library that
    /// cannot move answers with a stream that finishes at once.
    func rejectMoveProgress() async -> AsyncStream<RejectMoveProgress>

    func undoRejectMove(_ entry: RejectMoveUndoEntry) async throws -> RejectMoveUndoResult

    /// Reads marks again after a failed write. An unreadable sidecar throws without changing marks.
    func rereadMarks(for photos: [PhotoIdentity]) async throws

    /// Waits until every admitted write finishes before moving files or releasing folder access.
    func drainWrites() async

    /// A disconnected folder drops queued writes.
    func discardPendingChanges() async

    /// Checks the open folder's location now, as a return to the foreground asks (PRD P0-02).
    ///
    /// G1 folder access watches with presenters plus a 500 ms foreground poll; a scene that comes
    /// back must not wait one interval before it learns the drive is gone.
    func checkFolderLocationNow() async

    /// Closes the open folder and releases its scope (PRD P0-08, PRD P0-02).
    ///
    /// Leaving with unfinished writes closes the folder, and the unconfirmed changes are never
    /// reported as saved afterwards (PRD Failure and recovery, paragraph after the table).
    func closeFolder() async

    /// A value that changes with every folder this library installs or ends (PRD P0-02).
    ///
    /// Two opens of the same folder share the folder's identity, so an update a reader had already
    /// suspended can only be told apart by the open it came from. The library changes this
    /// whenever a folder is installed or closed; a reader compares it with the value it saw when
    /// it showed the folder.
    var openGeneration: Int { get }

    /// The scanned set behind one photo, for writes, thumbnails and the grouping follow-up
    /// (PRD P0-08, P0-11).
    ///
    /// U3's grid resolves each cell's identity to the files I1 reads its preview from; C6's move
    /// and the grouping follow-up need the same answer. Nil means the folder no longer holds the
    /// photo.
    func scannedSet(for photo: PhotoIdentity) -> ScannedPhotoSet?

    /// Reads Info on demand through the folder's admitted work, never during its scan.
    func information(for photo: PhotoIdentity) async -> PhotoInformation?

    /// Every remembered folder, most recently opened first (PRD P0-02).
    ///
    /// The list is a value the entry screen reads; ``reloadRecents()`` refreshes it from C11's
    /// store, so reading it never performs I/O on the main actor.
    var recents: [RecentFolder] { get }

    /// Why the Recents list could not be read, or nil when it could (PRD P0-02).
    ///
    /// PRD P0-02 asks for the problem to be explained instead of showing an empty list as if
    /// nothing had ever opened, so entry reports this next to the Recents list.
    var recentsFailure: FolderAccessFailure? { get }

    /// Updates the resume identity without doing I/O (handoff Entry).
    func setEntryResumePhoto(_ photo: PhotoIdentity)

    /// Remembers the last viewed photo with confirmed progress (handoff Entry).
    func recordEntryProgress(lastViewed: PhotoIdentity?) async

    /// Flushes progress and the latest hero preview before leaving or backgrounding (handoff Entry).
    func flushEntryState(lastViewed: PhotoIdentity?) async

    /// Cached previews for Entry; no folder access is performed here (handoff Entry).
    func entryThumbnail(for photo: PhotoIdentity) async -> GridThumbnailOutcome

    /// Re-reads C11's Recents list, keeping what the store holds (PRD P0-02).
    func reloadRecents() async

    /// Opens a folder chosen in the system picker and scans it (PRD P0-01).
    ///
    /// - Returns: nil when the folder opened, or C11's reason when it did not, which entry shows
    ///   inline and answers by asking for the folder again (PRD P0-02).
    func pick(_ url: URL) async -> FolderAccessFailure?

    /// Reopens one remembered folder and scans it (PRD P0-02).
    ///
    /// - Returns: nil when the folder opened, or C11's reason when it did not; the reason belongs
    ///   to that Recents item and is never reported as a silent failure.
    func reopen(_ recent: RecentFolder) async -> FolderAccessFailure?

    /// Reopens the folder a saved scene names, for launch restore (PRD P0-02, P0-14).
    ///
    /// C11 validates a real read and the folder's identity keys before anything is scanned, so a
    /// remembered location that is gone, revoked or replaced comes back as
    /// ``FolderAvailability/unavailable(_:)`` with the reason entry explains.
    func openSavedFolder(_ folder: FolderIdentity) async -> FolderAvailability
}

extension FolderLibrary {
    /// What restore validation checks a saved state against (PRD P0-14).
    var contents: FolderContents {
        FolderContents(folder: folder, photos: photos.map(\.id), groups: groups)
    }

    var preparationStatus: FolderPreparationStatus { .idle }

    func retryPreparationIssues() async {}

    /// A library with no folder access cannot open a picked or remembered folder; the reason
    /// asks for the folder again (PRD P0-02). The real library and the test library override
    /// the calls they support.
    var updates: AsyncStream<FolderLibraryUpdate> {
        AsyncStream { $0.finish() }
    }

    var thumbnails: any GridThumbnailSource { SampleGridThumbnails() }

    var detailImages: any DetailImageSource { EmptyDetailImages() }

    var recents: [RecentFolder] { [] }

    var recentsFailure: FolderAccessFailure? { nil }

    func setEntryResumePhoto(_ photo: PhotoIdentity) {}

    func recordEntryProgress(lastViewed: PhotoIdentity?) async {}

    func flushEntryState(lastViewed: PhotoIdentity?) async {
        await recordEntryProgress(lastViewed: lastViewed)
    }

    func entryThumbnail(for photo: PhotoIdentity) async -> GridThumbnailOutcome {
        guard let image = await EntryThumbnailStore.shared.image(for: photo) else {
            return .unavailable
        }
        return .image(image)
    }

    func reloadRecents() async {}

    func pick(_ url: URL) async -> FolderAccessFailure? { Self.noFolderAccess }

    func reopen(_ recent: RecentFolder) async -> FolderAccessFailure? { Self.noFolderAccess }

    /// A saved folder only reopens when it is the one this library already holds.
    func openSavedFolder(_ folder: FolderIdentity) async -> FolderAvailability {
        folder == self.folder ? .available(contents) : .unavailable(Self.noFolderAccess)
    }

    func scannedSet(for photo: PhotoIdentity) -> ScannedPhotoSet? { nil }

    func information(for photo: PhotoIdentity) async -> PhotoInformation? { nil }

    /// A library that installed nothing answers a generation a reader compares with zero, and one
    /// with no writes has nothing unfinished (PRD P0-02, P0-08).
    var openGeneration: Int { 0 }

    func rereadMarks(for photos: [PhotoIdentity]) async throws {}

    func drainWrites() async {}

    func discardPendingChanges() async {}

    func checkFolderLocationNow() async {}

    /// A library with no folder to close keeps the folder key it has.
    func closeFolder() async {}

    /// A library with no batch write reports every photo as failed instead of claiming a save
    /// (PRD P0-09, P0-08).
    func apply(_ items: [BatchMarkItem]) async -> MarkBatchResult {
        let outcomes = items.map { item in
            MarkChangeStatus(
                id: MarkChangeID(), identity: item.photo, requested: item.change,
                state: .failed(
                    MarkWriteFailure(
                        reason: .locationUnavailable,
                        message: "The folder holding these photos is not open.")))
        }
        return MarkBatchResult(
            id: MarkBatchID(), change: items.first?.change ?? MarkChange(), outcomes: outcomes)
    }

    func planRejectMove(
        configuration: RejectMoveConfiguration, rejected: [PhotoIdentity]
    ) async throws -> RejectMovePlan {
        throw RejectMoveRefusal.disabled
    }

    func runRejectMove(_ plan: RejectMovePlan) async throws -> RejectMoveResult {
        throw RejectMoveRefusal.disabled
    }

    func rejectMoveProgress() async -> AsyncStream<RejectMoveProgress> {
        AsyncStream { $0.finish() }
    }

    func planBatchRename(
        order: [PhotoIdentity], template: RenameTemplate, destination: RenameDestination,
        rejectsFolderName: RejectsFolderName
    ) async throws -> BatchRenamePlan {
        throw RenameFlowError.unavailable
    }

    func runBatchRename(
        _ plan: BatchRenamePlan,
        progress: @escaping @MainActor @Sendable (BatchRenameProgress) -> Void
    ) async throws -> BatchRenameResult {
        throw RenameFlowError.unavailable
    }

    func rescanAfterRename() async throws { throw RenameFlowError.unavailable }

    func saveToPhotos(fileURLs: [URL]) async throws {
        throw PhotosSaveError.folderUnavailable
    }

    func undoRejectMove(_ entry: RejectMoveUndoEntry) async throws -> RejectMoveUndoResult {
        throw RejectMoveUndoRefusal.unknownBatch(entry.batch)
    }

    func runGroupingAgain() async {}

    func setSimilarGroupsEnabled(_ enabled: Bool) async {}

    func setGroupingThresholds(_ thresholds: GroupingThresholds) async {}

    func setGroupSharpnessHintsEnabled(_ enabled: Bool) async {}

    /// The reason a library with no folder access gives, which asks for the folder again
    /// (PRD P0-02).
    private static var noFolderAccess: FolderAccessFailure {
        .locationUnavailable(FolderErrorChain(CocoaError(.fileNoSuchFile)))
    }
}
