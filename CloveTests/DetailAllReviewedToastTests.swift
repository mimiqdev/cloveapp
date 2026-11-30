import CloveCore
import Foundation
import SwiftUI
import Testing
import UIKit

@testable import Clove

extension HostedPresentationTests {

    @Test func alreadyReviewedEditsAndUnmarkingDoNotTriggerUntilReMarked() async throws {
        try await withWindow { window in
            let library = ControlledPhotoLibrary(rejected: ["p2"], stems: ["p1", "p2"])
            let browsing = BrowsingModel(library: library, similarGroupsEnabled: false)
            browsing.openFolder()
            library.reportScanFinished()
            try await waitFor("folder did not open") { !browsing.isFolderOpening }

            let p1 = library.identity("p1")
            let fourStars = try #require(Rating(rawValue: 4))
            let fiveStars = try #require(Rating(rawValue: 5))
            browsing.apply(.rating(fourStars), to: p1)
            await browsing.drainActions()
            #expect(browsing.sidebarCounts.all == 2)
            #expect(browsing.sidebarCounts.unmarked == 0)

            let store = makeSettingsStore(destination: .stay)
            let framesBox = AllReviewedFrameBox()
            window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            let host = UIHostingController(
                rootView: DetailScreen(
                    browsing: browsing, images: SampleDetailImages(),
                    presentation: .constant(.focus)
                )
                .environment(store)
                .environment(\.scenePhase, .active)
                .environment(\.cloveTheme, .dark)
                .onTapPickerFramesChange {
                    framesBox.frames = $0
                    if $0["clove.detail.allReviewedToast"] != nil {
                        framesBox.sawToast = true
                    }
                })
            host.traitOverrides.horizontalSizeClass = .compact
            window.rootViewController = host
            window.makeKeyAndVisible()

            browsing.openPhoto(p1)
            try await waitFor("DetailScreen mounted on already-reviewed folder") {
                self.firstSubview(DetailZoomContainerView.self, in: window)?.allowsMarking == true
            }
            let preview = try #require(firstSubview(DetailZoomContainerView.self, in: window))

            // Editing an already-reviewed folder never triggers All reviewed toast.
            preview.onMarkingSwipe?(fiveStars)
            await browsing.drainActions()
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
            #expect(browsing.shownMarks(for: p1).rating == fiveStars)
            #expect(browsing.sidebarCounts.unmarked == 0)
            #expect(!framesBox.sawToast)

            // Clearing back to unmarked leaves 1 unmarked photo and does not trigger the toast.
            preview.onMarkingSwipe?(.unrated)
            await browsing.drainActions()
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
            #expect(browsing.shownMarks(for: p1).isUnmarked)
            #expect(browsing.sidebarCounts.unmarked == 1)
            #expect(!framesBox.sawToast)

            // Marking that newly unmarked photo now transitions 1 -> 0 and shows the toast.
            preview.onMarkingSwipe?(fiveStars)
            try await waitFor("All reviewed toast appeared after marking cleared photo") {
                framesBox.frames["clove.detail.allReviewedToast"] != nil
            }
        }
    }

    private func makeSettingsStore(destination: AutoAdvanceDestination) -> SettingsStore {
        let storage = SampleSettingsStorage()
        let store = SettingsStore(
            persistence: SettingsPersistence(storage: storage),
            rememberedAdvanceStorage: storage)
        store.markGestureGuideSeen()
        store.update {
            $0.autoAdvance = AutoAdvance(destination: destination)
        }
        return store
    }

}

@MainActor
private final class AllReviewedFrameBox {
    var frames: [String: CGRect] = [:]
    var sawToast = false
}
