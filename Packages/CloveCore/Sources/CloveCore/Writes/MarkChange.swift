import Foundation

/// The requested change to a photo's orientation override.
public enum OrientationChange: Hashable, Sendable {
    /// Leave the stored orientation untouched.
    case keep
    /// Set a standard orientation (`1...8`), clear (`unset`), or restore an external XMP value.
    case set(XMPOrientation)
}

/// One request to change marks on a photo set: the rating, label, keywords, and/or orientation.
///
/// PRD P0-07 and P0-09 describe single and batch writes of a rating (Reject included, as −1)
/// and a colour label. A field left `nil` (or `.keep` for orientation) is not part of the request
/// and keeps its stored value, so a rating change never rewrites the label, keywords, or
/// orientation (PRD How marks reach disk, rule 9).
public struct MarkChange: Hashable, Sendable {
    /// The requested rating, −1 for Reject, or `nil` to leave the stored rating alone
    /// (PRD P0-05).
    public var rating: Rating?
    /// The requested label, or `nil` to leave the stored label alone (PRD disk rules 9–10).
    public var label: ColourLabel?
    /// The requested keywords, `[]` to clear all keywords, or `nil` to leave stored keywords alone.
    public var keywords: [String]?
    /// The requested orientation override change; `.keep` leaves the stored orientation alone.
    public var orientation: OrientationChange

    /// Creates a request that touches only the fields the caller names (PRD P0-07).
    public init(
        rating: Rating? = nil,
        label: ColourLabel? = nil,
        keywords: [String]? = nil,
        orientation: OrientationChange = .keep
    ) {
        self.rating = rating
        self.label = label
        self.keywords = keywords
        self.orientation = orientation
    }

    /// A request that changes only the rating; `.rejected` writes Reject (PRD P0-05).
    public static func rating(_ rating: Rating) -> MarkChange {
        MarkChange(rating: rating)
    }

    /// A request that changes only the colour label (PRD disk rules 9–10).
    public static func label(_ label: ColourLabel) -> MarkChange {
        MarkChange(label: label)
    }

    /// A request that sets or clears (`[]`) only the keywords.
    public static func keywords(_ keywords: [String]) -> MarkChange {
        MarkChange(keywords: keywords)
    }

    /// A request that sets or clears (`nil`) only the orientation override.
    public static func orientation(_ orientation: PhotoOrientation?) -> MarkChange {
        MarkChange(orientation: .set(orientation.map(XMPOrientation.oriented) ?? .unset))
    }

    /// Whether the request names no field at all; an empty change writes nothing.
    public var isEmpty: Bool {
        rating == nil && label == nil && keywords == nil && orientation == .keep
    }

    /// Whether this request clears the mark identified by `kind` back to its cleared state.
    public func isClearing(for kind: MarkKind) -> Bool {
        switch kind {
        case .rating, .reject:
            rating == .unrated
        case .colourLabel:
            label == .clear
        }
    }

}

/// Identifies one returned write result.
public struct MarkChangeID: Hashable, Sendable, CustomStringConvertible {
    /// The underlying identifier; two queues never share a value by construction.
    public let rawValue: UUID

    /// Creates a fresh identifier for an admitted change.
    public init() { self.rawValue = UUID() }

    /// A stable, log-friendly spelling.
    public var description: String { rawValue.uuidString }
}

/// A partial change to the marks Clove keeps in its own storage.
///
/// Standalone JPEG/HIF marks live here. A nil field (or `.keep` for orientation) keeps its stored value.
public struct CloveMarkChange: Hashable, Sendable {
    /// The requested stored rating, or `nil` to keep the stored value (G1 decision 6).
    public var rating: Rating?
    /// The requested stored label, or `nil` to keep the stored value (G1 decision 6).
    public var label: ColourLabel?
    /// The requested stored keywords, `[]` to clear, or `nil` to keep the stored value.
    public var keywords: [String]?
    /// The requested stored orientation override, or `.keep` to keep the stored value.
    public var orientation: OrientationChange

    /// Creates a request against Clove storage (G1 decision 6).
    public init(
        rating: Rating? = nil,
        label: ColourLabel? = nil,
        keywords: [String]? = nil,
        orientation: OrientationChange = .keep
    ) {
        self.rating = rating
        self.label = label
        self.keywords = keywords
        self.orientation = orientation
    }

    /// Whether the request names no field at all.
    public var isEmpty: Bool {
        rating == nil && label == nil && keywords == nil && orientation == .keep
    }
}

/// The marks Clove keeps for one photo in its own storage.
///
/// G1 decision 6 stores new marks for a standalone JPEG/HIF here, Reject included as the
/// rating −1. The marks are absent for a RAW set, whose marks belong to the sidecar
/// (PRD How marks reach disk, rule 2).
public struct CloveStoredMarks: Hashable, Sendable {
    /// A stored rating, or `nil` when Clove stores no rating for the photo (G1 decision 6).
    public var rating: Rating?
    /// A stored label, or `nil` when Clove stores no label for the photo (G1 decision 6).
    public var label: ColourLabel?
    /// Stored keywords (`nil` = untouched in Clove, `[]` = explicitly cleared in Clove).
    public var keywords: [String]?
    /// A stored orientation override, or `nil` when Clove stores none.
    public var orientation: PhotoOrientation?

    /// Creates the stored marks for one photo; the default is nothing stored.
    public init(
        rating: Rating? = nil,
        label: ColourLabel? = nil,
        keywords: [String]? = nil,
        orientation: PhotoOrientation? = nil
    ) {
        self.rating = rating
        self.label = label
        self.keywords = keywords.map(PhotoKeywords.deduplicated)
        self.orientation = orientation
    }

    /// Whether the photo is rejected, which is the stored rating −1 (PRD P0-05).
    public var isRejected: Bool { rating?.isRejected == true }

    /// Whether Clove stores nothing at all for the photo.
    public var isEmpty: Bool {
        rating == nil && label == nil && keywords == nil && orientation == nil
    }
}
