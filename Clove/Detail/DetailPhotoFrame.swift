import CloveCore
import CloveImaging
import SwiftUI

/// One photo's frame in a filmstrip: its thumbnail, its marks, and its accessibility selection
/// trait (PRD P0-04; PRD In-group culling, layout).
///
/// Rejected thumbnails dim without a reject badge; filmstrips compose tile elevation and
/// ``FilmstripCurrentPhotoMarker`` outside this frame so the marker stays at full opacity.
struct DetailPhotoFrame: View {
    /// The photo the frame draws (PRD P0-05).
    let photo: GridPhoto

    /// Whether this is the photo on screen (PRD P0-04).
    let isCurrent: Bool

    /// The grid thumbnails the frame draws (PRD P0-03).
    let thumbnails: any GridThumbnailSource

    /// The frame's side in points; the filmstrip uses one size and Compare another.
    var side: CGFloat = 56
    var height: CGFloat?
    var showsMarks = true
    var appliesRejectedDimming = true
    var groupSharpnessAdvisory: GroupSharpnessAdvisory? = nil
    var groupSharpnessBadgeSize: GroupSharpnessBadge.Size = .standard

    @Environment(\.appLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.cloveReduceMotionOverride) private var reduceMotionOverride

    @State private var thumbnail: CGImage?
    @State private var settledPhotoID: PhotoIdentity?

    private var effectiveReduceMotion: Bool {
        reduceMotionOverride ?? reduceMotion
    }

    private var visibleGroupSharpnessAdvisory: GroupSharpnessAdvisory? {
        Self.visibleAdvisory(for: groupSharpnessAdvisory, isRejected: photo.marks.isRejected)
    }

    var body: some View {
        let badgeAnimation =
            CloveMotion.shouldAnimateMarkChange(
                settledPhotoID: settledPhotoID, currentPhotoID: photo.id)
            ? CloveMotion.micro(reduceMotion: effectiveReduceMotion) : nil

        pixels
            .frame(width: side, height: height ?? side)
            .clipped()
            // PRD In-group culling: rejected photos dim neutrally with desaturation so a cull
            // decision reads at a glance without white haze on Light themes.
            .rejectedThumbnailDimming(appliesRejectedDimming && photo.marks.isRejected)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .topLeading) {
                groupSharpnessOverlay
                    .animation(badgeAnimation, value: visibleGroupSharpnessAdvisory)
            }
            .overlay(alignment: .bottomLeading) {
                if showsMarks { marks }
            }
            .onChange(of: photo.id, initial: true) { _, newID in
                settledPhotoID = newID
            }
            .task(id: photo.id) {
                guard thumbnail == nil else { return }
                if case .image(let pixels) = await thumbnails.thumbnail(
                    for: photo.id, priority: .visible)
                {
                    thumbnail = pixels
                }
            }
            .accessibilityLabel(photo.fileName)
            .accessibilityValue(
                Self.accessibilityValue(
                    for: photo.marks,
                    advisory: groupSharpnessAdvisory,
                    language: language
                )
            )
            .accessibilityAddTraits(isCurrent ? [.isSelected] : [])
    }

    static func visibleAdvisory(
        for advisory: GroupSharpnessAdvisory?,
        isRejected: Bool
    ) -> GroupSharpnessAdvisory? {
        guard !isRejected, let advisory, GroupSharpnessBadge.showsBadge(for: advisory) else {
            return nil
        }
        return advisory
    }

    static func advisoryText(
        for advisory: GroupSharpnessAdvisory?,
        isRejected: Bool,
        language: ResolvedAppLanguage = .english
    ) -> String? {
        guard let visible = visibleAdvisory(for: advisory, isRejected: isRejected) else {
            return nil
        }
        switch visible {
        case .best:
            return AppLocalization.string("Sharper in group", language: language)
        case .soft:
            return AppLocalization.string("Softer in group", language: language)
        case .neutral:
            return nil
        }
    }

    static func accessibilityValue(
        for marks: PhotoMarks,
        advisory: GroupSharpnessAdvisory?,
        language: ResolvedAppLanguage = .english
    ) -> String {
        let base = MarkSummary.text(for: marks, language: language)
        guard
            let advisoryText = Self.advisoryText(
                for: advisory, isRejected: marks.isRejected, language: language)
        else {
            return base
        }
        return "\(base) · \(advisoryText)"
    }

    @ViewBuilder private var groupSharpnessOverlay: some View {
        Group {
            if let visibleGroupSharpnessAdvisory {
                GroupSharpnessBadge(
                    advisory: visibleGroupSharpnessAdvisory,
                    size: groupSharpnessBadgeSize
                )
                .transition(.opacity)
            }
        }
        .padding(groupSharpnessBadgeSize.inset)
    }

    /// The photo's grid thumbnail, or the empty frame while it loads or fails.
    @ViewBuilder private var pixels: some View {
        if let image = resolvedThumbnail {
            Image(
                decorative: PhotoDisplayOrientation(photo: photo).orientedImage(image),
                scale: 1
            )
            .resizable()
            .scaledToFill()
        } else {
            Rectangle().fill(Color.clove.surface.card)
        }
    }

    private var resolvedThumbnail: CGImage? {
        if let thumbnail { return thumbnail }
        if case .image(let cached) = thumbnails.cachedThumbnail(for: photo.id) {
            return cached
        }
        return nil
    }

    /// The rating and Reject the photo carries, over its thumbnail (PRD In-group culling, layout).
    @ViewBuilder private var marks: some View {
        HStack(spacing: 3) {
            if let stars = photo.marks.rating.starCount {
                Label("\(stars)", systemImage: "star.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.caption2)
                    .foregroundStyle(Color.clove.rating.on)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.clove.surface.glass, in: Capsule())
            }
        }
        .padding(3)
    }
}
