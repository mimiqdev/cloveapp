import CloveCore
import Testing

@testable import Clove

@MainActor
struct DetailAllReviewedToastTests {
    @Test func alreadyReviewedEditsAndUnmarkingDoNotTriggerUntilReMarked() async throws {
        let library = ControlledPhotoLibrary(rejected: ["p2"], stems: ["p1", "p2"])
        let browsing = BrowsingModel(library: library, similarGroupsEnabled: false)
        browsing.openFolder()
        library.reportScanFinished()
        try await waitFor { !browsing.isFolderOpening }

        let photo = library.identity("p1")
        func mark(_ rating: Rating) -> DetailAllReviewedToast? {
            let hadUnmarked = browsing.sidebarCounts.unmarked > 0
            browsing.apply(.rating(rating), to: photo)
            return DetailAllReviewedToast(
                hadUnmarkedBefore: hadUnmarked, countsAfter: browsing.sidebarCounts)
        }

        let four = try #require(Rating(rawValue: 4))
        let five = try #require(Rating(rawValue: 5))
        #expect(mark(four)?.totalCount == 2)
        #expect(mark(five) == nil)
        #expect(mark(.unrated) == nil)
        #expect(browsing.sidebarCounts.unmarked == 1)
        #expect(mark(five)?.totalCount == 2)
        await browsing.drainActions()
    }
}
