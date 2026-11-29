import CloveCore
import CloveImaging
import Foundation
import Observation

/// Coordinates Group Focus sharpness scheduling, scheduler event streaming, invalidation,
/// and per-group relative advisories for `DetailMarkingView` (#383 Stage 2).
@MainActor @Observable
final class GroupSharpnessCoordinator {
    private static let maxTransientRetries = 3
    private static let transientRetryDelay: Duration = .milliseconds(80)

    private struct StoredAnalysis {
        let key: SharpnessResultKey?
        let analysis: RegionSharpnessAnalysis
    }

    private struct PublishedComparison: Equatable {
        var groupID: GroupID?
        var members: [PhotoIdentity] = []
        var advisories: [PhotoIdentity: GroupSharpnessAdvisory] = [:]

        static let empty = PublishedComparison()
    }

    private var published = PublishedComparison.empty

    var advisories: [PhotoIdentity: GroupSharpnessAdvisory] {
        published.advisories
    }

    @ObservationIgnored private weak var activeSource: (any DetailRegionSharpnessSource)?
    @ObservationIgnored private var activeSourceID: ObjectIdentifier?
    @ObservationIgnored private var activeGeneration: Int?
    @ObservationIgnored private var activeGroupID: GroupID?
    @ObservationIgnored private var activeMembers: [PhotoIdentity] = []
    @ObservationIgnored private var activeCurrent: PhotoIdentity?

    @ObservationIgnored private var keyToPhotoID: [SharpnessResultKey: PhotoIdentity] = [:]
    @ObservationIgnored private var urlsByPhotoID: [PhotoIdentity: Set<URL>] = [:]
    @ObservationIgnored private var storedAnalysesByPhotoID: [PhotoIdentity: StoredAnalysis] = [:]
    @ObservationIgnored private var expectsSchedulerUpdates = false

    @ObservationIgnored private var requestSequence: UInt64 = 0
    @ObservationIgnored private var preparationToken: UInt64 = 0
    @ObservationIgnored private var transientRetryCount = 0
    @ObservationIgnored private var isPreparing = false
    @ObservationIgnored private var bufferedEvents: [SharpnessSchedulerEvent] = []
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var retryTask: Task<Void, Never>?

    deinit {
        eventTask?.cancel()
        retryTask?.cancel()
    }

    func advisories(for expandedGroup: ActiveBrowsingGroup?) -> [PhotoIdentity:
        GroupSharpnessAdvisory]
    {
        let snapshot = published
        guard let expandedGroup,
            expandedGroup.id == snapshot.groupID,
            Self.deduplicated(expandedGroup.visibleMembers.map(\.id)) == snapshot.members
        else {
            return [:]
        }
        return snapshot.advisories
    }

    func reset(demoteOn source: (any DetailRegionSharpnessSource)? = nil) {
        requestSequence &+= 1
        retryTask?.cancel()
        retryTask = nil
        eventTask?.cancel()
        eventTask = nil
        activeSource = nil
        activeSourceID = nil
        activeGeneration = nil
        activeGroupID = nil
        activeMembers = []
        activeCurrent = nil
        keyToPhotoID = [:]
        urlsByPhotoID = [:]
        storedAnalysesByPhotoID = [:]
        expectsSchedulerUpdates = false
        transientRetryCount = 0
        invalidateInFlightPreparations()
        clearPublishedComparison()

        if let source {
            Task { @MainActor in
                _ = await source.prepareGroupSharpness(members: [], current: nil)
            }
        }
    }

