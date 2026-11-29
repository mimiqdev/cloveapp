import CloveCore
import CloveImaging
import Foundation
import Observation

/// Coordinates Group Focus sharpness scheduling, scheduler event streaming, invalidation,
/// and per-group relative advisories for `DetailMarkingView` (#383).
@MainActor @Observable
final class GroupSharpnessCoordinator {
    struct PublishedComparison: Equatable {
        let groupID: GroupID
        let members: [PhotoIdentity]
        let advisories: [PhotoIdentity: GroupSharpnessAdvisory]
    }

    private struct SessionIdentity: Equatable {
        let sourceID: ObjectIdentifier
        let generation: Int
        let groupID: GroupID
        let members: [PhotoIdentity]
    }

    private(set) var published: PublishedComparison?

    var advisories: [PhotoIdentity: GroupSharpnessAdvisory] {
        published?.advisories ?? [:]
    }

    @ObservationIgnored private var activeSession: SessionIdentity?
    @ObservationIgnored private var sessionTask: Task<Void, Never>?

    deinit {
        sessionTask?.cancel()
    }

    func advisories(for expandedGroup: ActiveBrowsingGroup?) -> [PhotoIdentity:
        GroupSharpnessAdvisory]
    {
        let snapshot = published
        guard let expandedGroup,
            let snapshot,
            expandedGroup.id == snapshot.groupID,
            Self.deduplicated(expandedGroup.visibleMembers.map(\.id)) == snapshot.members
        else {
            return [:]
        }
        return snapshot.advisories
    }

    func reset(demoteOn source: (any DetailRegionSharpnessSource)? = nil) {
        clearSession()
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
        current: PhotoIdentity?,
        enabled: Bool = true
    ) async {
        guard enabled else {
            clearSession()
            return
        }
        let uniqueMembers = Self.deduplicated(memberIDs)
        guard let source, let groupID, uniqueMembers.count >= 2 else {
            clearSession()
            if let source {
                _ = await source.prepareGroupSharpness(members: [], current: nil)
            }
            return
        }

        let session = SessionIdentity(
            sourceID: ObjectIdentifier(source),
            generation: generation,
            groupID: groupID,
            members: uniqueMembers
        )
        if session == activeSession {
            _ = await source.prepareGroupSharpness(members: uniqueMembers, current: current)
            return
        }

        sessionTask?.cancel()
        activeSession = session
        published = nil

        let (ready, readyContinuation) = AsyncStream<Void>.makeStream()
        sessionTask = Task { @MainActor [weak self] in
            defer { readyContinuation.finish() }
            let stream = await source.groupSharpnessEvents()
            guard !Task.isCancelled else { return }

            let preparation = await source.prepareGroupSharpness(
                members: uniqueMembers, current: current)
            guard !Task.isCancelled else { return }

            let keyToPhotoID = preparation.keyToPhotoID
            let urlsByPhotoID = preparation.urlsByPhotoID
            var analyses = preparation.analyses

            self?.publishComparison(
                groupID: groupID, members: uniqueMembers, analyses: analyses)
            readyContinuation.finish()

            for await event in stream {
                guard !Task.isCancelled, let self else { break }
                switch event {
                case .settled(let key, _, let analysis):
                    guard key.mode == .scored, let photoID = keyToPhotoID[key] else { continue }
                    if let analysis {
                        analyses[photoID] = analysis
                    } else {
                        analyses.removeValue(forKey: photoID)
                    }
                    self.publishComparison(
                        groupID: groupID, members: uniqueMembers, analyses: analyses)
                case .invalidated(let sources):
                    guard !sources.isEmpty else { continue }
                    let invalidatedURLs = Set(sources)
                    var didInvalidate = false
                    for (photoID, urls) in urlsByPhotoID
                    where !urls.isDisjoint(with: invalidatedURLs) {
                        if analyses.removeValue(forKey: photoID) != nil {
                            didInvalidate = true
                        }
                    }
                    if didInvalidate {
                        self.publishComparison(
                            groupID: groupID, members: uniqueMembers, analyses: analyses)
                    }
                }
            }
        }

        for await _ in ready { break }
    }

    private func clearSession() {
        sessionTask?.cancel()
        sessionTask = nil
        activeSession = nil
        published = nil
    }

    private func publishComparison(
        groupID: GroupID,
        members: [PhotoIdentity],
        analyses: [PhotoIdentity: RegionSharpnessAnalysis]
    ) {
        let comparison = GroupSharpnessComparison.evaluate(
            orderedPhotoIDs: members,
            analyses: analyses
        )
        let next: PublishedComparison? =
            if comparison.isComplete, !comparison.advisories.isEmpty {
                PublishedComparison(
                    groupID: groupID,
                    members: members,
                    advisories: comparison.advisories
                )
            } else {
                nil
            }
        if published != next {
            published = next
        }
    }

    private static func deduplicated(_ memberIDs: [PhotoIdentity]) -> [PhotoIdentity] {
        var seen: Set<PhotoIdentity> = []
        return memberIDs.filter { seen.insert($0).inserted }
    }
}
