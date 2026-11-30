import CloveCore
import CoreGraphics
import Foundation
import ImageIO
import Observation
import SwiftUI
import Testing
import UIKit

@testable import Clove
@testable import CloveImaging

@Suite(.serialized)
@MainActor
struct GroupSharpnessBadgeAndSchedulingTests {

    // MARK: - Accessibility & Localization

    @Test func localizedStringsAndAccessibilityValuesFormatAcrossLanguages() throws {
        #expect(
            AppLocalization.string("Sharper in group", language: .english) == "Sharper in group")
        #expect(
            AppLocalization.string("Sharper in group", language: .simplifiedChinese) == "组内较清晰")
        #expect(
            AppLocalization.string("Sharper in group", language: .traditionalChinese) == "組內較清晰")

        #expect(
            AppLocalization.string("Softer in group", language: .english) == "Softer in group")
        #expect(
            AppLocalization.string("Softer in group", language: .simplifiedChinese) == "组内较模糊")
        #expect(
            AppLocalization.string("Softer in group", language: .traditionalChinese) == "組內較模糊")

        let unmarked = PhotoMarks()
        let marked = PhotoMarks(
            rating: try #require(Rating(rawValue: 3)),
            label: ColourLabel(colour: .red))
        let rejected = PhotoMarks(rating: .rejected, label: .clear)

        #expect(
            DetailPhotoFrame.accessibilityValue(
                for: unmarked, advisory: .best, language: .english)
                == "Unmarked · Sharper in group")
        #expect(
            DetailPhotoFrame.accessibilityValue(
                for: unmarked, advisory: .soft, language: .english)
                == "Unmarked · Softer in group")
        #expect(
            DetailPhotoFrame.accessibilityValue(
                for: unmarked, advisory: .neutral, language: .english)
                == "Unmarked")
        #expect(
            DetailPhotoFrame.accessibilityValue(
                for: marked, advisory: .best, language: .english)
                == "3 stars · Red · Sharper in group")
        #expect(
            DetailPhotoFrame.accessibilityValue(
                for: rejected, advisory: .best, language: .english)
                == "Rejected")
        #expect(
            DetailPhotoFrame.accessibilityValue(
                for: rejected, advisory: .soft, language: .english)
                == "Rejected")
        #expect(
            DetailPhotoFrame.accessibilityValue(
                for: unmarked, advisory: .best, language: .simplifiedChinese)
                == "未标记 · 组内较清晰")
        #expect(
            DetailPhotoFrame.accessibilityValue(
                for: unmarked, advisory: .soft, language: .traditionalChinese)
                == "未標記 · 組內較模糊")
    }

    // MARK: - Group Sharpness Coordinator & Scheduler Integration

    @Test func coordinatorPromotesGroupScoresBestAndSoftAndClearsOnSwitchCollapseOrInvalidation()
        async throws
    {
        let fixture = try SharpnessGroupFixture()
        defer { fixture.remove() }

        let sharp = try fixture.photo("sharp.jpg", kind: .highContrastStripes)
        let mid = try fixture.photo("mid.jpg", kind: .mildContrast)
        let soft = try fixture.photo("soft.jpg", kind: .uniformGray)
        let sharpURL = sharp.primary.url
        let env = fixture.makeEnvironment(photos: [sharp, mid, soft])
        defer { Task { await env.finish() } }

        let coordinator = GroupSharpnessCoordinator()
        let groupID = GroupID(rawValue: "burst-1")
        let members = [sharp.id, mid.id, soft.id]

        let expandedGroup = ActiveBrowsingGroup(
            group: BrowsingGroup(id: groupID, members: members),
            visibleMembers: members.map {
                GridPhoto(id: $0, fileName: "\($0.stem).jpg", time: .unavailable)
            },
            representative: GridPhoto(id: sharp.id, fileName: "sharp.jpg", time: .unavailable)
        )

        await coordinator.sync(
            source: env.source,
            generation: 1,
            groupID: groupID,
            memberIDs: members,
            current: sharp.id
        )

        try await waitFor {
            coordinator.advisories[sharp.id] == .best && coordinator.advisories[soft.id] == .soft
        }
        let activeAdvisories = coordinator.advisories(for: expandedGroup)
        #expect(activeAdvisories[sharp.id] == .best)
        #expect(activeAdvisories[soft.id] == .soft)

        // Switching current within the same group promotes priority while keeping published advisories.
        await coordinator.sync(
            source: env.source,
            generation: 1,
            groupID: groupID,
            memberIDs: members,
            current: soft.id
        )
        #expect(coordinator.advisories(for: expandedGroup)[sharp.id] == .best)
        #expect(coordinator.advisories(for: expandedGroup)[soft.id] == .soft)

        // Switching to another group immediately rejects stale advisories for expandedGroup.
        let otherGroupID = GroupID(rawValue: "burst-2")
        let otherGroup = ActiveBrowsingGroup(
            group: BrowsingGroup(id: otherGroupID, members: [mid.id, soft.id]),
            visibleMembers: [mid.id, soft.id].map {
                GridPhoto(id: $0, fileName: "\($0.stem).jpg", time: .unavailable)
            },
            representative: GridPhoto(id: mid.id, fileName: "mid.jpg", time: .unavailable)
        )
        #expect(coordinator.advisories(for: otherGroup).isEmpty)

        // Invalidation clears stale advisories immediately without automatic retry loops.
        await env.scheduler.invalidate(sources: [sharpURL])
        try await waitFor { coordinator.advisories.isEmpty }
        #expect(coordinator.advisories(for: expandedGroup).isEmpty)

        // Collapsing back to Timeline clears advisories and demotes .scored work to .folder.
        await coordinator.sync(
            source: env.source,
            generation: 1,
            groupID: nil,
            memberIDs: [],
            current: nil
        )
        #expect(coordinator.advisories.isEmpty)
        #expect(coordinator.advisories(for: expandedGroup).isEmpty)

        // Re-opening the group after invalidation re-schedules and publishes fresh advisories;
        // reset() clears published advisories immediately.
        await coordinator.sync(
            source: env.source,
            generation: 1,
            groupID: groupID,
            memberIDs: members,
            current: sharp.id
        )
        try await waitFor {
            coordinator.advisories[sharp.id] == .best && coordinator.advisories[soft.id] == .soft
        }
        coordinator.reset(demoteOn: env.source)
        #expect(coordinator.advisories.isEmpty)
        #expect(coordinator.advisories(for: expandedGroup).isEmpty)
    }

    @Test func prepareGroupSharpnessResolvesRevisionsInsideAdmissionWithoutDuplicatingCurrent()
        async throws
    {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sharpURL = root.appendingPathComponent("sharp.jpg")
        let softURL = root.appendingPathComponent("soft.jpg")
        try Self.writePatternJPEG(to: softURL, kind: .uniformGray)

        let folder = FolderIdentity(rawValue: "admission-group-test")
        let sharp = try PhotoSet(folderID: folder, relativeFolderPath: "", jpegURL: sharpURL)
        let soft = try PhotoSet(folderID: folder, relativeFolderPath: "", jpegURL: softURL)
        let byID: [PhotoIdentity: PhotoSet] = [sharp.id: sharp, soft.id: soft]

        let setLookupCounts = CounterBox()
        let prefetchGate = PrefetchAdmissionGate()
        let pipeline = DetailPipeline(
            cache: DetailCache(),
            reader: GroupPipelineReader(gate: GroupReadGate(heldURLs: [])),
            sizes: GroupNativeSize()
        )
        let scheduler = RegionSharpnessScheduler(
            analyzer: RegionSharpnessAnalyzer(
                reader: DetailRegionSharpnessReading(details: pipeline)))
        let source = PipelineDetailImages(
            pipeline: pipeline,
            set: { identity in
                setLookupCounts.increment(identity)
                return byID[identity]
            },
            admitted: DetailWorkAdmission(
                image: { await $0() },
                prefetch: { work in
                    await prefetchGate.run {
                        await work()
                    }
                },
                sharpness: { await $0() }
            ),
            regionScheduler: scheduler
        )
        defer {
            Task {
                await source.closeRegionAnalysis()
                await pipeline.close()
            }
        }

        // Start prepareGroupSharpness BEFORE writing sharp.jpg to disk; revision resolution must
        // happen inside admitted.prefetch rather than synchronously on the MainActor before admission.
        let prepTask = Task {
            await source.prepareGroupSharpness(
                members: [sharp.id, soft.id],
                current: sharp.id
            )
        }
        try await waitFor {
            await prefetchGate.waiterCount == 1
        }
        try Self.writePatternJPEG(to: sharpURL, kind: .highContrastStripes)
        await prefetchGate.release()

        let preparation = await prepTask.value
        #expect(preparation.keyToPhotoID.count == 2)
        #expect(Set(preparation.keyToPhotoID.values) == [sharp.id, soft.id])
        // Current member was part of `members` and must not be resolved twice.
        #expect(setLookupCounts.count(for: sharp.id) == 1)
        #expect(setLookupCounts.count(for: soft.id) == 1)
    }

    @Test func coordinatorRecomputesOnSameGroupMembershipChangeAndDropsStaleRevisionKeys()
        async throws
    {
        // Part A: Same GroupID membership shrink recomputes immediately; expansion clears immediately
        // instead of leaking advisories computed against the previous membership.
        let folder = FolderIdentity(rawValue: "same-group-membership-test")
        let pA = PhotoIdentity(folderID: folder, relativeFolderPath: "", stem: "a")
        let pB = PhotoIdentity(folderID: folder, relativeFolderPath: "", stem: "b")
        let pC = PhotoIdentity(folderID: folder, relativeFolderPath: "", stem: "c")
        let pD = PhotoIdentity(folderID: folder, relativeFolderPath: "", stem: "d")
        let groupID = GroupID(rawValue: "burst-mutable")

        func makeGroup(_ ids: [PhotoIdentity]) -> ActiveBrowsingGroup {
            ActiveBrowsingGroup(
                group: BrowsingGroup(id: groupID, members: ids),
                visibleMembers: ids.map {
                    GridPhoto(id: $0, fileName: "\($0.stem).jpg", time: .unavailable)
                },
                representative: GridPhoto(
                    id: ids[0], fileName: "\(ids[0].stem).jpg", time: .unavailable)
            )
        }

        let stubSource = MutableGroupSharpnessSource(
            scores: [pA: 120, pB: 80, pC: 30, pD: 20],
            folder: folder
        )
        let coordinator = GroupSharpnessCoordinator()
        let groupABC = makeGroup([pA, pB, pC])
        let initialTracking = ObservationSignalBox()
        withObservationTracking {
            _ = coordinator.advisories(for: groupABC)
        } onChange: {
            initialTracking.signal()
        }
        await coordinator.sync(
            source: stubSource,
            generation: 1,
            groupID: groupID,
            memberIDs: [pA, pB, pC],
            current: pA
        )
        #expect(initialTracking.didFire)
        #expect(coordinator.advisories(for: groupABC) == [pA: .best, pB: .neutral, pC: .soft])

        // Hold next preparation while shrinking [A, B, C] -> [B, C]: published comparison clears
        // immediately until preparation verifies current revision keys, then recomputes [B: .best, C: .soft].
        stubSource.holdNextPreparation = true
        let shrinkTask = Task {
            await coordinator.sync(
                source: stubSource,
                generation: 1,
                groupID: groupID,
                memberIDs: [pB, pC],
                current: pB
            )
        }
        try await waitFor { stubSource.isWaitingInPreparation }
        let groupBC = makeGroup([pB, pC])
        #expect(coordinator.advisories(for: groupBC).isEmpty)
        stubSource.releaseHeldPreparation()
        await shrinkTask.value
        #expect(coordinator.advisories(for: groupBC) == [pB: .best, pC: .soft])

        // Hold next preparation while adding uncached member D ([B, C] -> [B, C, D]): advisories clear.
        stubSource.holdNextPreparation = true
        let expandTask = Task {
            await coordinator.sync(
                source: stubSource,
                generation: 1,
                groupID: groupID,
                memberIDs: [pB, pC, pD],
                current: pB
            )
        }
        try await waitFor { stubSource.isWaitingInPreparation }
        let groupBCD = makeGroup([pB, pC, pD])
        #expect(coordinator.advisories(for: groupBCD).isEmpty)
        stubSource.releaseHeldPreparation()
        await expandTask.value
        #expect(coordinator.advisories(for: groupBCD) == [pB: .best, pC: .soft, pD: .soft])
    }

    // MARK: - FolderPreparationCoordinator Background Scheduling & Lifecycle

    @Test
    func folderCoordinatorSchedulesMultiPhotoGroupsSkippingSingletonsAndRespectsPauseAndClose()
        async throws
    {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folderURL = root.appendingPathComponent("photos")
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let url1 = folderURL.appendingPathComponent("IMG_0001.jpg")
        let url2 = folderURL.appendingPathComponent("IMG_0002.jpg")
        let url3 = folderURL.appendingPathComponent("IMG_0003.jpg")
        try Self.writePatternJPEG(to: url1, kind: .highContrastStripes)
        try Self.writePatternJPEG(to: url2, kind: .uniformGray)
        try Self.writePatternJPEG(to: url3, kind: .mildContrast)

        let pipeline = DetailPipeline(cache: DetailCache(configuration: .deviceAware()))
        let scheduler = RegionSharpnessScheduler(
            analyzer: RegionSharpnessAnalyzer(
                reader: DetailRegionSharpnessReading(details: pipeline)))
        await scheduler.pause()

        let access = FolderAccess(
            store: RecentFolderStore(fileURL: root.appendingPathComponent("recents.json")))
        guard case .opened(let opened) = await access.pick(folderURL) else {
            Issue.record("Expected FolderAccess.pick to succeed")
            return
        }
        let session = opened.session
        let folderID = session.folder.id

        let coordinator = FolderPreparationCoordinator(
            folder: folderID,
            folderName: "GroupPrep",
            generation: 1,
            session: session,
            thumbnailCache: nil,
            thumbnailPipeline: nil,
            regionScheduler: scheduler,
            groupSharpnessHintsEnabled: true,
            publish: { _ in }
        )

        func makeScanned(_ url: URL) throws -> ScannedPhotoSet {
            let set = try PhotoSet(folderID: folderID, relativeFolderPath: "", jpegURL: url)
            let values = try url.resourceValues(forKeys: [
                .fileSizeKey, .contentModificationDateKey,
            ])
            return ScannedPhotoSet(
                photoSet: set,
                sidecar: .absent,
                imageFiles: [
                    ScannedImageFile(
                        file: set.primary,
                        size: values.fileSize,
                        modificationDate: values.contentModificationDate)
                ])
        }

        let s1 = try makeScanned(url1)
        let s2 = try makeScanned(url2)
        let s3 = try makeScanned(url3)
        let req1 = try #require(
            FolderPreparationAccountant.makeRegionRequest(for: s1, folder: folderID))
        let req2 = try #require(
            FolderPreparationAccountant.makeRegionRequest(for: s2, folder: folderID))
        let req3 = try #require(
            FolderPreparationAccountant.makeRegionRequest(for: s3, folder: folderID))

        coordinator.start()
        coordinator.registerDiscovered([s1, s2, s3], generation: 1)

        // While paused for memory pressure, group sharpness submission stays parked.
        coordinator.setMemoryPressurePaused(true)
        coordinator.submitSimilarGroups([[s3], [s1, s2]])
        try await Task.sleep(for: .milliseconds(50))
        #expect(await scheduler.pausedAdmissionCount == 0)

        // Resuming dispatches multi-photo groups at .folder priority while skipping singletons.
        coordinator.setMemoryPressurePaused(false)
        try await waitFor {
            await scheduler.pausedAdmissionCount == 2
        }
        #expect(await scheduler.snapshot().queuedByPriority[.current, default: 0] == 0)
        #expect(await scheduler.snapshot().queuedByPriority[.group, default: 0] == 0)

        await scheduler.resume()
        try await waitFor {
            await scheduler.cachedAnalyses(for: [req1, req2], mode: .scored).count == 2
        }
        let singletonCached = await scheduler.cachedAnalyses(for: [req3], mode: .scored)
        #expect(singletonCached.isEmpty)

        await coordinator.close()
        await scheduler.close()
        await pipeline.close()
        await session.end()
    }

    @Test func folderSessionWithSimilarGroupsEnabledCompletesPreparationAndDrainsCleanly()
        async throws
    {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folderURL = root.appendingPathComponent("folder-a")
        let cacheRoot = root.appendingPathComponent("caches")
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try Self.writePatternJPEG(
            to: folderURL.appendingPathComponent("IMG_0001.jpg"), kind: .highContrastStripes,
            timestamp: "2026:11:01 12:00:00")
        try Self.writePatternJPEG(
            to: folderURL.appendingPathComponent("IMG_0002.jpg"), kind: .highContrastStripes,
            timestamp: "2026:11:01 12:00:00")
        try Self.writePatternJPEG(
            to: folderURL.appendingPathComponent("IMG_0003.jpg"), kind: .mildContrast,
            timestamp: "2026:11:01 12:02:00")

        let stores = FolderLibrarySession.Stores(
            access: FolderAccess(
                store: RecentFolderStore(fileURL: root.appendingPathComponent("recents.json"))),
            writes: MarkWriteQueue(storeDirectory: root.appendingPathComponent("marks")),
            groups: SimilarGroupsCache(directory: root.appendingPathComponent("groups")))
        let library = FolderLibrarySession(
            stores: Task { stores },
            caches: Task.detached(priority: .userInitiated) {
                await FolderLibrarySession.makeCaches(in: cacheRoot)
            },
            similarGroupsEnabled: { true })

        let model = BrowsingModel(library: library)
        await model.openPickedFolder(folderURL)

        try await waitFor {
            !model.isFolderOpening
                && model.preparationStatus.phase == .complete
                && model.preparationStatus.readyForBothCount == 3
                && model.groups.count == 1
        }
        #expect(model.groups.first?.members.count == 2)
        let detailPipeline = try #require(library.activeDetailPipeline)
        #expect(await detailPipeline.nativeRAWRenderCount == 0)

        await library.closeFolder()
        await model.drainActions()
    }

    @Test func coordinatorSyncWithDisabledHintsSkipsPrepareGroupSharpnessAndClearsAdvisories()
        async throws
    {
        let folder = FolderIdentity(rawValue: "hints-disabled-coordinator-test")
        let pA = PhotoIdentity(folderID: folder, relativeFolderPath: "", stem: "a")
        let pB = PhotoIdentity(folderID: folder, relativeFolderPath: "", stem: "b")
        let groupID = GroupID(rawValue: "burst-opt-in")
        let group = ActiveBrowsingGroup(
            group: BrowsingGroup(id: groupID, members: [pA, pB]),
            visibleMembers: [pA, pB].map {
                GridPhoto(id: $0, fileName: "\($0.stem).jpg", time: .unavailable)
            },
            representative: GridPhoto(id: pA, fileName: "a.jpg", time: .unavailable)
        )

        let stubSource = MutableGroupSharpnessSource(
            scores: [pA: 120, pB: 30],
            folder: folder
        )
        let coordinator = GroupSharpnessCoordinator()

        await coordinator.sync(
            source: stubSource,
            generation: 1,
            groupID: groupID,
            memberIDs: [pA, pB],
            current: pA,
            enabled: false
        )
        #expect(stubSource.prepareCallCount == 0)
        #expect(coordinator.advisories.isEmpty)
        #expect(coordinator.advisories(for: group).isEmpty)

        await coordinator.sync(
            source: stubSource,
            generation: 1,
            groupID: groupID,
            memberIDs: [pA, pB],
            current: pA,
            enabled: true
        )
        #expect(stubSource.prepareCallCount == 1)
        #expect(coordinator.advisories(for: group) == [pA: .best, pB: .soft])

        await coordinator.sync(
            source: stubSource,
            generation: 1,
            groupID: groupID,
            memberIDs: [pA, pB],
            current: pA,
            enabled: false
        )
        #expect(stubSource.prepareCallCount == 1)
        #expect(coordinator.advisories.isEmpty)
        #expect(coordinator.advisories(for: group).isEmpty)
    }

    @Test func folderCoordinatorGatesGroupScoringByOptInSettingAndTogglesCleanly() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folderURL = root.appendingPathComponent("photos")
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let url1 = folderURL.appendingPathComponent("IMG_0001.jpg")
        let url2 = folderURL.appendingPathComponent("IMG_0002.jpg")
        try Self.writePatternJPEG(to: url1, kind: .highContrastStripes)
        try Self.writePatternJPEG(to: url2, kind: .uniformGray)

        let pipeline = DetailPipeline(cache: DetailCache(configuration: .deviceAware()))
        let scheduler = RegionSharpnessScheduler(
            analyzer: RegionSharpnessAnalyzer(
                reader: DetailRegionSharpnessReading(details: pipeline)))
        await scheduler.pause()

        let access = FolderAccess(
            store: RecentFolderStore(fileURL: root.appendingPathComponent("recents.json")))
        guard case .opened(let opened) = await access.pick(folderURL) else {
            Issue.record("Expected FolderAccess.pick to succeed")
            return
        }
        let session = opened.session
        let folderID = session.folder.id

        let coordinator = FolderPreparationCoordinator(
            folder: folderID,
            folderName: "OptInToggle",
            generation: 1,
            session: session,
            thumbnailCache: nil,
            thumbnailPipeline: nil,
            regionScheduler: scheduler,
            publish: { _ in }
        )

        func makeScanned(_ url: URL) throws -> ScannedPhotoSet {
            let set = try PhotoSet(folderID: folderID, relativeFolderPath: "", jpegURL: url)
            let values = try url.resourceValues(forKeys: [
                .fileSizeKey, .contentModificationDateKey,
            ])
            return ScannedPhotoSet(
                photoSet: set,
                sidecar: .absent,
                imageFiles: [
                    ScannedImageFile(
                        file: set.primary,
                        size: values.fileSize,
                        modificationDate: values.contentModificationDate)
                ])
        }

        let s1 = try makeScanned(url1)
        let s2 = try makeScanned(url2)
        let req1 = try #require(
            FolderPreparationAccountant.makeRegionRequest(for: s1, folder: folderID))
        let req2 = try #require(
            FolderPreparationAccountant.makeRegionRequest(for: s2, folder: folderID))

        coordinator.start()
        coordinator.registerDiscovered([s1, s2], generation: 1)

        // Default OFF: submitting similar groups must not enqueue background .scored work.
        coordinator.submitSimilarGroups([[s1, s2]])
        try await Task.sleep(for: .milliseconds(50))
        #expect(await scheduler.pausedAdmissionCount == 0)
        #expect(await scheduler.snapshot().queuedByPriority[.folder, default: 0] == 0)

        // Toggling ON queues the known groups at .folder priority.
        await coordinator.setGroupSharpnessHintsEnabled(true)
        try await waitFor {
            await scheduler.pausedAdmissionCount == 2
        }

        // Toggling OFF cancels queued .scored work cleanly without running it.
        await coordinator.setGroupSharpnessHintsEnabled(false)
        #expect(await scheduler.pausedAdmissionCount == 0)
        #expect(await scheduler.snapshot().queuedByPriority[.folder, default: 0] == 0)

        // Toggling back ON and resuming completes .scored analyses for the group.
        await coordinator.setGroupSharpnessHintsEnabled(true)
        try await waitFor {
            await scheduler.pausedAdmissionCount == 2
        }
        await scheduler.resume()
        try await waitFor {
            await scheduler.cachedAnalyses(for: [req1, req2], mode: .scored).count == 2
        }

        await coordinator.close()
        await scheduler.close()
        await pipeline.close()
        await session.end()
    }

    @Test func folderSessionRespectsGroupSharpnessHintsOptInToggle() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folderURL = root.appendingPathComponent("folder-opt-in")
        let cacheRoot = root.appendingPathComponent("caches")
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let url1 = folderURL.appendingPathComponent("IMG_0001.jpg")
        let url2 = folderURL.appendingPathComponent("IMG_0002.jpg")
        try Self.writePatternJPEG(
            to: url1, kind: .highContrastStripes, timestamp: "2026:11:01 12:00:00")
        try Self.writePatternJPEG(
            to: url2, kind: .highContrastStripes, timestamp: "2026:11:01 12:00:00")

        final class FlagBox: @unchecked Sendable {
            var enabled = false
        }
        let flag = FlagBox()

        let stores = FolderLibrarySession.Stores(
            access: FolderAccess(
                store: RecentFolderStore(fileURL: root.appendingPathComponent("recents.json"))),
            writes: MarkWriteQueue(storeDirectory: root.appendingPathComponent("marks")),
            groups: SimilarGroupsCache(directory: root.appendingPathComponent("groups")))
        let library = FolderLibrarySession(
            stores: Task { stores },
            caches: Task.detached(priority: .userInitiated) {
                await FolderLibrarySession.makeCaches(in: cacheRoot)
            },
            similarGroupsEnabled: { true },
            groupSharpnessHintsEnabled: { flag.enabled })

        let model = BrowsingModel(library: library)
        await model.openPickedFolder(folderURL)

        try await waitFor {
            !model.isFolderOpening
                && model.preparationStatus.phase == .complete
                && model.preparationStatus.readyForBothCount == 2
                && model.groups.count == 1
        }

        let scheduler = try #require(library.activeSharpnessScheduler)
        let s1 = try #require(library.scannedSet(for: model.photos[0].id))
        let s2 = try #require(library.scannedSet(for: model.photos[1].id))
        let folderID = library.folder
        let req1 = try #require(
            FolderPreparationAccountant.makeRegionRequest(for: s1, folder: folderID))
        let req2 = try #require(
            FolderPreparationAccountant.makeRegionRequest(for: s2, folder: folderID))

        // With default OFF, preparation finishes (.regionsOnly + previews) without .scored work.
        #expect(await scheduler.cachedAnalyses(for: [req1, req2], mode: .scored).isEmpty)

        // Enabling Group sharpness hints while the folder is open queues & completes .scored work.
        flag.enabled = true
        await model.setGroupSharpnessHintsEnabled(true)
        try await waitFor {
            await scheduler.cachedAnalyses(for: [req1, req2], mode: .scored).count == 2
        }

        await library.closeFolder()
        await model.drainActions()
    }

    nonisolated fileprivate static func writePatternJPEG(
        to url: URL,
        kind: TestPatternKind,
        timestamp: String = "2026:11:01 12:00:00"
    ) throws {
        let image = makePatternImage(width: 800, height: 600, kind: kind)
        let properties: [CFString: Any] = [
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: timestamp,
                kCGImagePropertyExifOffsetTimeOriginal: "+00:00",
                kCGImagePropertyExifPixelXDimension: 800,
                kCGImagePropertyExifPixelYDimension: 600,
                kCGImagePropertyExifSubjectArea: [400, 300, 160, 120],
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFModel: "TestCam"
            ],
        ]
        let destination = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))
    }

    nonisolated fileprivate static func makePatternImage(
        width: Int, height: Int, kind: TestPatternKind
    ) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        switch kind {
        case .uniformGray:
            context.setFillColor(gray: 0.5, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        case .mildContrast:
            context.setFillColor(gray: 0.45, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(gray: 0.55, alpha: 1)
            for x in stride(from: 0, to: width, by: 16) {
                context.fill(CGRect(x: x, y: 0, width: 8, height: height))
            }
        case .highContrastStripes:
            context.setFillColor(gray: 0.02, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(gray: 0.98, alpha: 1)
            for x in stride(from: 0, to: width, by: 16) {
                context.fill(CGRect(x: x, y: 0, width: 8, height: height))
            }
        }
        return context.makeImage()!
    }
}

private enum TestPatternKind {
    case uniformGray
    case mildContrast
    case highContrastStripes
}

private struct SharpnessGroupFixture {
    let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func photo(_ name: String, kind: TestPatternKind) throws -> PhotoSet {
        let url = directory.appendingPathComponent(name)
        try GroupSharpnessBadgeAndSchedulingTests.writePatternJPEG(to: url, kind: kind)
        return try PhotoSet(
            folderID: FolderIdentity(rawValue: "group-sharpness-tests"),
            relativeFolderPath: "", jpegURL: url)
    }

    @MainActor
    func makeEnvironment(
        photos: [PhotoSet],
        heldURLs: Set<URL> = [],
        faceGate: GroupFaceGate = GroupFaceGate(holding: false)
    ) -> GroupPipelineEnv {
        let gate = GroupReadGate(heldURLs: heldURLs)
        let pipeline = DetailPipeline(
            cache: DetailCache(),
            reader: GroupPipelineReader(gate: gate),
            sizes: GroupNativeSize()
        )
        let scheduler = RegionSharpnessScheduler(
            analyzer: RegionSharpnessAnalyzer(
                reader: DetailRegionSharpnessReading(details: pipeline),
                faces: GroupFaceDetector(gate: faceGate)
            )
        )
        let byID = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0) })
        let source = PipelineDetailImages(
            pipeline: pipeline,
            set: { byID[$0] },
            regionScheduler: scheduler
        )
        return GroupPipelineEnv(
            source: source, pipeline: pipeline, scheduler: scheduler, gate: gate, faceGate: faceGate
        )
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

