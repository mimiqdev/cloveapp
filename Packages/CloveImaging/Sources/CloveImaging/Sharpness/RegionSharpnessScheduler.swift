import Foundation
import Synchronization

/// Cancelling an interactive caller retires its callback while compatible background work
/// continues for other callers. The flag closes delivery before the cancellation actor hop.
private final class SharpnessCallbackLifetime: Sendable {
    private let active = Mutex(true)

    func end() { active.withLock { $0 = false } }

    func deliver(_ body: () -> Void) {
        active.withLock { if $0 { body() } }
    }
}

/// Which pool a queued analysis belongs to (#216's priority order: current photo, then its
/// burst/similar group, then nearby/prefetch, then the remaining folder).
public enum SharpnessWorkPriority: Int, CaseIterable, Hashable, Sendable, Comparable {
    /// The photo the person is looking at.
    case current = 0
    /// Other members of the current burst/similar group.
    case group = 1
    /// Photos around the current one, and explicit prefetch.
    case nearby = 2
    /// Every remaining photo of the open folder.
    case folder = 3

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Lifecycle notifications emitted by ``RegionSharpnessScheduler`` so folder-level observers can
/// track settled analyses and source invalidations without polling.
public enum SharpnessSchedulerEvent: Sendable {
    case settled(
        key: SharpnessResultKey, request: RegionSharpnessRequest, analysis: RegionSharpnessAnalysis?
    )
    case invalidated(sources: [URL])
}

/// Per-stage queue/active counts and entry timings, for later device measurement (#216).
/// Exposed as recorded facts; no performance claim is derived here.
public struct SharpnessSchedulerSnapshot: Sendable, Equatable {
    public struct Stage: Sendable, Equatable {
        /// Analyses waiting for this stage's budget.
        public let queued: Int
        /// Stage entries currently running.
        public let active: Int
        /// Stage entries admitted since the scheduler was created.
        public let startedCount: Int
        /// Stage entries finished since the scheduler was created.
        public let finishedCount: Int
        /// Wall-clock of the most recent finished entries, oldest first.
        public let durations: [ContinuousClock.Duration]
    }