    func sync(
        source: (any DetailRegionSharpnessSource)?,
        generation: Int,
        groupID: GroupID?,
        memberIDs: [PhotoIdentity],
        current: PhotoIdentity?
    ) async {
        let uniqueMembers = Self.deduplicated(memberIDs)
        let incomingSourceID = source.map { ObjectIdentifier($0) }
        requestSequence &+= 1
        let sequence = requestSequence

        let sourceChanged =
            activeSourceID != incomingSourceID || activeGeneration != generation
        if sourceChanged {
            eventTask?.cancel()
            eventTask = nil
        }

        guard let source, let incomingSourceID, let groupID, uniqueMembers.count >= 2 else {
            retryTask?.cancel()
            retryTask = nil
            clearGroupState(
                keepingSource: sourceChanged ? nil : source,
                sourceID: sourceChanged ? nil : incomingSourceID,
                generation: sourceChanged ? nil : generation)
            if let source {
                _ = await source.prepareGroupSharpness(members: [], current: nil)
            }
            return
        }

        let groupChanged = activeGroupID != groupID || sourceChanged
        let membersChanged = !groupChanged && activeMembers != uniqueMembers
        let currentChanged = !groupChanged && !membersChanged && activeCurrent != current

        if groupChanged {
            retryTask?.cancel()
            retryTask = nil
            transientRetryCount = 0
            storedAnalysesByPhotoID = [:]
            keyToPhotoID = [:]
            urlsByPhotoID = [:]
            clearPublishedComparison()
        } else if membersChanged {
            let memberSet = Set(uniqueMembers)
            storedAnalysesByPhotoID = storedAnalysesByPhotoID.filter {
                memberSet.contains($0.key)
            }
            keyToPhotoID = keyToPhotoID.filter { memberSet.contains($0.value) }
            urlsByPhotoID = urlsByPhotoID.filter { memberSet.contains($0.key) }
            retryTask?.cancel()
            retryTask = nil
            transientRetryCount = 0
            clearPublishedComparison()
        } else if currentChanged {
            retryTask?.cancel()
            retryTask = nil
            transientRetryCount = 0
        }

        activeSource = source
        activeSourceID = incomingSourceID
        activeGeneration = generation
        activeGroupID = groupID
        activeMembers = uniqueMembers
        activeCurrent = current
        let prepToken = beginPreparation()

        if eventTask == nil {
            let stream = await source.groupSharpnessEvents()
            guard !Task.isCancelled,
                requestSequence == sequence,
                activeSourceID == incomingSourceID,
                activeGeneration == generation,
                activeGroupID == groupID,
                activeMembers == uniqueMembers,
                preparationToken == prepToken
            else {
                clearPreparationIfCurrent(prepToken)
                return
            }

            eventTask = Task { @MainActor [weak self] in
                for await event in stream {
                    guard !Task.isCancelled else { break }
                    self?.handleSchedulerEvent(
                        event,
                        sourceID: incomingSourceID,
                        generation: generation
                    )
                }
            }
        }

        let preparation = await source.prepareGroupSharpness(
            members: uniqueMembers, current: current)
        guard !Task.isCancelled,
            requestSequence == sequence,
            activeSourceID == incomingSourceID,
            activeGeneration == generation,
            activeGroupID == groupID,
            activeMembers == uniqueMembers,
            preparationToken == prepToken
        else {
            clearPreparationIfCurrent(prepToken)
            return
        }

        applyPreparation(
            preparation,
            sourceID: incomingSourceID,
            generation: generation,
            token: prepToken,
            allowedMembers: Set(uniqueMembers)
        )
    }

    // MARK: - Scheduler events & comparison

    private func handleSchedulerEvent(
        _ event: SharpnessSchedulerEvent,
        sourceID: ObjectIdentifier,
        generation: Int
    ) {
        guard activeSourceID == sourceID,
            activeGeneration == generation,
            activeGroupID != nil,
            activeMembers.count >= 2
        else { return }

        if isPreparing {
            bufferedEvents.append(event)
            return
        }

        switch event {
        case .settled(let key, _, let analysis):
            guard key.mode == .scored, let photoID = keyToPhotoID[key] else { return }
            if let analysis {
                storedAnalysesByPhotoID[photoID] = StoredAnalysis(key: key, analysis: analysis)
                let single = GroupSharpnessComparison.evaluate(
                    orderedPhotoIDs: [photoID],
                    analyses: [photoID: analysis]
                )
                evaluateComparison()
                if !single.isComplete {
                    scheduleTransientRetryIfNeeded()
                }
            } else {
                storedAnalysesByPhotoID.removeValue(forKey: photoID)
                evaluateComparison()
                scheduleTransientRetryIfNeeded()
            }

        case .invalidated(let sources):
            guard !sources.isEmpty else { return }
            let invalidatedURLs = Set(sources)
            var didInvalidateActiveMember = false
            for (photoID, urls) in urlsByPhotoID where !urls.isDisjoint(with: invalidatedURLs) {
                storedAnalysesByPhotoID.removeValue(forKey: photoID)
                didInvalidateActiveMember = true
            }
            guard didInvalidateActiveMember else { return }
            transientRetryCount = 0
            evaluateComparison()
            scheduleTransientRetryIfNeeded()
        }
    }