private struct GroupPipelineEnv {
    let source: PipelineDetailImages
    let pipeline: DetailPipeline
    let scheduler: RegionSharpnessScheduler
    let gate: GroupReadGate
    let faceGate: GroupFaceGate

    func window(for photo: PhotoSet) -> DetailPhotoWindow {
        DetailPhotoWindow(
            id: UUID(), current: DetailNeighbour(photo: photo.id, position: 0),
            neighbours: [], direction: 1, mode: .rawFirst, screenPixels: 1200)
    }

    func finish() async {
        await gate.releaseAll()
        await faceGate.release()
        await source.closeRegionAnalysis()
        await pipeline.close()
    }
}

private actor GroupReadGate {
    private var heldURLs: Set<URL>
    private var waiters: [URL: [CheckedContinuation<Void, Never>]] = [:]
    private(set) var startedURLs: [URL] = []

    init(heldURLs: Set<URL>) { self.heldURLs = heldURLs }

    func waitIfHeld(url: URL) async {
        startedURLs.append(url)
        guard heldURLs.contains(url) else { return }
        await withCheckedContinuation { waiters[url, default: []].append($0) }
    }

    func release(url: URL) {
        heldURLs.remove(url)
        let pending = waiters.removeValue(forKey: url) ?? []
        for waiter in pending { waiter.resume() }
    }

    func releaseAll() {
        heldURLs.removeAll()
        let pending = waiters.values.flatMap { $0 }
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }
}