    public let paused: Bool
    /// Jobs holding no stage slot right now, by priority: the queue a promotion or demotion
    /// reorders. A job that never started holds only its request (#216's "queued jobs hold
    /// identifiers/paths, not decoded images").
    public let queuedByPriority: [SharpnessWorkPriority: Int]
    public let stages: [SharpnessAnalysisStage: Stage]
}

/// The prioritized execution policy around ``RegionSharpnessAnalyzer`` (#216).
///
/// What this actor owns and what it deliberately does not:
///
/// - **Stage budgets.** Metadata reading and face/eye localization each keep their own bound.
///   Admission is asked per stage, so priorities are reconsidered whenever a slot frees — the
///   issue's "reconsider priorities between stages".
/// - **No mid-stage displacement.** A running Vision request or metadata read is uncancellable at
///   this layer; it finishes and the newly prioritized work takes the next slot, exactly the
///   issue's fallback for pipelines without cancellation.
/// - **Queued jobs are records.** A job's analysis task parks at its first stage admission,
///   so a thousand queued jobs are a thousand parked tasks holding requests — files and
///   revisions — and nothing else. Completed results go to ``RegionSharpnessResultStore`` as
///   compact facts; no queued job or stored record ever holds pixels.
/// - **The engine's own rules are untouched.** One detection request per analysis and #215's
///   early-AF delivery all live in the analyzer; this type only decides when each stage may run.
public actor RegionSharpnessScheduler {
    /// How many finished stage durations each stage keeps for measurement.
    private static let recordedDurations = 64

    public nonisolated let parametersVersion: Int

    private let baseAnalyzer: RegionSharpnessAnalyzer
    private let results: RegionSharpnessResultStore

    /// Stage slot ownership identity: pairing the job key with its generation prevents an
    /// invalidated generation draining an uncancellable read from sharing or releasing a
    /// replacement job's stage slot.
    private struct StageToken: Hashable, Sendable {
        let key: SharpnessResultKey
        let generation: Int
    }

    private struct StageState {
        var limit: Int
        /// Stage entries currently holding a slot. Counted by `(key, generation)` so a dropped job
        /// draining its uncancellable read and a same-key replacement stay independently bounded.
        var activeTokens: Set<StageToken> = []
        var startedCount: Int = 0
        var finishedCount: Int = 0
        var durations: [ContinuousClock.Duration] = []
        var starts: [StageToken: ContinuousClock.Instant] = [:]
        var waiters: [Waiter] = []

        var active: Int { activeTokens.count }
    }

    private struct Waiter {
        let token: StageToken
        let sequence: Int
        let continuation: CheckedContinuation<Void, any Error>

        var key: SharpnessResultKey { token.key }
    }

    /// One photo's unit of work. While queued this is only identifiers; the analysis task
    /// exists once `task` is set and parks at its first stage admission.
    private struct Job {
        let key: SharpnessResultKey
        let request: RegionSharpnessRequest
        var priority: SharpnessWorkPriority
        let sequence: Int
        var waiters: [CheckedContinuation<RegionSharpnessAnalysis?, Never>] = []
        var task: Task<Void, Never>?
        /// The AF answer, once produced, and every interactive joiner still waiting for it.
        /// Background work records the answer too, so a later current photo can receive it.
        var autofocus: RegionSharpnessPathResult?
        var autofocusWaiters: [@Sendable (RegionSharpnessPathResult) -> Void] = []
    }

    private var stages: [SharpnessAnalysisStage: StageState]
    private var jobs: [SharpnessResultKey: Job] = [:]
    private var nextSequence = 0
    private var waiterSequence = 0
    /// The job generation of one key: bumped on every drop, so a task that was already
    /// running for a dropped job can never settle or publish for the job that replaced it
    /// (#216: never publish a result for another photo or folder session).
    private var generations: [SharpnessResultKey: Int] = [:]
    private var paused = false
    /// Parked-on-pause continuations keyed by job, so a cancelled job's park is resumed on
    /// invalidate/drop instead of leaking until resume (#216).
    private var pausedWaiters: [SharpnessResultKey: [CheckedContinuation<Void, Never>]] = [:]
    /// Keys whose paused continuations were resumed by ``resume()`` and are still re-entering
    /// stage admission; prevents lower-priority woken tasks from stealing free stage slots before
    /// higher-priority resuming tasks arrive.
    private var resumingKeys: Set<SharpnessResultKey> = []
    private var closed = false
    private var invalidationEpoch: UInt64 = 0
    private var groupFocusEpoch: UInt64 = 0
    private var latestInvalidationEpoch: [URL: UInt64] = [:]
    private var eventContinuations: [UUID: AsyncStream<SharpnessSchedulerEvent>.Continuation] = [:]

    // MARK: - Lifecycle

    /// - Parameters:
    ///   - analyzer: the engine whose stages this scheduler admits. Its reader, detector, and
    ///     scorer are shared; each job runs through a copy gated by this scheduler.
    ///   - metadataWorkers: the ImageIO metadata and focusmeta read budget.
    ///   - detectionWorkers: the face/eye localization budget (the issue's starting value: 1).
    ///   - acquisitionWorkers: the shared high-resolution acquisition budget (default: 1).
    ///   - scoringWorkers: the local Tenengrad scoring budget (default: 2).
    ///   - results: the compact result store shared by interactive and background requests.
    ///   - parametersVersion: the detector/localization version baked into every result key.
    public init(
        analyzer: RegionSharpnessAnalyzer,
        metadataWorkers: Int = 2,
        detectionWorkers: Int = 1,
        acquisitionWorkers: Int = 1,
        scoringWorkers: Int = 2,
        results: RegionSharpnessResultStore = RegionSharpnessResultStore(capacity: 512),
        parametersVersion: Int = 2
    ) {
        precondition(
            metadataWorkers >= 1 && detectionWorkers >= 1
                && acquisitionWorkers >= 1 && scoringWorkers >= 1)
        self.baseAnalyzer = analyzer
        self.results = results
        self.parametersVersion = parametersVersion
        var configured: [SharpnessAnalysisStage: StageState] = [:]
        for stage in SharpnessAnalysisStage.allCases {
            let limit =
                switch stage {
                case .metadataRead: metadataWorkers
                case .faceDetection: detectionWorkers
                case .pixelAcquisition: acquisitionWorkers
                case .regionScoring: scoringWorkers
                }
            configured[stage] = StageState(limit: limit)
        }
        self.stages = configured
    }

    // MARK: - Observation and cache inspection

    public func events() -> AsyncStream<SharpnessSchedulerEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: SharpnessSchedulerEvent.self)
        guard !closed else {
            continuation.finish()
            return stream
        }
        let id = UUID()
        eventContinuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeEventContinuation(id) }
        }
        return stream
    }

    /// Reads revision-valid cached analyses (memory then disk) for the supplied requests without
    /// altering memory LRU order or scheduling new analysis work.
    public func cachedAnalyses(
        for requests: [RegionSharpnessRequest],
        mode: SharpnessAnalysisMode = .regionsOnly
    ) async -> [SharpnessResultKey: RegionSharpnessAnalysis] {
        guard !closed, !requests.isEmpty else { return [:] }
        let epoch = invalidationEpoch
        var memoryHits: [(SharpnessResultKey, RegionSharpnessRequest, RegionSharpnessAnalysis)] = []
        var misses: [(SharpnessResultKey, RegionSharpnessRequest)] = []
        var seen: Set<SharpnessResultKey> = []
        for request in requests {
            let key = resultKey(for: request, mode: mode)
            guard seen.insert(key).inserted else { continue }
            if let cached = results.peekMemoryResult(for: key) {
                memoryHits.append((key, request, cached))
            } else if results.hasDiskCache {
                misses.append((key, request))
            }
        }
        guard !misses.isEmpty else {
            var found: [SharpnessResultKey: RegionSharpnessAnalysis] = [:]
            for (key, _, analysis) in memoryHits { found[key] = analysis }
            return found
        }
        let resultsStore = results
        let diskHits = await withTaskExecutorPreference(ImageWorkExecutor.current) {
            misses.compactMap {
                key, request -> (
                    SharpnessResultKey, RegionSharpnessRequest, RegionSharpnessAnalysis
                )? in
                guard let analysis = resultsStore.diskAnalysis(for: key) else { return nil }
                return (key, request, analysis)
            }
        }
        guard !closed else { return [:] }
        var found: [SharpnessResultKey: RegionSharpnessAnalysis] = [:]
        for (key, request, analysis) in memoryHits where !wasInvalidated(request, since: epoch) {
            found[key] = analysis
        }
        for (key, request, analysis) in diskHits where !wasInvalidated(request, since: epoch) {
            found[key] = analysis
        }
        return found
    }

    // MARK: - Submitting work

    /// Queues photos for background analysis. Requests already running or already cached (in
    /// memory or on disk) are not queued again; an interactive priority is never lowered by a
    /// background submit (#216, #239).
    public func submit(
        _ requests: [RegionSharpnessRequest],
        priority: SharpnessWorkPriority,
        mode: SharpnessAnalysisMode = .regionsOnly
    ) async {
        guard !closed else { return }
        guard results.hasDiskCache else {
            for request in requests { submit(request, priority: priority, mode: mode) }
            pump()
            return
        }
        var pendingDiskChecks: [RegionSharpnessRequest] = []
        var seenKeys: Set<SharpnessResultKey> = []
        for request in requests {
            let key = resultKey(for: request, mode: mode)
            guard seenKeys.insert(key).inserted else { continue }
            if results.memoryResult(for: key) != nil { continue }
            if var existing = jobs[key] {
                if priority < existing.priority {
                    existing.priority = priority
                    jobs[key] = existing
                }
                continue
            }
            pendingDiskChecks.append(request)
        }
        guard !pendingDiskChecks.isEmpty else {
            pump()
            return
        }
        let epoch = invalidationEpoch
        let resultsStore = results
        let version = parametersVersion
        let loaded = await withTaskExecutorPreference(ImageWorkExecutor.current) {
            pendingDiskChecks.map { request -> (RegionSharpnessRequest, RegionSharpnessAnalysis?) in
                let key = Self.resultKey(for: request, parametersVersion: version, mode: mode)
                return (request, resultsStore.diskAnalysis(for: key))
            }
        }
        guard !closed else { return }
        for (request, diskAnalysis) in loaded {
            if wasInvalidated(request, since: epoch) { continue }
            let key = resultKey(for: request, mode: mode)
            if results.memoryResult(for: key) != nil { continue }
            if let diskAnalysis {
                results.storeInMemory(
                    RegionSharpnessRecord(key: key, request: request, analysis: diskAnalysis))
                continue
            }
            submit(request, priority: priority, mode: mode)
        }
        pump()
    }

    /// Queues multi-photo similar groups for background analysis at `priority` (defaulting to
    /// low-priority `.folder` and `.scored` mode), skipping singletons (`count < 2`).
    public func submitSimilarGroups(
        _ groups: [[RegionSharpnessRequest]],
        priority: SharpnessWorkPriority = .folder,
        mode: SharpnessAnalysisMode = .scored
    ) async {
        guard !closed else { return }
        var queued: [RegionSharpnessRequest] = []
        var seenAcrossGroups: Set<SharpnessResultKey> = []
        for group in groups {
            var uniqueInGroup: [RegionSharpnessRequest] = []
            var seenInGroup: Set<SharpnessResultKey> = []
            for request in group {
                let key = resultKey(for: request, mode: mode)
                if seenInGroup.insert(key).inserted {
                    uniqueInGroup.append(request)
                }
            }
            guard uniqueInGroup.count >= 2 else { continue }
            for request in uniqueInGroup {
                let key = resultKey(for: request, mode: mode)
                if seenAcrossGroups.insert(key).inserted {
                    queued.append(request)
                }
            }
        }
        guard !queued.isEmpty else { return }
        await submit(queued, priority: priority, mode: mode)
    }

    /// One photo's analysis at interactive priority (#216): a valid cached result (memory or disk)
    /// returns without new work, an in-flight analysis is joined (and promoted), and only a new
    /// photo starts work. Returns nil when the scheduler closed or the photo was invalidated.
    ///
    /// `onAutofocus` receives the AF path before face detection or pixel scoring completes (#215).
    /// A current joiner gets an already-produced answer immediately or shares the eventual early
    /// delivery; a cached revisit gets the cached AF answer. Generation checks still suppress
    /// callbacks from dropped work.
    public func analyzeCurrent(
        _ request: RegionSharpnessRequest,
        mode: SharpnessAnalysisMode = .regionsOnly,
        onAutofocus: (@Sendable (RegionSharpnessPathResult) -> Void)? = nil
    ) async -> RegionSharpnessAnalysis? {
        guard !closed, !Task.isCancelled else { return nil }
        let key = resultKey(for: request, mode: mode)
        if let cached = results.memoryResult(for: key) {
            onAutofocus?(cached.autofocus)
            return cached
        }
        if jobs[key] == nil, results.hasDiskCache {
            let epoch = invalidationEpoch
            let resultsStore = results
            let diskAnalysis = await withTaskExecutorPreference(ImageWorkExecutor.current) {
                resultsStore.diskAnalysis(for: key)
            }
            guard !closed, !Task.isCancelled, !wasInvalidated(request, since: epoch) else {
                return nil
            }
            if let cached = results.memoryResult(for: key) {
                onAutofocus?(cached.autofocus)
                return cached
            }
            if let diskAnalysis {
                results.storeInMemory(
                    RegionSharpnessRecord(key: key, request: request, analysis: diskAnalysis))
                onAutofocus?(diskAnalysis.autofocus)
                return diskAnalysis
            }
        }
        if jobs[key] == nil {
            submit(request, priority: .current, mode: mode)
            pump()
        }
        let lifetime = SharpnessCallbackLifetime()
        defer { lifetime.end() }
        return await withTaskCancellationHandler {
            guard !Task.isCancelled else { return nil }
            return await join(key: key, priority: .current) { result in
                lifetime.deliver { onAutofocus?(result) }
            }
        } onCancel: {
            lifetime.end()
        }
    }

    /// Suspends until the job settles, promoting its priority when the joiner outranks it.
    private func join(
        key: SharpnessResultKey, priority: SharpnessWorkPriority,
        onAutofocus: (@Sendable (RegionSharpnessPathResult) -> Void)?
    ) async -> RegionSharpnessAnalysis? {
        await withCheckedContinuation { continuation in
            guard var job = jobs[key] else {
                let cached = results.memoryResult(for: key)
                if let cached { onAutofocus?(cached.autofocus) }
                continuation.resume(returning: cached)
                return
            }
            // Joining at a higher priority promotes the shared work (#216).
            if priority < job.priority { job.priority = priority }
            if let autofocus = job.autofocus {
                onAutofocus?(autofocus)
            } else if let onAutofocus {
                job.autofocusWaiters.append(onAutofocus)
            }
            job.waiters.append(continuation)
            jobs[key] = job
            pump()
        }
    }

    private func submit(
        _ request: RegionSharpnessRequest, priority: SharpnessWorkPriority,
        mode: SharpnessAnalysisMode
    ) {
        let key = resultKey(for: request, mode: mode)
        if results.memoryResult(for: key) != nil { return }
        if var existing = jobs[key] {
            if priority < existing.priority {
                existing.priority = priority
                jobs[key] = existing
            }
            return
        }
        nextSequence += 1
        // The job's generation is what lets an old dropped task be told apart from a newer
        // same-key job: every submit and every drop retires the previous generation (#216).
        generations[key] = (generations[key] ?? 0) + 1
        jobs[key] = Job(
            key: key, request: request, priority: priority, sequence: nextSequence)
    }

    // MARK: - Navigation priorities

    /// Applies #216's priority order for the folder view the person is in now: the current
    /// photo, its burst/similar group, and nearby/prefetch photos keep or gain their rank,
    /// and every queued or running analysis of the same `mode` an earlier view promoted is
    /// demoted back to folder priority — rapid navigation leaves no obsolete urgent backlog.
    public func focus(
        current: RegionSharpnessRequest,
        group: [RegionSharpnessRequest] = [],
        nearby: [RegionSharpnessRequest] = [],
        mode: SharpnessAnalysisMode = .regionsOnly,
        cancellingObsolete: Bool = false
    ) {
        guard !closed else { return }
        let ranked: [(RegionSharpnessRequest, SharpnessWorkPriority)] =
            [(current, .current)] + group.map { ($0, .group) } + nearby.map { ($0, .nearby) }
        let kept = Set(ranked.map { resultKey(for: $0.0, mode: mode) })
        for key in Array(jobs.keys) where key.mode == mode && !kept.contains(key) {
            if cancellingObsolete {
                drop(key: key)
            } else {
                // Folder-wide callers may retain background work at the lowest priority.
                jobs[key]?.priority = .folder
            }
        }
        var assigned: Set<SharpnessResultKey> = []
        for (request, priority) in ranked {
            let key = resultKey(for: request, mode: mode)
            // The first occurrence is the highest rank. A photo that moved from current to
            // group/nearby must lose its old urgency even though its work remains shared.
            guard assigned.insert(key).inserted else { continue }
            if var job = jobs[key] {
                job.priority = priority
                jobs[key] = job
            }
        }
        pump()
    }

    /// Promotes an entered multi-photo group (`members.count >= 2`) immediately to `.group`
    /// (with `current` at `.current`), submitting any uncached/unqueued members and demoting
    /// previously promoted work of the same `mode` back to `.folder`. Singletons (`count < 2`)
    /// are never queued and still demote prior group work.
    public func prioritizeGroup(
        members: [RegionSharpnessRequest],
        current: RegionSharpnessRequest? = nil,
        mode: SharpnessAnalysisMode = .scored
    ) async {
        guard !closed else { return }
        groupFocusEpoch &+= 1
        let epoch = groupFocusEpoch

        var uniqueMembers: [RegionSharpnessRequest] = []
        var seenKeys: Set<SharpnessResultKey> = []
        for request in members {
            let key = resultKey(for: request, mode: mode)
            if seenKeys.insert(key).inserted {
                uniqueMembers.append(request)
            }
        }

        guard uniqueMembers.count >= 2 else {
            for key in Array(jobs.keys) where key.mode == mode && jobs[key]?.priority != .folder {
                jobs[key]?.priority = .folder
            }
            pump()
            return
        }

        let currentKey = current.map { resultKey(for: $0, mode: mode) }
        let targetCurrent: RegionSharpnessRequest? =
            if let current, let currentKey, seenKeys.contains(currentKey) {
                current
            } else {
                nil
            }
        let groupOthers = uniqueMembers.filter {
            resultKey(for: $0, mode: mode) != currentKey
        }
        let orderedRequests = (targetCurrent.map { [$0] } ?? []) + groupOthers

        applyGroupFocus(
            targetCurrent: targetCurrent, groupOthers: groupOthers, kept: seenKeys, mode: mode)

        var uncachedMissing: [(RegionSharpnessRequest, SharpnessWorkPriority)] = []
        for request in orderedRequests {
            let key = resultKey(for: request, mode: mode)
            if results.memoryResult(for: key) != nil || jobs[key] != nil { continue }
            let priority: SharpnessWorkPriority = (key == currentKey) ? .current : .group
            uncachedMissing.append((request, priority))
        }
        guard !uncachedMissing.isEmpty else { return }

        if results.hasDiskCache {
            let invalidEpoch = invalidationEpoch
            let resultsStore = results
            let version = parametersVersion
            let diskResults = await withTaskExecutorPreference(ImageWorkExecutor.current) {
                uncachedMissing.map {
                    request, priority -> (
                        RegionSharpnessRequest, SharpnessWorkPriority, RegionSharpnessAnalysis?
                    ) in
                    let key = Self.resultKey(
                        for: request, parametersVersion: version, mode: mode)
                    return (request, priority, resultsStore.diskAnalysis(for: key))
                }
            }
            guard !closed, epoch == groupFocusEpoch else { return }
            for (request, priority, diskAnalysis) in diskResults {
                if wasInvalidated(request, since: invalidEpoch) { continue }
                let key = resultKey(for: request, mode: mode)
                if results.memoryResult(for: key) != nil { continue }
                if let diskAnalysis {
                    results.storeInMemory(
                        RegionSharpnessRecord(key: key, request: request, analysis: diskAnalysis))
                    continue
                }
                submit(request, priority: priority, mode: mode)
            }
        } else {
            for (request, priority) in uncachedMissing {
                submit(request, priority: priority, mode: mode)
            }
        }

        applyGroupFocus(
            targetCurrent: targetCurrent, groupOthers: groupOthers, kept: seenKeys, mode: mode)
    }

    private func applyGroupFocus(
        targetCurrent: RegionSharpnessRequest?,
        groupOthers: [RegionSharpnessRequest],
        kept: Set<SharpnessResultKey>,
        mode: SharpnessAnalysisMode
    ) {
        for key in Array(jobs.keys) where key.mode == mode && !kept.contains(key) {
            if jobs[key]?.priority != .folder {
                jobs[key]?.priority = .folder
            }
        }
        if let targetCurrent {
            let key = resultKey(for: targetCurrent, mode: mode)
            if var job = jobs[key] {
                job.priority = .current
                jobs[key] = job
            }
        }
        for request in groupOthers {
            let key = resultKey(for: request, mode: mode)
            if var job = jobs[key], job.priority != .group {
                job.priority = .group
                jobs[key] = job
            }
        }
        pump()
    }

    // MARK: - Pause and cancellation

    var isPaused: Bool { paused }

    /// Stops admitting new stage entries; running entries finish. The memory-pressure and
    /// interaction handle (#216) — pair with ``resume()``.
    public func pause() { paused = true }

    /// Continues work stopped by ``pause()``: parked tasks resume, and every stage queue
    /// drains into its free slots, not just the jobs that were waiting on the pause itself.
    public func resume() {
        guard paused else { return }
        paused = false
        let resuming = pausedWaiters
        pausedWaiters.removeAll()
        let orderedKeys = resuming.keys.sorted { lhs, rhs in
            outranks(jobRank(for: lhs), jobRank(for: rhs))
        }
        resumingKeys.formUnion(orderedKeys)
        for key in orderedKeys {
            for waiter in resuming[key] ?? [] { waiter.resume() }
        }
        for stage in SharpnessAnalysisStage.allCases { drain(stage) }
        pump()
    }

    /// Drops queued and running work whose photo set touches any of the given files and
    /// invalidates their stored results — the source-change and folder-close path (#216).
    public func invalidate(sources: [URL]) {
        let files = Set(sources.map { $0.standardizedFileURL })
        guard !files.isEmpty else { return }
        invalidationEpoch &+= 1
        for file in files { latestInvalidationEpoch[file] = invalidationEpoch }
        results.invalidate(sources: sources)
        // Iterated over a copy: dropping mutates the same dictionary (#216).
        for (key, request) in jobs.mapValues(\.request)
        where !Set(request.fileURLs).isDisjoint(with: files) {
            drop(key: key)
        }
        emit(.invalidated(sources: Array(files)))
        pump()
    }

    /// Discards cached memory and disk results (and cancels any matching queued/running jobs)
    /// for the supplied requests without emitting a source-change invalidation event.
    /// When `mode` is `nil`, both `.regionsOnly` and `.scored` entries for `requests` are cleared.
    public func discardResults(
        for requests: [RegionSharpnessRequest],
        mode: SharpnessAnalysisMode? = nil
    ) async {
        guard !requests.isEmpty else { return }
        let modes: [SharpnessAnalysisMode] = mode.map { [$0] } ?? [.regionsOnly, .scored]
        let keys = Array(
            Set(
                requests.flatMap { request in
                    modes.map { resultKey(for: request, mode: $0) }
                }))
        let files = Set(requests.flatMap(\.fileURLs))
        invalidationEpoch &+= 1
        for file in files { latestInvalidationEpoch[file] = invalidationEpoch }
        results.removeMemory(for: keys)
        for key in keys { drop(key: key) }
        let resultsStore = results
        if resultsStore.hasDiskCache {
            await withTaskExecutorPreference(ImageWorkExecutor.current) {
                resultsStore.removeDisk(for: keys)
            }
        }
        pump()
    }

    /// Stops accepting work, cancels everything queued and running, and waits for running
    /// stage entries to drain.
    public func close() async {
        closed = true
        resumingKeys.removeAll()
        for key in Array(pausedWaiters.keys) { resumePausedWaiters(of: key) }
        let running = jobs.values.compactMap(\.task)
        for key in Array(jobs.keys) { drop(key: key) }
        // Admitted stage entries exit through their own path, cancelled or not; awaiting the
        // tasks is what makes the return safe for the folder's security scope.
        for task in running { _ = await task.value }
        let continuations = Array(eventContinuations.values)
        eventContinuations.removeAll()
        for continuation in continuations { continuation.finish() }
    }

    // MARK: - Measurement

    /// How many task admissions are parked on the pause itself. Exposed for tests to observe
    /// that invalidate/drop also ends these parks (#216).
    var pausedAdmissionCount: Int { pausedWaiters.values.reduce(0) { $0 + $1.count } }

    /// Per-stage queue/active counts and recent entry durations (#216).
    public func snapshot() -> SharpnessSchedulerSnapshot {
        var running = Set<SharpnessResultKey>()
        for stage in stages.values {
            for token in stage.activeTokens where isCurrent(token) {
                running.insert(token.key)
            }
        }
        var queued: [SharpnessWorkPriority: Int] = [:]
        for (key, job) in jobs where !running.contains(key) {
            queued[job.priority, default: 0] += 1
        }
        return SharpnessSchedulerSnapshot(
            paused: paused,
            queuedByPriority: queued,
            stages: stages.mapValues { state in
                SharpnessSchedulerSnapshot.Stage(
                    queued: state.waiters.count, active: state.active,
                    startedCount: state.startedCount, finishedCount: state.finishedCount,
                    durations: state.durations)
            })
    }

    // MARK: - Stage admission (the analyzer's gate)

    private func isCurrent(_ token: StageToken) -> Bool {
        jobs[token.key] != nil && (generations[token.key] ?? 0) == token.generation
    }

    /// Requests one stage slot for one job. Suspends while the scheduler is paused, the
    /// budget is full, or a higher-priority photo is waiting; throws when the job was
    /// cancelled, invalidated or closed while it waited.
    func requestStage(
        _ stage: SharpnessAnalysisStage, of key: SharpnessResultKey, generation: Int
    ) async throws {
        let token = StageToken(key: key, generation: generation)
        var clearedResuming = false
        while paused, !closed, isCurrent(token) {
            try Task.checkCancellation()
            // Parked under the job's key, so invalidate/drop can resume (and thereby cancel)
            // this park without waiting for resume (#216).
            await withCheckedContinuation { continuation in
                pausedWaiters[key, default: []].append(continuation)
            }
            if resumingKeys.remove(key) != nil {
                clearedResuming = true
            }
        }
        if resumingKeys.remove(key) != nil {
            clearedResuming = true
        }
        defer {
            if clearedResuming, !paused, !closed, resumingKeys.isEmpty {
                for anyStage in SharpnessAnalysisStage.allCases { drain(anyStage) }
            }
        }
        try Task.checkCancellation()
        guard !closed, isCurrent(token) else { throw CancellationError() }
        guard var state = stages[stage] else { throw CancellationError() }
        let blockedByResuming = hasHigherPriorityResumingKey(than: key)
        let blockedByWaiter = hasHigherPriorityOrEqualWaiter(in: state.waiters, than: key)
        guard state.activeTokens.count < state.limit, !blockedByResuming, !blockedByWaiter else {
            waiterSequence += 1
            let sequence = waiterSequence
            if clearedResuming, !paused, !closed, resumingKeys.isEmpty {
                drain(stage)
            }
            try await withTaskCancellationHandler {
                try await self.park(
                    stage, of: token, sequence: sequence)
            } onCancel: {
                Task { await self.refuseStage(stage, of: key, sequence: sequence) }
            }
            return
        }
        admit(stage, token: token, into: &state)
        stages[stage] = state
    }

    private func jobRank(for key: SharpnessResultKey) -> (SharpnessWorkPriority, Int) {
        guard let job = jobs[key] else { return (.folder, .max) }
        return (job.priority, job.sequence)
    }

    private func outranks(
        _ lhs: (SharpnessWorkPriority, Int), _ rhs: (SharpnessWorkPriority, Int)
    ) -> Bool {
        lhs.0 < rhs.0 || (lhs.0 == rhs.0 && lhs.1 < rhs.1)
    }

    private func hasHigherPriorityResumingKey(than key: SharpnessResultKey) -> Bool {
        let target = jobRank(for: key)
        return resumingKeys.contains { other in
            other != key && jobs[other] != nil && outranks(jobRank(for: other), target)
        }
    }

    private func hasHigherPriorityOrEqualWaiter(
        in waiters: [Waiter], than key: SharpnessResultKey
    ) -> Bool {
        let target = jobRank(for: key)
        return waiters.contains { waiter in
            isCurrent(waiter.token)
                && (waiter.key == key || !outranks(target, jobRank(for: waiter.key)))
        }
    }

    /// Resumes (and thereby ends) every pause-park of one job.
    private func resumePausedWaiters(of key: SharpnessResultKey) {
        let waiters = pausedWaiters.removeValue(forKey: key) ?? []
        for waiter in waiters { waiter.resume() }
    }

    /// Parks one job's stage request in the stage's queue until a slot admits it.
    private func park(
        _ stage: SharpnessAnalysisStage, of token: StageToken, sequence: Int
    ) async throws {
        try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Void, any Error>) in
            stages[stage]?.waiters.append(
                Waiter(token: token, sequence: sequence, continuation: continuation))
        }
    }

    /// Resumes one cancelled waiter with a cancellation error and removes it from the queue.
    func refuseStage(
        _ stage: SharpnessAnalysisStage, of key: SharpnessResultKey, sequence: Int
    ) {
        guard var state = stages[stage] else { return }
        guard
            let index = state.waiters.firstIndex(where: { $0.sequence == sequence })
        else { return }
        let waiter = state.waiters.remove(at: index)
        stages[stage] = state
        waiter.continuation.resume(throwing: CancellationError())
    }

    /// Releases one stage slot and admits the best waiting photo.
    func releaseStage(
        _ stage: SharpnessAnalysisStage, of key: SharpnessResultKey, generation: Int
    ) async {
        let token = StageToken(key: key, generation: generation)
        guard var state = stages[stage], state.activeTokens.remove(token) != nil else { return }
        state.finishedCount += 1
        if let start = state.starts.removeValue(forKey: token) {
            state.durations.append(start.duration(to: .now))
            if state.durations.count > Self.recordedDurations {
                state.durations.removeFirst(state.durations.count - Self.recordedDurations)
            }
        }
        stages[stage] = state
        drain(stage)
        pump()
    }

    /// Admits waiting work into one stage's free slots, best photo first.
    private func drain(_ stage: SharpnessAnalysisStage) {
        guard !paused, !closed else { return }
        while var state = stages[stage], state.activeTokens.count < state.limit,
            let index = bestWaiterIndex(in: state.waiters)
        {
            let waiter = state.waiters.remove(at: index)
            guard isCurrent(waiter.token) else {
                // The job was dropped while its stage entry waited; it never runs.
                stages[stage] = state
                waiter.continuation.resume(throwing: CancellationError())
                continue
            }
            admit(stage, token: waiter.token, into: &state)
            stages[stage] = state
            waiter.continuation.resume()
        }
    }

    private func bestWaiterIndex(in waiters: [Waiter]) -> Int? {
        guard !waiters.isEmpty else { return nil }
        var best = 0
        for index in waiters.indices {
            let current = waiters[index]
            let bestWaiter = waiters[best]
            let currentPriority = jobs[current.key]?.priority ?? .folder
            let bestPriority = jobs[bestWaiter.key]?.priority ?? .folder
            if currentPriority < bestPriority
                || (currentPriority == bestPriority
                    && (jobs[current.key]?.sequence ?? 0) < (jobs[bestWaiter.key]?.sequence ?? 0))
            {
                best = index
            }
        }
        return best
    }

    private func admit(
        _ stage: SharpnessAnalysisStage, token: StageToken, into state: inout StageState
    ) {
        state.activeTokens.insert(token)
        state.startedCount += 1
        state.starts[token] = .now
    }

    // MARK: - Job execution

    /// Starts every job that has no task yet (#216). A started job is not running work: its
    /// task parks at its first stage admission until a slot and the top rank are its.
    private func pump() {
        guard !closed else { return }
        while let key = bestQueuedKey() { start(key) }
    }

    private func bestQueuedKey() -> SharpnessResultKey? {
        var best: (key: SharpnessResultKey, priority: SharpnessWorkPriority, sequence: Int)? = nil
        for (key, job) in jobs where job.task == nil {
            guard
                job.priority < best?.priority ?? .folder
                    || (job.priority == best?.priority ?? .folder
                        && job.sequence < best?.sequence ?? .max)
            else { continue }
            best = (key, job.priority, job.sequence)
        }
        return best?.key
    }

    private func start(_ key: SharpnessResultKey) {
        guard var job = jobs[key], job.task == nil else { return }
        let analyzer = baseAnalyzer
        let request = job.request
        let generation = generations[key] ?? 0
        let gate = SchedulerStageGate(key: key, generation: generation, scheduler: self)
        let owner = self
        let results = results
        // Background-only jobs record AF as well: a later interactive joiner may already
        // be waiting when it lands. Only this generation may deliver to those joiners.
        let forwarder: (@Sendable (RegionSharpnessPathResult) -> Void) = { result in
            Task {
                await owner.deliverEarlyAutofocus(result, for: key, generation: generation)
            }
        }
        let task = Task.detached(priority: .utility) {
            await Self.run(
                analyzer: analyzer, gatedBy: gate, request: request, owner: self, key: key,
                generation: generation, results: results, onAutofocus: forwarder)
        }
        job.task = task
        jobs[key] = job
    }

    /// Forwards an early-AF callback only while its job's generation is still current.
    private func deliverEarlyAutofocus(
        _ result: RegionSharpnessPathResult, for key: SharpnessResultKey, generation: Int
    ) {
        guard generations[key] == generation, var job = jobs[key] else { return }
        job.autofocus = result
        let callbacks = job.autofocusWaiters
        job.autofocusWaiters.removeAll()
        jobs[key] = job
        for callback in callbacks { callback(result) }
    }

    /// One job's analysis, off the actor. Stage admission and settling hop back on, each
    /// with the generation the analysis belongs to.
    private static func run(
        analyzer: RegionSharpnessAnalyzer, gatedBy gate: SchedulerStageGate,
        request: RegionSharpnessRequest, owner: RegionSharpnessScheduler,
        key: SharpnessResultKey, generation: Int, results: RegionSharpnessResultStore,
        onAutofocus: (@Sendable (RegionSharpnessPathResult) -> Void)?
    ) async {
        let analysis = try? await analyzer.gated(by: gate).analyzeGated(
            request, mode: key.mode, onAutofocus: onAutofocus)
        if let analysis, results.hasDiskCache,
            let record = await owner.recordToPersist(
                key: key, generation: generation, analysis: analysis)
        {
            await withTaskExecutorPreference(ImageWorkExecutor.current) {
                results.storeOnDisk(record)
            }
        }
        await owner.settle(key: key, generation: generation, analysis: analysis)
    }

    /// Returns the record to persist to disk if the job is still current and its outcome is
    /// durable; returns nil for dropped jobs or `staleSource`/contention failures.
    private func recordToPersist(
        key: SharpnessResultKey, generation: Int, analysis: RegionSharpnessAnalysis
    ) -> RegionSharpnessRecord? {
        guard !closed, generations[key] == generation, let job = jobs[key],
            RegionSharpnessResultStore.shouldStore(analysis)
        else { return nil }
        return RegionSharpnessRecord(key: key, request: job.request, analysis: analysis)
    }

    /// Publishes one finished analysis to waiters and the store, or clears a cancelled one.
    /// An old generation settles into nothing: its job was dropped and possibly replaced, so
    /// the newer job owns the key's answer (#216).
    private func settle(
        key: SharpnessResultKey, generation: Int, analysis: RegionSharpnessAnalysis?
    ) {
        guard generations[key] == generation else { return }
        guard let job = jobs.removeValue(forKey: key) else {
            return  // dropped while running: nothing to publish
        }
        generations.removeValue(forKey: key)
        if let analysis {
            results.storeInMemory(
                RegionSharpnessRecord(key: key, request: job.request, analysis: analysis))
            // The engine's callback actor hop can race final settlement. Deliver to pending
            // joiners here as well before resuming them, so none misses its AF answer.
            for callback in job.autofocusWaiters { callback(analysis.autofocus) }
        }
        for waiter in job.waiters { waiter.resume(returning: analysis) }
        if !closed {
            emit(.settled(key: key, request: job.request, analysis: analysis))
        }
        pump()
    }

    /// Cancels one job: parked stage entries are refused, its task is cancelled, waiters get
    /// nil.
    private func drop(key: SharpnessResultKey) {
        let clearedResuming = resumingKeys.remove(key) != nil
        guard let job = jobs.removeValue(forKey: key) else {
            if clearedResuming, !paused, !closed, resumingKeys.isEmpty {
                for stage in SharpnessAnalysisStage.allCases { drain(stage) }
            }
            return
        }
        // Any later same-key job is a new generation; this drop retires the old one.
        generations[key] = (generations[key] ?? 0) + 1
        resumePausedWaiters(of: key)
        job.task?.cancel()
        for waiter in job.waiters { waiter.resume(returning: nil) }
        for stage in SharpnessAnalysisStage.allCases {
            // A parked stage entry never started, so it is refused outright — resumed, never
            // silently dropped, or its task would leak. A running entry keeps its slot until
            // it exits: the budget bounds real work, and the uncancellable request
            // underneath is still occupying it.
            guard var state = stages[stage] else { continue }
            let parked = state.waiters.filter { $0.key == key }
            guard !parked.isEmpty else { continue }
            state.waiters.removeAll { $0.key == key }
            stages[stage] = state
            for waiter in parked { waiter.continuation.resume(throwing: CancellationError()) }
        }
        if clearedResuming, !paused, !closed, resumingKeys.isEmpty {
            for stage in SharpnessAnalysisStage.allCases { drain(stage) }
        }
        if !closed {
            emit(.settled(key: key, request: job.request, analysis: nil))
        }
    }

    private func removeEventContinuation(_ id: UUID) {
        eventContinuations.removeValue(forKey: id)
    }

    private func emit(_ event: SharpnessSchedulerEvent) {
        for continuation in eventContinuations.values {
            continuation.yield(event)
        }
    }

    private func wasInvalidated(_ request: RegionSharpnessRequest, since epoch: UInt64) -> Bool {
        request.fileURLs.contains { (latestInvalidationEpoch[$0] ?? 0) > epoch }
    }

    public nonisolated func resultKey(
        for request: RegionSharpnessRequest,
        mode: SharpnessAnalysisMode = .regionsOnly
    ) -> SharpnessResultKey {
        Self.resultKey(for: request, parametersVersion: parametersVersion, mode: mode)
    }

    private nonisolated static func resultKey(
        for request: RegionSharpnessRequest,
        parametersVersion: Int,
        mode: SharpnessAnalysisMode
    ) -> SharpnessResultKey {
        SharpnessResultKey(
            folderSession: request.locationIdentity, photo: request.primaryURL,
            revision: request.primaryRevision, parametersVersion: parametersVersion, mode: mode)
    }
}

/// The per-job ``RegionSharpnessStageGate``: a token carrying the job's key and generation
/// into the scheduler's stage admission.
private struct SchedulerStageGate: RegionSharpnessStageGate {
    let key: SharpnessResultKey
    let generation: Int
    let scheduler: RegionSharpnessScheduler

    func enter(_ stage: SharpnessAnalysisStage) async throws {
        try await scheduler.requestStage(stage, of: key, generation: generation)
    }

    func exit(_ stage: SharpnessAnalysisStage) async {
        await scheduler.releaseStage(stage, of: key, generation: generation)
    }
}

extension RegionSharpnessRequest {
    /// The revision a result key uses: the primary file's revision (G1 decision 1's file).
    /// The request's precondition guarantees at least one file exists.
    fileprivate var primaryRevision: ThumbnailRevision {
        if let raw { return raw.revision }
        if let jpeg { return jpeg.revision }
        if let heif { return heif.revision }
        preconditionFailure("An analysis request needs a file")
    }
}
