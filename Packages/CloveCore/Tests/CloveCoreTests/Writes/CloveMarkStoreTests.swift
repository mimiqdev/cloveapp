import Foundation
import Testing

@testable import CloveCore

private let green = ColourLabel(colour: .green)
private let three = Rating(rawValue: 3) ?? .unrated
private let five = Rating(rawValue: 5) ?? .unrated

/// A store rooted in a throwaway folder, with the same file seam a test can fail.
private func makeStore(_ folder: WriteTestFolder, _ double: WriteFileSystemDouble)
    -> CloveMarkStore
{
    CloveMarkStore(directory: folder.file("store"), fileSystem: double)
}

@Test func storedMarksAreWrittenReadBackAndReadForTheFolder() async throws {
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let store = makeStore(folder, WriteFileSystemDouble())
    let identity = try makeIdentity()

    try await store.apply(CloveMarkChange(rating: .rejected, label: green), to: identity)

    let stored = try await store.marks(for: identity)
    #expect(stored?.rating == .rejected)
    #expect(stored?.label == green)
    #expect(stored?.isRejected == true)
    let byFolder = try await store.marks(for: identity.folderID)
    #expect(byFolder.count == 1)
    #expect(byFolder[identity]?.isRejected == true)
    // The store keeps its file inside the injected directory and leaves no staging file.
    let entries = try FileManager.default.contentsOfDirectory(atPath: folder.file("store").path)
    #expect(entries.contains { $0.hasSuffix(".json") })
    #expect(try folder.stagingNames(in: "store").isEmpty)
}

@Test func partialChangesKeepTheStoredFields() async throws {
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let store = makeStore(folder, WriteFileSystemDouble())
    let identity = try makeIdentity()

    try await store.apply(CloveMarkChange(rating: three), to: identity)
    try await store.apply(CloveMarkChange(label: green), to: identity)
    try await store.apply(CloveMarkChange(rating: .rejected), to: identity)

    let stored = try #require(try await store.marks(for: identity))
    #expect(stored.rating == .rejected)
    #expect(stored.label == green)
    #expect(stored.isRejected)
}

@Test func clearingAStoredLabelRemovesIt() async throws {
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let store = makeStore(folder, WriteFileSystemDouble())
    let identity = try makeIdentity()

    try await store.apply(CloveMarkChange(rating: five, label: green), to: identity)
    try await store.apply(CloveMarkChange(label: .clear), to: identity)

    let stored = try #require(try await store.marks(for: identity))
    #expect(stored.label == nil)
    #expect(stored.rating == five)
}

@Test func clearingARejectKeepsTheStoredLabel() async throws {
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let store = makeStore(folder, WriteFileSystemDouble())
    let identity = try makeIdentity()
    try await store.apply(CloveMarkChange(rating: .rejected, label: green), to: identity)

    let cleared = try await store.clearReject(for: identity)
    let stored = try #require(try await store.marks(for: identity))

    #expect(cleared)
    #expect(stored.isRejected == false)
    // Clearing Reject leaves the photo unrated (PRD P0-05).
    #expect(stored.rating == nil)
    #expect(stored.label == green)
    #expect(try await store.clearReject(for: identity) == false)
}

@Test func aPhotoWithNothingStoredIsRemovedFromTheFile() async throws {
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let store = makeStore(folder, WriteFileSystemDouble())
    let identity = try makeIdentity()
    try await store.apply(CloveMarkChange(rating: .rejected), to: identity)

    try await store.apply(CloveMarkChange(rating: .unrated, label: .clear), to: identity)

    #expect(try await store.marks(for: identity) == nil)
}

@Test func foldersHaveSeparateStorageFiles() async throws {
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let store = makeStore(folder, WriteFileSystemDouble())
    let first = try makeIdentity("first")
    let second = PhotoIdentity(
        folderID: makeFolderIdentity("other"), relativeFolderPath: "", stem: "MMQ05184")

    try await store.apply(CloveMarkChange(rating: .rejected), to: first)
    try await store.apply(CloveMarkChange(rating: .rejected), to: second)

    #expect(try await store.marks(for: first.folderID).count == 1)
    #expect(try await store.marks(for: second.folderID).count == 1)
    let entries = try FileManager.default.contentsOfDirectory(atPath: folder.file("store").path)
    #expect(entries.filter { $0.hasSuffix(".json") }.count == 2)
}

@Test func aFreshStoreInstanceReadsTheConfirmedFile() async throws {
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let first = makeStore(folder, WriteFileSystemDouble())
    let identity = try makeIdentity()
    try await first.apply(CloveMarkChange(rating: .rejected, label: green), to: identity)

    let second = makeStore(folder, WriteFileSystemDouble())
    let stored = try #require(try await second.marks(for: identity))

    #expect(stored.rating == .rejected)
    #expect(stored.label == green)
    #expect(stored.isRejected)
}

