import CloveCore
import CoreGraphics

/// Layout and window attachment arrive independently. The native edge stays constant across
/// split-view resizes so changing the split can reuse the same screen render.
struct DetailPreviewRequest: Equatable {
    let photo: PhotoIdentity
    let screenPixels: Int?

    init(photo: PhotoIdentity, size: CGSize, nativeEdge: Int?) {
        self.photo = photo
        screenPixels = size.width > 0 && size.height > 0 ? nativeEdge : nil
    }
}

struct DetailFocusRequest {
    let photo: PhotoIdentity
    let group: [PhotoIdentity]
    let nearby: [PhotoIdentity]

    init?(photo: PhotoIdentity, enabled: Bool, timeline: DetailTimeline, order: [GridPhoto]) {
        guard enabled else { return nil }
        self.photo = photo
        group =
            timeline.activeGroup(containing: photo)?.visibleMembers.map(\.id).filter { $0 != photo }
            ?? []
        let position = order.firstIndex { $0.id == photo } ?? 0
        nearby = [position - 1, position + 1].compactMap {
            order.indices.contains($0) ? order[$0].id : nil
        }
    }
}

extension ActiveBrowsingGroup {
    func keepsZoom(from previous: PhotoIdentity?, to current: PhotoIdentity) -> Bool {
        guard let previous, previous != current else { return false }
        return visibleMembers.contains { $0.id == previous }
            && visibleMembers.contains { $0.id == current }
    }
}

/// Keeps the last visible pixels until a thumbnail for the incoming photo arrives.
@MainActor
enum DetailPendingThumbnail {
    static func show(
        previous: CGImage?, cached: GridThumbnailOutcome?,
        load: () async -> CGImage?, display: (CGImage?) -> Void
    ) async -> Bool {
        guard !Task.isCancelled else { return false }
        if case .image(let thumbnail) = cached {
            display(thumbnail)
            return true
        }
        display(previous)
        let thumbnail = await load()
        guard !Task.isCancelled else { return false }
        if let thumbnail { display(thumbnail) }
        return true
    }
}
