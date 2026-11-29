import Foundation
import Testing

import CloveCore

/// How the storages G1 routes each field to combine into the marks a cell shows
/// (PRD P0-05, P0-07; G1 decisions 2, 5–6).
@Suite("Marks composition")
struct PhotoMarksCompositionTests {
    private let folder = FolderIdentity(rawValue: "marks-composition-tests")

    /// The persistence of a RAW set, whose rating and label live in its sidecar (decision 2).
    private func rawPersistence() throws -> MarkPersistence {
        let set = try PhotoSet(
            folderID: folder, relativeFolderPath: "DCIM/100CAM",
            rawURL: URL(fileURLWithPath: "/photos/DCIM/100CAM/MMQ05184.ARW"))
        return set.markPersistence
    }

    /// The persistence of a standalone JPEG, whose marks stay in Clove (decision 6).
    private func standalonePersistence() throws -> MarkPersistence {
        let set = try PhotoSet(
            folderID: folder, relativeFolderPath: "DCIM/100CAM",
            jpegURL: URL(fileURLWithPath: "/photos/DCIM/100CAM/IMG_0001.JPG"))
        return set.markPersistence
    }

    @Test func nothingReadReadsAsUnmarked() throws {
        let marks = PhotoMarks(stored: nil, xmp: nil, persistence: try rawPersistence())
        #expect(marks == PhotoMarks())
    }

    @Test func aRawSetReadsOnlyItsSidecarEvenWhenCloveHoldsMarks() throws {
        let marks = PhotoMarks(
            stored: CloveStoredMarks(rating: .rejected),
            xmp: XMPMarks(
                rating: .rated(Rating(rawValue: 4) ?? .unrated),
                label: ColourLabel(colour: .red)),
            persistence: try rawPersistence())

        // A RAW set's marks, Reject included, live in its sidecar only (G1 decision 2).
        #expect(marks.rating.rawValue == 4)
        #expect(marks.label.colour == .red)
        #expect(!marks.isRejected)
    }

    @Test func anExplicitSidecarClearNeverRevivesStoredMarks() throws {
        // A previously marked standalone JPEG keeps its identity when a RAW joins it, so Clove
        // may still hold the old marks. The RAW's explicit clear is the user's choice (decision 2).
        let marks = PhotoMarks(
            stored: CloveStoredMarks(
                rating: Rating(rawValue: 3) ?? .unrated, label: ColourLabel(colour: .green)),
            xmp: XMPMarks(rating: .rated(.unrated), label: .clear),
            persistence: try rawPersistence())

        #expect(marks.rating == .unrated)
        #expect(marks.label.isClear)
    }

    @Test func aStandaloneSetKeepsItsCloveStoredMarks() throws {
        let marks = PhotoMarks(
            stored: CloveStoredMarks(
                rating: Rating(rawValue: 3) ?? .unrated, label: ColourLabel(colour: .green)),
            xmp: XMPMarks(rating: .rated(Rating(rawValue: 5) ?? .unrated)),
            persistence: try standalonePersistence())

        // A standalone set is never given a sidecar, so a packet cannot override Clove (decision 6).
        #expect(marks.rating.rawValue == 3)
        #expect(marks.label.colour == .green)
        #expect(!marks.isRejected)
    }

    @Test func aSidecarRatingMinusOneReadsAsReject() throws {
        let marks = PhotoMarks(
            xmp: XMPMarks(rating: XMPRating(-1)), persistence: try rawPersistence())
        #expect(marks.rating == .rejected)
        #expect(marks.isRejected)
    }

    @Test func anotherOutOfRangeRatingReadsAsUnrated() throws {
        // Only −1 is Reject; every other out-of-range value has no place in Clove's marks.
        let external = PhotoMarks(
            xmp: XMPMarks(rating: XMPRating(6)), persistence: try rawPersistence())
        #expect(external.rating == .unrated)
        #expect(!external.isRejected)
    }

    @Test func anUnknownExternalLabelIsKept() throws {
        let marks = PhotoMarks(
            xmp: XMPMarks(label: ColourLabel(rawValue: "Chartreuse")),
            persistence: try rawPersistence())
        #expect(marks.label.rawValue == "Chartreuse")
        #expect(marks.label.colour == nil)
        #expect(!marks.label.isClear)
    }