@Test func damagedMarkStorageIsReportedAndNeverOverwritten() async throws {
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let store = makeStore(folder, WriteFileSystemDouble())
    let identity = try makeIdentity()
    try await store.apply(CloveMarkChange(rating: .rejected), to: identity)
    let file = await store.fileURL(for: identity.folderID)
    let corrupt = Data("{ this is not Clove storage".utf8)
    try corrupt.write(to: file)

    do {
        try await store.apply(CloveMarkChange(rating: .unrated), to: identity)
        Issue.record("Expected the damaged file to be refused")
    } catch let error as CloveMarkStoreError {
        guard case .corruptStorage(let url, _) = error else {
            Issue.record("Expected corruptStorage, got \(error)")
            return
        }
        #expect(url == file)
    }
    #expect(try Data(contentsOf: file) == corrupt)
    #expect(try folder.stagingNames(in: "store").isEmpty)
    do {
        _ = try await store.marks(for: identity)
        Issue.record("Expected reading the damaged file to throw")
    } catch let error as CloveMarkStoreError {
        guard case .corruptStorage = error else {
            Issue.record("Expected corruptStorage, got \(error)")
            return
        }
    }
}

@Test func anOutOfRangeStoredRatingIsCorruptStorage() async throws {
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let store = makeStore(folder, WriteFileSystemDouble())
    let identity = try makeIdentity()
    try FileManager.default.createDirectory(
        at: folder.file("store"), withIntermediateDirectories: true)
    let file = await store.fileURL(for: identity.folderID)
    let json = """
        {"version":1,"folderID":"\(identity.folderID.rawValue)","photos":\
        [{"relativeFolderPath":"","stem":"mmq05184","rating":9}]}
        """
    try Data(json.utf8).write(to: file)

    do {
        _ = try await store.marks(for: identity)
        Issue.record("Expected an out-of-range rating to be refused")
    } catch let error as CloveMarkStoreError {
        guard case .corruptStorage = error else {
            Issue.record("Expected corruptStorage, got \(error)")
            return
        }
    }
}

@Test func aWriteFailureKeepsThePreviousFileAndLeavesNoStaging() async throws {
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let double = WriteFileSystemDouble()
    let store = makeStore(folder, double)
    let identity = try makeIdentity()
    try await store.apply(CloveMarkChange(rating: .rejected), to: identity)
    let file = await store.fileURL(for: identity.folderID)
    let before = try Data(contentsOf: file)
    double.fail(.replace, at: file, with: POSIXError(.ENOSPC))

    do {
        try await store.apply(CloveMarkChange(rating: three), to: identity)
        Issue.record("Expected the failed replacement to throw")
    } catch {
        let failure = MarkWriteFailure(classifying: error)
        #expect(failure.reason == .insufficientSpace)
    }
    #expect(try Data(contentsOf: file) == before)
    #expect(try folder.stagingNames(in: "store").isEmpty)
}

@Test func concurrentWritesToDifferentPhotosOfOneFolderKeepEveryEntry() async throws {
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let store = makeStore(folder, WriteFileSystemDouble())
    let folderID = makeFolderIdentity()

    try await withThrowingTaskGroup(of: Void.self) { group in
        for index in 0..<20 {
            group.addTask {
                try await store.apply(
                    CloveMarkChange(rating: .rejected),
                    to: PhotoIdentity(
                        folderID: folderID, relativeFolderPath: "DCIM", stem: "IMG_\(index)"))
            }
        }
        try await group.waitForAll()
    }

    let stored = try await store.marks(for: folderID)
    #expect(stored.count == 20)
    #expect(stored.values.filter { !$0.isRejected }.isEmpty)
    #expect(try folder.stagingNames(in: "store").isEmpty)
}

@Test func storedKeywordsDistinguishExplicitClearFromUntouchedAndKeepV1JSONCompatible()
    async throws
{
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let store = makeStore(folder, WriteFileSystemDouble())
    let identity = try makeIdentity()

    // Legacy version-1 JSON without a `keywords` key decodes as `keywords == nil`.
    try FileManager.default.createDirectory(
        at: folder.file("store"), withIntermediateDirectories: true)
    let file = await store.fileURL(for: identity.folderID)
    let legacyJSON = """
        {"version":1,"folderID":"\(identity.folderID.rawValue)","photos":\
        [{"relativeFolderPath":"\(identity.relativeFolderPath)","stem":"\(identity.stem)",\
        "rating":4,"label":"Green"}]}
        """
    try Data(legacyJSON.utf8).write(to: file)

    let legacyStored = try #require(try await store.marks(for: identity))
    #expect(legacyStored.rating?.rawValue == 4)
    #expect(legacyStored.label == green)
    #expect(legacyStored.keywords == nil)

    // Setting keywords preserves order and drops empties; clearing keeps `[]` non-nil.
    try await store.apply(
        CloveMarkChange(keywords: ["Harbour", "", "harbour", "Harbour"]), to: identity)
    #expect(try await store.marks(for: identity)?.keywords == ["Harbour", "harbour"])

    try await store.apply(
        CloveMarkChange(rating: .unrated, label: .clear, keywords: []), to: identity)
    let cleared = try #require(try await store.marks(for: identity))
    #expect(cleared.rating == nil)
    #expect(cleared.label == nil)
    #expect(cleared.keywords == [])
}