private struct GroupPipelineReader: DetailReading {
    let gate: GroupReadGate

    func read(_ step: DetailPreviewStep, displayPixels: Int) async -> DetailReadOutcome {
        await gate.waitIfHeld(url: step.source.url)
        return .image(
            loadJPEG(url: step.source.url)
                ?? GroupSharpnessBadgeAndSchedulingTests.makePatternImage(
                    width: 800, height: 600, kind: .uniformGray))
    }

    func fullRaster(_ source: DetailSource) async -> DetailReadOutcome {
        await gate.waitIfHeld(url: source.url)
        return .image(
            loadJPEG(url: source.url)
                ?? GroupSharpnessBadgeAndSchedulingTests.makePatternImage(
                    width: 800, height: 600, kind: .uniformGray))
    }

    func nativeRAW(_ source: DetailSource) async -> CGImage? { nil }

    func screenRAW(_ source: DetailSource, longEdge: Int) async -> CGImage? { nil }

    private func loadJPEG(url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

private struct GroupNativeSize: DetailNativeSizeReading {
    func nativeSize(of reference: DetailSource, isRAW: Bool) -> CGSize? {
        CGSize(width: 800, height: 600)
    }
}

private actor GroupFaceGate {
    private var holding: Bool
    private var waiters: [CheckedContinuation<Void, Never>] = []
    init(holding: Bool) { self.holding = holding }

    func detect() async -> FaceDetectionOutcome {
        if holding { await withCheckedContinuation { waiters.append($0) } }
        return .faces([])
    }

    func release() {
        holding = false
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }
}

private struct GroupFaceDetector: FaceRegionDetecting {
    let gate: GroupFaceGate
    func detectFaces(on image: CGImage) async -> FaceDetectionOutcome { await gate.detect() }
}

private final class ObservationSignalBox: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false

    var didFire: Bool {
        lock.lock()
        defer { lock.unlock() }
        return fired
    }

    func signal() {
        lock.lock()
        fired = true
        lock.unlock()
    }
}

private final class CounterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [PhotoIdentity: Int] = [:]