    @Test func deduplicatesKeywordsPreservingCaseAndFirstSeenOrder() {
        #expect(
            PhotoKeywords.deduplicated(["", "Harbour", "harbour", "", "Harbour", "dawn", "dawn"])
                == ["Harbour", "harbour", "dawn"])
    }

    @Test func aRawSetReadsKeywordsFromSidecarOnly() throws {
        let marks = PhotoMarks(
            stored: CloveStoredMarks(keywords: ["stored-ignored"]),
            embedded: XMPMarks(keywords: ["embedded-ignored"]),
            xmp: XMPMarks(keywords: ["sidecar", "sidecar", ""]),
            persistence: try rawPersistence())
        #expect(marks.keywords == ["sidecar"])
    }

    @Test func aStandaloneSetFallsBackToEmbeddedKeywordsAndRespectsExplicitClear() throws {
        let persistence = try standalonePersistence()
        let embedded = XMPMarks(
            rating: XMPRating(4),
            label: ColourLabel(colour: .blue),
            keywords: ["fjord", "winter"])

        let untouched = PhotoMarks(stored: nil, embedded: embedded, persistence: persistence)
        #expect(untouched.rating.rawValue == 4)
        #expect(untouched.label.colour == .blue)
        #expect(untouched.keywords == ["fjord", "winter"])

        let clearedInClove = PhotoMarks(
            stored: CloveStoredMarks(keywords: []),
            embedded: embedded,
            persistence: persistence)
        #expect(clearedInClove.rating.rawValue == 4)
        #expect(clearedInClove.label.colour == .blue)
        #expect(clearedInClove.keywords.isEmpty)

        let editedInClove = PhotoMarks(
            stored: CloveStoredMarks(keywords: ["dawn", "dawn"]),
            embedded: embedded,
            persistence: persistence)
        #expect(editedInClove.keywords == ["dawn"])

        let updated = editedInClove.applying(.keywords(["", "Norway", "Norway"]))
        #expect(updated.keywords == ["Norway"])
        #expect(updated.rating.rawValue == 4)
    }

    @Test func aRawSetReadsOrientationFromSidecarOnlyWhileStandaloneUsesCloveStorageOnly() throws {
        let rawMarks = PhotoMarks(
            stored: CloveStoredMarks(orientation: .down),
            embedded: XMPMarks(orientation: .oriented(.left)),
            xmp: XMPMarks(orientation: .oriented(.right)),
            persistence: try rawPersistence())
        #expect(rawMarks.orientation == .right)

        // Absent or external XMP orientation on a RAW set stays nil rather than falling back to Clove storage.
        let unsetRaw = PhotoMarks(
            stored: CloveStoredMarks(orientation: .down),
            xmp: XMPMarks(orientation: .unset),
            persistence: try rawPersistence())
        #expect(unsetRaw.orientation == nil)

        let externalRaw = PhotoMarks(
            stored: CloveStoredMarks(orientation: .down),
            xmp: XMPMarks(orientation: .external(9)),
            persistence: try rawPersistence())
        #expect(externalRaw.orientation == nil)
        #expect(externalRaw.orientationState == .external(9))
        #expect(
            externalRaw.applying(.rating(try #require(Rating(rawValue: 2)))).orientationState
                == .external(9))

        // Standalone JPEG/HIF reads orientation override from CloveMarkStore only.
        let untouchedStandalone = PhotoMarks(
            stored: nil,
            embedded: XMPMarks(orientation: .oriented(.left)),
            xmp: XMPMarks(orientation: .oriented(.down)),
            persistence: try standalonePersistence())
        #expect(untouchedStandalone.orientation == nil)

        let overriddenStandalone = PhotoMarks(
            stored: CloveStoredMarks(orientation: .right),
            embedded: XMPMarks(orientation: .oriented(.left)),
            xmp: XMPMarks(orientation: .oriented(.down)),
            persistence: try standalonePersistence())
        #expect(overriddenStandalone.orientation == .right)
    }

    @Test func applyingOrientationChangeUpdatesOrClearsWithoutTouchingOtherMarks() throws {
        let initial = PhotoMarks(
            rating: try #require(Rating(rawValue: 4)),
            label: ColourLabel(colour: .green),
            keywords: ["fjord"])
        let rotated = initial.applying(.orientation(.right))
        #expect(rotated.orientation == .right)
        #expect(rotated.rating.rawValue == 4)
        #expect(rotated.label == ColourLabel(colour: .green))
        #expect(rotated.keywords == ["fjord"])

        let rerated = rotated.applying(.rating(try #require(Rating(rawValue: 5))))
        #expect(rerated.orientation == .right)
        #expect(rerated.rating.rawValue == 5)

        let cleared = rerated.applying(.orientation(nil))
        #expect(cleared.orientation == nil)
        #expect(cleared.rating.rawValue == 5)
        #expect(cleared.label == ColourLabel(colour: .green))
        #expect(cleared.keywords == ["fjord"])
    }
}
