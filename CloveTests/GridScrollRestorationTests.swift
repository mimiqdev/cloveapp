import CloveCore
import SwiftUI
import Testing
import UIKit

@testable import Clove

extension HostedPresentationTests {
    @Test func returningFromDetailKeepsTheSelectedPhotoVisible() async throws {
        try await withWindow { window in
            let photos = makeSyntheticPhotos(count: 120)
            let model = BrowsingModel(
                library: TestLibrary(photos: photos, groups: []),
                similarGroupsEnabled: false)
            model.openFolder()
            try await waitFor("folder did not open") { !model.isFolderOpening }

            window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            let host = UIHostingController(
                rootView: BrowseShell(browsing: model)
                    .environment(SettingsStore.sample)
                    .environment(\.cloveUserInterfaceIdiom, .phone)
                    .environment(\.usesVerticalBrowsingToolbar, false)
                    .environment(\.isDuoExpanded, false)
                    .environment(\.isDuoCover, false))
            host.traitOverrides.horizontalSizeClass = .compact
            host.traitOverrides.verticalSizeClass = .regular
            window.rootViewController = host
            window.makeKeyAndVisible()

            var initialCollection: UICollectionView?
            try await waitFor("iPhone Grid collection did not lay out") {
                initialCollection = self.findGridCollectionView(in: window)
                guard let grid = initialCollection else { return false }
                return grid.window != nil
                    && grid.bounds.height > 0
                    && grid.contentSize.height > 1500
                    && !grid.visibleCells.isEmpty
            }
            let grid = try #require(initialCollection)

            // Scroll into the folder so photo #36 is visible and photo #100 is off-screen.
            let targetIndex = 36
            let targetPath = IndexPath(item: targetIndex, section: 0)
            let offscreenIndex = 100
            let offscreenPath = IndexPath(item: offscreenIndex, section: 0)
            grid.scrollToItem(at: targetPath, at: .centeredVertically, animated: false)
            grid.layoutIfNeeded()

            try await waitFor { self.isItemVisible(at: targetPath, in: grid) }
            #expect(!isItemVisible(at: offscreenPath, in: grid))

            // Enter Detail on photo #36, navigate to off-screen photo #100, then return to Grid.
            model.openPhoto(photos[targetIndex].id)
            try await waitFor("DetailScreen did not mount on iPhone") {
                model.state.route == .detail
                    && self.findDetailZoomViews(in: window).count == 1
            }

            model.openPhoto(photos[offscreenIndex].id)
            try await waitFor("DetailScreen did not advance to photo #100") {
                model.state.currentPhoto == photos[offscreenIndex].id
            }

            // Return to Grid via Back: Grid must scroll the active off-screen photo into view.
            model.back()
            try await waitFor("Back did not return to Grid on iPhone") {
                model.state.route == .grid
                    && self.findGridCollectionView(in: window)?.window != nil
                    && self.findDetailZoomViews(in: window).isEmpty
            }

            try await waitFor("back brings the off-screen selected photo into view") {
                guard let restored = self.findGridCollectionView(in: window) else { return false }
                return self.isItemVisible(at: offscreenPath, in: restored)
            }
        }
    }

    @Test func wideDetailRestoresPhotoPreviewAfterNarrowing() async throws {
        let model = BrowsingModel(library: TestLibrary.sample())
        model.openFolder()
        let photo = try #require(model.photos.first?.id)
        model.openPhoto(photo)
        let host = UIHostingController(
            rootView: BrowseShell(browsing: model)
                .environment(SettingsStore.sample)
                .environment(\.cloveUserInterfaceIdiom, .pad))
        try await withWindow { window in
            window.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
            host.traitOverrides.horizontalSizeClass = .regular
            window.rootViewController = host
            window.makeKeyAndVisible()
            try await waitFor("wide photo preview shows its grid") {
                self.findGridCollectionView(in: window) != nil
            }
            host.traitOverrides.horizontalSizeClass = .compact
            try await waitFor("narrow focus view shows only the photo") {
                self.findGridCollectionView(in: window) == nil
                    && self.firstSubview(DetailZoomContainerView.self, in: window) != nil
            }
            host.traitOverrides.horizontalSizeClass = .regular
            try await waitFor("widening restores the photo preview grid") {
                self.findGridCollectionView(in: window) != nil
            }
            #expect(model.state.currentPhoto == photo)
        }
    }

    // MARK: - Helpers

    private func makeSyntheticPhotos(count: Int) -> [GridPhoto] {
        let folder = TestLibrary.sampleFolderKey
        let baseDate = Date(timeIntervalSince1970: 1_760_000_000)
        return (0..<count).map { index in
            let stem = String(format: "SCR%05d", index)
            let id = PhotoIdentity(
                folderID: folder, relativeFolderPath: "DCIM/100SCR", stem: stem)
            return GridPhoto(
                id: id,
                fileName: "\(stem).ARW",
                time: .known(
                    PhotoTime(
                        captureTime: baseDate.addingTimeInterval(Double(index) * 2),
                        hasUTCOffset: true)),
                marks: PhotoMarks())
        }
    }

    private func isItemVisible(at indexPath: IndexPath, in collectionView: UICollectionView) -> Bool
    {
        let insets = collectionView.adjustedContentInset
        let visibleHeight = collectionView.bounds.height - insets.top - insets.bottom
        guard visibleHeight > 0,
            let attributes = collectionView.layoutAttributesForItem(at: indexPath)
        else { return false }
        let visibleTop = collectionView.contentOffset.y + insets.top
        let visibleBottom =
            collectionView.contentOffset.y + collectionView.bounds.height - insets.bottom
        return attributes.frame.minY >= visibleTop - 0.5
            && attributes.frame.maxY <= visibleBottom + 0.5
    }

    private func findGridCollectionView(in view: UIView) -> UICollectionView? {
        if let collection = view as? UICollectionView,
            collection.delegate is GridCollectionView.Coordinator
        {
            return collection
        }
        for child in view.subviews {
            if let found = findGridCollectionView(in: child) { return found }
        }
        return nil
    }

    private func findDetailZoomViews(in view: UIView) -> [DetailZoomContainerView] {
        var matches: [DetailZoomContainerView] = []
        if let zoom = view as? DetailZoomContainerView { matches.append(zoom) }
        for child in view.subviews {
            matches.append(contentsOf: findDetailZoomViews(in: child))
        }
        return matches
    }
}