@Test func clearRejectAndRekeyPreserveStoredKeywords() async throws {
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let store = makeStore(folder, WriteFileSystemDouble())
    let source = try makeIdentity("rekey")
    let destination = PhotoIdentity(
        folderID: source.folderID, relativeFolderPath: "Sub", stem: "RENAMED")

    try await store.apply(
        CloveMarkChange(rating: .rejected, label: green, keywords: ["sea", "dawn"]),
        to: source)
    #expect(try await store.clearReject(for: source))
    let afterReject = try #require(try await store.marks(for: source))
    #expect(afterReject.rating == nil)
    #expect(afterReject.label == green)
    #expect(afterReject.keywords == ["sea", "dawn"])

    try await store.rekey(from: source, to: destination)
    #expect(try await store.marks(for: source) == nil)
    let moved = try #require(try await store.marks(for: destination))
    #expect(moved.label == green)
    #expect(moved.keywords == ["sea", "dawn"])
}

@Test func storedOrientationPersistsReloadsClearsAndRejectsInvalidJSON() async throws {
    let folder = try WriteTestFolder()
    defer { folder.remove() }
    let store = makeStore(folder, WriteFileSystemDouble())
    let identity = try makeIdentity("orientation")

    // Legacy version-1 JSON without `orientation` decodes cleanly with `orientation == nil`.
    try FileManager.default.createDirectory(
        at: folder.file("store"), withIntermediateDirectories: true)
    let file = await store.fileURL(for: identity.folderID)
    let legacyJSON = """
        {"version":1,"folderID":"\(identity.folderID.rawValue)","photos":\
        [{"relativeFolderPath":"\(identity.relativeFolderPath)","stem":"\(identity.stem)",\
        "rating":3}]}
        """
    try Data(legacyJSON.utf8).write(to: file)
    let legacy = try #require(try await store.marks(for: identity))
    #expect(legacy.orientation == nil)
    #expect(legacy.rating == three)

    // Persist orientation override alongside existing rating, and reload from a fresh store instance.
    try await store.apply(CloveMarkChange(orientation: .set(.oriented(.right))), to: identity)
    let reloadedStore = makeStore(folder, WriteFileSystemDouble())
    let rotated = try #require(try await reloadedStore.marks(for: identity))
    #expect(rotated.rating == three)
    #expect(rotated.orientation == .right)

    // Clear Reject and rekey both preserve stored orientation.
    try await reloadedStore.apply(CloveMarkChange(rating: .rejected), to: identity)
    #expect(try await reloadedStore.clearReject(for: identity))
    #expect(try await reloadedStore.marks(for: identity)?.orientation == .right)

    let movedIdentity = PhotoIdentity(
        folderID: identity.folderID, relativeFolderPath: "Sub", stem: "MOVED")
    try await reloadedStore.rekey(from: identity, to: movedIdentity)
    #expect(try await reloadedStore.marks(for: movedIdentity)?.orientation == .right)

    // Clearing orientation when no other marks remain removes the photo entry.
    try await reloadedStore.apply(CloveMarkChange(orientation: .set(.unset)), to: movedIdentity)
    #expect(try await reloadedStore.marks(for: movedIdentity) == nil)

    // Invalid stored orientation (outside 1...8) is treated as corrupt storage.
    let invalidJSON = """
        {"version":1,"folderID":"\(identity.folderID.rawValue)","photos":\
        [{"relativeFolderPath":"\(identity.relativeFolderPath)","stem":"\(identity.stem)",\
        "orientation":9}]}
        """
    try Data(invalidJSON.utf8).write(to: file)
    do {
        _ = try await reloadedStore.marks(for: identity)
        Issue.record("Expected an out-of-range orientation to be refused")
    } catch let error as CloveMarkStoreError {
        guard case .corruptStorage = error else {
            Issue.record("Expected corruptStorage, got \(error)")
            return
        }
    }
}

/// A photo identity for a test folder.
private func makeIdentity(_ name: String = "folder") throws -> PhotoIdentity {
    PhotoIdentity(
        folderID: makeFolderIdentity(name), relativeFolderPath: "DCIM", stem: "MMQ05184")
}