    func increment(_ id: PhotoIdentity) {
        lock.lock()
        counts[id, default: 0] += 1
        lock.unlock()
    }

    func count(for id: PhotoIdentity) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return counts[id, default: 0]
    }
}

private actor PrefetchAdmissionGate {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isReleased = false

    var waiterCount: Int { waiters.count }

    func run(_ body: @Sendable () async -> Void) async {
        if !isReleased {
            await withCheckedContinuation { waiters.append($0) }
        }
        await body()
    }

    func release() {
        isReleased = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }
}

@MainActor
private final class MutableGroupSharpnessSource: DetailRegionSharpnessSource {
    private let scores: [PhotoIdentity: Double]
    private let folder: FolderIdentity
    var holdNextPreparation = false
    private(set) var prepareCallCount = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    var isWaitingInPreparation: Bool { !waiters.isEmpty }

    init(scores: [PhotoIdentity: Double], folder: FolderIdentity) {
        self.scores = scores
        self.folder = folder
    }

    func analyzeRegions(
        for photo: PhotoIdentity,
        group: [PhotoIdentity],
        nearby: [PhotoIdentity],
        onAutofocus: @escaping @Sendable (RegionSharpnessPathResult) -> Void
    ) async -> RegionSharpnessAnalysis? { nil }