    private func evaluateComparison() {
        guard activeGroupID != nil, activeMembers.count >= 2 else {
            clearPublishedComparison()
            return
        }
        let comparison = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: activeMembers,
            analyses: storedAnalysesByPhotoID.mapValues(\.analysis)
        )
        guard comparison.isComplete else {
            clearPublishedComparison()
            return
        }
        retryTask?.cancel()
        retryTask = nil
        publishAdvisories(comparison.advisories)
    }

    private func clearPublishedComparison() {
        if published != .empty {
            published = .empty
        }
    }

    private func publishAdvisories(_ nextAdvisories: [PhotoIdentity: GroupSharpnessAdvisory]) {
        let next =
            if let groupID = activeGroupID, activeMembers.count >= 2, !nextAdvisories.isEmpty {
                PublishedComparison(
                    groupID: groupID,
                    members: activeMembers,
                    advisories: nextAdvisories
                )
            } else {
                PublishedComparison.empty
            }
        if published != next {
            published = next
        }
    }

    private func scheduleTransientRetryIfNeeded() {
        guard expectsSchedulerUpdates,
            let source = activeSource,
            let sourceID = activeSourceID,
            let generation = activeGeneration,
            let groupID = activeGroupID,
            activeMembers.count >= 2,
            transientRetryCount < Self.maxTransientRetries,
            retryTask == nil
        else { return }

        transientRetryCount += 1
        let members = activeMembers
        let current = activeCurrent
        retryTask = Task { @MainActor [weak self] in
            defer { self?.retryTask = nil }
            try? await Task.sleep(for: Self.transientRetryDelay)
            guard !Task.isCancelled, let self,
                self.activeSourceID == sourceID,
                self.activeGeneration == generation,
                self.activeGroupID == groupID,
                self.activeMembers == members
            else { return }

            let prepToken = self.beginPreparation()
            let preparation = await source.prepareGroupSharpness(
                members: members, current: current)
            guard !Task.isCancelled,
                self.activeSourceID == sourceID,
                self.activeGeneration == generation,
                self.activeGroupID == groupID,
                self.activeMembers == members,
                self.preparationToken == prepToken
            else {
                self.clearPreparationIfCurrent(prepToken)
                return
            }

            self.applyPreparation(
                preparation,
                sourceID: sourceID,
                generation: generation,
                token: prepToken,
                allowedMembers: Set(members)
            )
        }
    }

    private func beginPreparation() -> UInt64 {
        preparationToken &+= 1
        isPreparing = true
        bufferedEvents.removeAll()
        return preparationToken
    }

    private func clearPreparationIfCurrent(_ token: UInt64) {
        guard preparationToken == token else { return }
        isPreparing = false
        bufferedEvents.removeAll()
    }

    private func invalidateInFlightPreparations() {
        preparationToken &+= 1
        isPreparing = false
        bufferedEvents.removeAll()
    }

    private func applyPreparation(
        _ preparation: DetailGroupSharpnessPreparation,
        sourceID: ObjectIdentifier,
        generation: Int,
        token: UInt64,
        allowedMembers: Set<PhotoIdentity>
    ) {
        guard preparationToken == token else { return }
        keyToPhotoID = preparation.keyToPhotoID
        urlsByPhotoID = preparation.urlsByPhotoID
        expectsSchedulerUpdates = preparation.expectsSchedulerUpdates

        var expectedKeyByPhotoID: [PhotoIdentity: SharpnessResultKey] = [:]
        expectedKeyByPhotoID.reserveCapacity(preparation.keyToPhotoID.count)
        for (key, photoID) in preparation.keyToPhotoID where allowedMembers.contains(photoID) {
            expectedKeyByPhotoID[photoID] = key
        }

        storedAnalysesByPhotoID = storedAnalysesByPhotoID.filter { photoID, stored in
            guard allowedMembers.contains(photoID),
                let storedKey = stored.key,
                let expectedKey = expectedKeyByPhotoID[photoID]
            else {
                return false
            }
            return storedKey == expectedKey
        }
        for (photoID, analysis) in preparation.analyses where allowedMembers.contains(photoID) {
            storedAnalysesByPhotoID[photoID] = StoredAnalysis(
                key: expectedKeyByPhotoID[photoID],
                analysis: analysis
            )
        }
        isPreparing = false
        let replayed = bufferedEvents
        bufferedEvents.removeAll()
        evaluateComparison()
        for event in replayed {
            handleSchedulerEvent(event, sourceID: sourceID, generation: generation)
        }
    }

    private func clearGroupState(
        keepingSource source: (any DetailRegionSharpnessSource)?,
        sourceID: ObjectIdentifier?,
        generation: Int?
    ) {
        activeSource = source
        activeSourceID = sourceID
        activeGeneration = generation
        activeGroupID = nil
        activeMembers = []
        activeCurrent = nil
        keyToPhotoID = [:]
        urlsByPhotoID = [:]
        storedAnalysesByPhotoID = [:]
        expectsSchedulerUpdates = false
        transientRetryCount = 0
        invalidateInFlightPreparations()
        clearPublishedComparison()
    }

    private static func deduplicated(_ memberIDs: [PhotoIdentity]) -> [PhotoIdentity] {
        var unique: [PhotoIdentity] = []
        var seen: Set<PhotoIdentity> = []
        unique.reserveCapacity(memberIDs.count)
        for id in memberIDs where seen.insert(id).inserted {
            unique.append(id)
        }
        return unique
    }
}