    func prepareGroupSharpness(
        members: [PhotoIdentity],
        current: PhotoIdentity?
    ) async -> DetailGroupSharpnessPreparation {
        prepareCallCount += 1
        if holdNextPreparation {
            holdNextPreparation = false
            await withCheckedContinuation { waiters.append($0) }
        }
        guard members.count >= 2 else { return .empty }
        var keyToPhotoID: [SharpnessResultKey: PhotoIdentity] = [:]
        var analyses: [PhotoIdentity: RegionSharpnessAnalysis] = [:]
        for id in members {
            guard let score = scores[id] else { continue }
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(folder.rawValue)-\(id.stem).jpg")
            let key = SharpnessResultKey(
                folderSession: folder.rawValue,
                photo: url,
                revision: ThumbnailRevision(size: 100, modificationTime: .distantPast),
                parametersVersion: 1,
                mode: .scored
            )
            keyToPhotoID[key] = id
            analyses[id] = RegionSharpnessAnalysis(
                autofocus: .unavailable(
                    .noAutofocusMetadata(
                        AutofocusMetadataEvidence(
                            inspected: [], cameraMake: "Test", exifOrientation: 1)
                    )),
                faces: .regions([
                    RegionSharpnessEvidence(
                        kind: .face,
                        groupIndex: 0,
                        region: NormalizedRegion(x: 0.3, y: 0.2, width: 0.3, height: 0.4),
                        score: RegionSharpnessScore(
                            tenengradMeanSquare: score, sampledPixels: 64, sampledWidth: 8,
                            sampledHeight: 8),
                        unavailableBecause: nil)
                ]),
                acquisitionFailure: nil,
                timings: RegionSharpnessTimings()
            )
        }
        return DetailGroupSharpnessPreparation(
            analyses: analyses,
            keyToPhotoID: keyToPhotoID,
            urlsByPhotoID: [:],
            expectsSchedulerUpdates: false
        )
    }

    func releaseHeldPreparation() {
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }
}
