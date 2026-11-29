import CloveCore
import CloveImaging
import CoreGraphics
import ImageIO
import SwiftUI
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import Clove

@MainActor
@Suite struct PhotoRotationTests {
    @Test func singlePhotoRotationUpdatesEffectiveOrientationAndPixelsWithoutAutoAdvance()
        async throws
    {
        let library = ControlledPhotoLibrary(rejected: [], stems: ["a", "b", "c"])
        let a = library.identity("a")
        let b = library.identity("b")
        library.photos[0].exifOrientation = .right

        let model = BrowsingModel(library: library)
        model.openFolder()
        library.reportScanFinished()
        try await waitUntil { !model.isFolderOpening && model.photos.count == 3 }

        #expect(model.exifOrientation(for: a) == .right)
        #expect(model.effectiveOrientation(for: a) == .right)
        #expect(model.orientationDelta(for: a) == .up)
        #expect(model.exifOrientation(for: b) == .up)
        #expect(model.effectiveOrientation(for: b) == .up)
        #expect(model.sidebarCounts.unmarked == 3)

        // Open Detail with all auto-advance triggers active and rotate CW / CCW.
        model.openPhoto(a)
        #expect(model.state.currentPhoto == a)

        model.rotatePhoto(a, direction: .clockwise)
        #expect(model.effectiveOrientation(for: a) == .down)
        #expect(model.orientationDelta(for: a) == .right)
        #expect(model.state.currentPhoto == a)
        #expect(model.sidebarCounts.unmarked == 3)
        #expect(model.canUndoMark)

        let sourceBitmap = try makeQuadrantImage(width: 300, height: 100)
        let rotatedBitmap = model.displayOrientation(for: a).orientedImage(sourceBitmap)
        #expect(rotatedBitmap.width == 100)
        #expect(rotatedBitmap.height == 300)
        #expect(
            model.displayOrientation(for: a).transformedSize(CGSize(width: 6000, height: 4000))
                == CGSize(width: 4000, height: 6000))
        // After 90 deg CW, the original top-left red quadrant lands in the top-right corner.
        let topRight = try pixelRGBA(in: rotatedBitmap, x: 90, y: 10)
        #expect(topRight.r > 200 && topRight.b < 40)

        // Applying through DetailMarkingView.apply never triggers auto-advance (`marked`).
        let rules = MarkingInputRules(
            settings: AppSettings(
                autoAdvance: AutoAdvance(
                    destination: .nextPhoto,
                    triggers: AutoAdvanceTriggers(rating: true, reject: true, colourLabel: true))))
        var autoAdvanceCallbacks = 0
        var rotateCallbacks = 0
        let aGridPhoto = try #require(model.placedPhoto(for: a))
        DetailMarkingView.apply(
            rules.result(for: .rotate(.counterClockwise), marks: model.shownMarks(for: a)),
            currentTimelineGroup: nil,
            expandedGroup: nil,
            photo: aGridPhoto,
            canMark: model.canMark,
            actions: DetailMarkingActions(
                apply: { _, _ in Issue.record("Rotate must not route through mark apply") },
                marked: { _, _, _ in autoAdvanceCallbacks += 1 },
                step: { _ in },
                markingSwipeBegan: {},
                rotate: { direction, target in
                    rotateCallbacks += 1
                    model.rotatePhoto(target.id, direction: direction)
                }),
            undo: { model.undoLastMark() })
        #expect(autoAdvanceCallbacks == 0)
        #expect(rotateCallbacks == 1)
        #expect(model.effectiveOrientation(for: a) == .right)
        #expect(model.sidebarCounts.unmarked == 3)

        // Undo restores `.unset` when there was no initial XMP orientation.
        model.undoLastMark()
        #expect(model.effectiveOrientation(for: a) == .down)
        model.rotatePhoto(a, direction: .clockwise)
        await model.drainActions()

        // Starting from `.unset`, rotate CW then Undo restores `.unset`.
        model.openPhoto(b)
        #expect(model.shownMarks(for: b).orientationState == .unset)
        model.rotatePhoto(b, direction: .clockwise)
        #expect(model.shownMarks(for: b).orientationState == .oriented(.right))
        model.undoLastMark()
        #expect(model.shownMarks(for: b).orientationState == .unset)
        #expect(model.effectiveOrientation(for: b) == .up)

        // External unknown XMP value is also preserved across rotate -> Undo.
        let libraryExt = ControlledPhotoLibrary(rejected: [], stems: ["ext"])
        let ext = libraryExt.identity("ext")
        libraryExt.photos[0].marks = PhotoMarks(orientationState: .external(9))
        let extModel = BrowsingModel(library: libraryExt)
        extModel.openFolder()
        libraryExt.reportScanFinished()
        try await waitUntil { !extModel.isFolderOpening && extModel.photos.count == 1 }
        extModel.openPhoto(ext)
        extModel.rotatePhoto(ext, direction: .clockwise)
        #expect(extModel.shownMarks(for: ext).orientationState == .oriented(.right))
        extModel.undoLastMark()
        #expect(extModel.shownMarks(for: ext).orientationState == .external(9))
    }

    @Test func focusRegionStateTransformsNormalizedCoordinatesAcrossOrientations() {
        var state = DetailFocusRegionState()
        let photo = PhotoIdentity(
            folderID: FolderIdentity(rawValue: "folder"), relativeFolderPath: "", stem: "focus")
        state.begin(for: photo)
        let afRegion = NormalizedRegion(x: 0.1, y: 0.2, width: 0.2, height: 0.1)
        let eyeRegion = NormalizedRegion(x: 0.6, y: 0.1, width: 0.1, height: 0.1)
        let analysis = RegionSharpnessAnalysis(
            autofocus: .regions([
                RegionSharpnessEvidence(
                    kind: .cameraAutofocus, groupIndex: nil, region: afRegion, score: nil,
                    unavailableBecause: nil)
            ]),
            faces: .regions([
                RegionSharpnessEvidence(
                    kind: .eye, groupIndex: 0, region: eyeRegion, score: nil,
                    unavailableBecause: nil)
            ]),
            acquisitionFailure: nil,
            timings: RegionSharpnessTimings())
        state.finish(analysis, for: photo)

        state.setOrientation(PhotoDisplayOrientation(base: .up, effective: .right))
        let rotated = state.regions(visible: true, inspectedRegionID: nil)
        #expect(rotated.count == 2)
        let expectedAF = afRegion.transformed(from: .up, to: .right)
        let actualAF = rotated.first { $0.kind == .autofocus }?.region
        #expect(actualAF == expectedAF)

        // Double-tap target lookup uses transformed center in rotated coordinates.
        let target = state.preferredDoubleTapRegion(
            at: UnitPoint(x: expectedAF.centerX, y: expectedAF.centerY),
            visible: true,
            inspectedRegionID: nil)
        #expect(target?.kind == .autofocus)
        #expect(target?.region == expectedAF)

        // Rotating back restores exact original box without cumulative rounding error.
        state.setOrientation(PhotoDisplayOrientation(base: .up, effective: .up))
        let restoredAF =
            state.regions(visible: true, inspectedRegionID: nil).first { $0.kind == .autofocus }?
            .region
        #expect(restoredAF == afRegion)
    }

    @Test func zoomedDetailResetsToFitAndRotatesDisplayedBitmapOnRotateAndUndo() async throws {
        guard
            let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first
        else { return }
        let library = ControlledPhotoLibrary(rejected: [], stems: ["p1", "p2"])
        let p1 = library.identity("p1")
        let model = BrowsingModel(library: library)
        model.openFolder()
        library.reportScanFinished()
        try await waitUntil { !model.isFolderOpening && model.photos.count == 2 }
        model.openPhoto(p1)

        let images = RotationTestDetailImages(
            bitmap: try makeQuadrantImage(width: 300, height: 200))
        let store = SettingsStore.sample
        store.markGestureGuideSeen()

        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let host = UIHostingController(
            rootView: NavigationStack {
                DetailScreen(browsing: model, images: images)
                    .environment(store)
            })
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        try await waitUntil {
            guard let zoomView = self.findSubview(ofType: DetailZoomContainerView.self, in: window)
            else { return false }
            return zoomView.displayedImage?.width == 300 && zoomView.displayedImage?.height == 200
                && !zoomView.bounds.isEmpty
        }
        let zoomView = try #require(findSubview(ofType: DetailZoomContainerView.self, in: window))

        // Zoom in first via double tap so `isZoomed` becomes true.
        zoomView.doubleTap(at: CGPoint(x: zoomView.bounds.midX, y: zoomView.bounds.midY))
        try await waitUntil { zoomView.isZoomed }

        // Rotating while zoomed swaps image dimensions and resets cleanly back to fit.
        model.rotatePhoto(p1, direction: .clockwise)
        try await waitUntil {
            zoomView.displayedImage?.width == 200 && zoomView.displayedImage?.height == 300
                && !zoomView.isZoomed
        }
        let cwImage = try #require(zoomView.displayedImage)
        let cwTopRight = try pixelRGBA(in: cwImage, x: 180, y: 20)
        #expect(cwTopRight.r > 200 && cwTopRight.b < 40)

        // Undo returns to original 300x200 landscape bitmap.
        model.undoLastMark()
        try await waitUntil {
            zoomView.displayedImage?.width == 300 && zoomView.displayedImage?.height == 200
        }
        let restoredImage = try #require(zoomView.displayedImage)
        let restoredTopLeft = try pixelRGBA(in: restoredImage, x: 20, y: 20)
        #expect(restoredTopLeft.r > 200 && restoredTopLeft.b < 40)
    }

    @Test func compareKeyHandlingRotatesActivePaneAndUndoesWithoutExitingCompare() async throws {
        let library = ControlledPhotoLibrary(rejected: [], stems: ["p1", "p2"])
        let p1 = library.identity("p1")
        let p2 = library.identity("p2")
        library.photos[0].exifOrientation = .right
        let model = BrowsingModel(library: library)
        model.openFolder()
        library.reportScanFinished()
        try await waitUntil { !model.isFolderOpening && model.photos.count == 2 }

        model.openPhoto(p1)
        let timeline = DetailTimeline(
            photos: model.photos, groups: model.groups, groupsEnabled: true)
        #expect(model.enterCompareFromDetail(timeline: timeline))
        var session = try #require(model.compareSession)
        #expect(session.activePhoto == p2)

        let settings = SettingsStore.sample.settings
        #expect(
            CompareView.handleMarkingKey(
                .rotate(.clockwise), browsing: model, session: session, settings: settings)
                == .handled)
        #expect(model.effectiveOrientation(for: p2) == .right)
        #expect(model.effectiveOrientation(for: p1) == .right)
        #expect(model.compareSession != nil)

        #expect(
            CompareView.handleMarkingKey(
                .undo, browsing: model, session: session, settings: settings)
                == .handled)
        #expect(model.effectiveOrientation(for: p2) == .up)
        #expect(model.shownMarks(for: p2).orientationState == .unset)

        // Switching to the reference pane also rotates and undoes cleanly without leaving Compare.
        model.selectCompareSide(.reference)
        session = try #require(model.compareSession)
        #expect(session.activePhoto == p1)
        #expect(
            CompareView.handleMarkingKey(
                .rotate(.clockwise), browsing: model, session: session, settings: settings)
                == .handled)
        #expect(model.effectiveOrientation(for: p1) == .down)
        #expect(
            CompareView.handleMarkingKey(
                .undo, browsing: model, session: session, settings: settings)
                == .handled)
        #expect(model.effectiveOrientation(for: p1) == .right)
        #expect(model.shownMarks(for: p1).orientationState == .unset)
        #expect(model.compareSession != nil)
    }

    @Test func batchRotateInGridSelectionHandlesMixedOrientationsAndSingleStepUndo() async throws {
        let library = ControlledPhotoLibrary(rejected: [], stems: ["a", "b", "c", "d"])
        let a = library.identity("a")
        let b = library.identity("b")
        let c = library.identity("c")
        let d = library.identity("d")
        library.photos[0].exifOrientation = .right
        library.photos[1].marks = PhotoMarks(orientation: .down)

        let model = BrowsingModel(library: library)
        model.openFolder()
        library.reportScanFinished()
        try await waitUntil { !model.isFolderOpening && model.photos.count == 4 }

        model.setSelection([a, b, c])
        model.rotateBatch(.clockwise)

        #expect(model.effectiveOrientation(for: a) == .down)
        #expect(model.effectiveOrientation(for: b) == .left)
        #expect(model.effectiveOrientation(for: c) == .right)
        #expect(model.effectiveOrientation(for: d) == .up)
        #expect(model.sidebarCounts.unmarked == 4)
        #expect(model.canUndoMark)

        // Single undo restores all three to their exact pre-batch orientation state.
        model.undoLastMark()
        #expect(model.shownMarks(for: a).orientationState == .unset)
        #expect(model.effectiveOrientation(for: a) == .right)
        #expect(model.shownMarks(for: b).orientationState == .oriented(.down))
        #expect(model.shownMarks(for: c).orientationState == .unset)
        #expect(!model.canUndoMark)

        // Read-only / moving states reject rotation.
        library.holdsMove = true
        let plan = try await model.planRejectMove(configuration: RejectMoveConfiguration())
        model.runRejectMove(plan) { _ in }
        try await waitUntil { !model.canMark }
        model.rotatePhoto(a, direction: .clockwise)
        model.rotateBatch(.clockwise)
        #expect(model.effectiveOrientation(for: a) == .right)
        #expect(model.effectiveOrientation(for: c) == .up)
    }

    @Test func folderReopenPersistsOrientationInRAWXMPAndStandaloneJPEGStore() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let photos = root.appendingPathComponent("photos")
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let arwURL = photos.appendingPathComponent("rawshot.ARW")
        let xmpURL = photos.appendingPathComponent("rawshot.xmp")
        let jpgURL = photos.appendingPathComponent("standalone.jpg")
        try Data("raw".utf8).write(to: arwURL)
        try makeJPEGData(width: 40, height: 24, exifOrientation: 6).write(to: jpgURL)

        let access = FolderAccess(
            store: RecentFolderStore(fileURL: root.appendingPathComponent("recents.json")))
        let writes = MarkWriteQueue(storeDirectory: root.appendingPathComponent("marks"))
        let groups = SimilarGroupsCache(directory: root.appendingPathComponent("groups"))

        func makeSession() -> FolderLibrarySession {
            let stores = FolderLibrarySession.Stores(
                access: access, writes: writes, groups: groups)
            return FolderLibrarySession(
                stores: Task { stores }, similarGroupsEnabled: { false })
        }

        let firstLibrary = makeSession()
        let firstModel = BrowsingModel(library: firstLibrary)
        await firstModel.openPickedFolder(photos)
        try await waitUntil { !firstModel.isFolderOpening && firstModel.photos.count == 2 }

        let arwID = try #require(firstModel.photos.first { $0.fileName == "rawshot.ARW" }?.id)
        let jpgID = try #require(firstModel.photos.first { $0.fileName == "standalone.jpg" }?.id)

        try await waitUntil { firstModel.exifOrientation(for: jpgID) == .right }
        #expect(firstModel.exifOrientation(for: arwID) == .up)
        #expect(firstModel.effectiveOrientation(for: jpgID) == .right)

        firstModel.rotatePhoto(arwID, direction: .clockwise)  // .up (1) -> .right (6)
        firstModel.rotatePhoto(jpgID, direction: .counterClockwise)  // .right (6) -> .up (1)
        await firstModel.drainActions()
        await firstLibrary.closeFolder()

        let xmpMarks = try XMPCodec().read(Data(contentsOf: xmpURL))
        #expect(xmpMarks.orientation == .oriented(.right))

        // Reopen with a fresh session backed by the same persisted XMP + CloveMarkStore directory.
        let secondLibrary = makeSession()
        let secondModel = BrowsingModel(library: secondLibrary)
        await secondModel.openPickedFolder(photos)
        try await waitUntil {
            !secondModel.isFolderOpening && secondModel.photos.count == 2
                && secondModel.exifOrientation(for: jpgID) == .right
        }
        #expect(secondModel.effectiveOrientation(for: arwID) == .right)
        #expect(secondModel.effectiveOrientation(for: jpgID) == .up)
        await secondLibrary.closeFolder()
    }

    @Test
    func displayOrientationIdentityPreservesPointerAndThumbnailOrientationsTransformDimensions()
        throws
    {
        let image = try makeQuadrantImage(width: 240, height: 120)
        let identity = PhotoDisplayOrientation.identity
        #expect(identity.orientedImage(image) === image)

        let rotated = PhotoDisplayOrientation(base: .right, effective: .down)
        let transformed = rotated.orientedImage(image)
        #expect(transformed.width == 120)
        #expect(transformed.height == 240)
        // Cache hits on repeated reads return the exact same CGImage instance.
        #expect(rotated.orientedImage(image) === transformed)
    }

    private func findSubview<T: UIView>(ofType type: T.Type, in view: UIView) -> T? {
        if let typed = view as? T { return typed }
        for child in view.subviews {
            if let found = findSubview(ofType: type, in: child) { return found }
        }
        return nil
    }

    private func waitUntil(
        timeout: Duration = .seconds(5),
        condition: () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !condition() {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for condition")
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func makeQuadrantImage(width: Int, height: Int) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Core Graphics origin is bottom-left, so y >= height/2 paints the visual top-left corner.
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: height / 2, width: width / 2, height: height / 2))
        return try #require(context.makeImage())
    }

    private func makeJPEGData(width: Int, height: Int, exifOrientation: Int) throws -> Data {
        let image = try makeQuadrantImage(width: width, height: height)
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(
                data, UTType.jpeg.identifier as CFString, 1, nil))
        let properties: [CFString: Any] = [
            kCGImagePropertyOrientation: exifOrientation
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func pixelRGBA(in image: CGImage, x: Int, y: Int) throws -> (
        r: UInt8, g: UInt8, b: UInt8, a: UInt8
    ) {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(
            CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(
            image,
            in: CGRect(
                x: -CGFloat(x),
                y: -CGFloat(image.height - 1 - y),
                width: CGFloat(image.width),
                height: CGFloat(image.height)))
        return (pixel[0], pixel[1], pixel[2], pixel[3])
    }
}

@MainActor
private final class RotationTestDetailImages: DetailImageSource {
    private let bitmap: CGImage

    init(bitmap: CGImage) {
        self.bitmap = bitmap
    }

    func prepare(_ window: DetailPhotoWindow) async {}

    func image(for photo: PhotoIdentity, request: DetailPixelRequest) async -> DetailImageOutcome {
        let source = DetailSource(
            url: URL(fileURLWithPath: "/clove.rotation-test/\(photo.stem).ARW"),
            revision: ThumbnailRevision(size: 0, modificationTime: .distantPast))
        let image = DetailImage(
            image: bitmap,
            source: source,
            quality: .preview,
            hasRAW: true,
            fullResolutionSize: CGSize(width: 6000, height: 4000))
        return .image(image)
    }

    func image(
        for photo: PhotoIdentity, request: DetailPixelRequest, consumer: UUID
    ) async -> DetailImageOutcome {
        await image(for: photo, request: request)
    }

    func setCompareRetention(active: Bool, keeping photo: PhotoIdentity?) async {}
    func releaseComparePhoto(_ photo: PhotoIdentity) async {}
    func prefetchPreviews(_ window: DetailPhotoWindow) async {}
    func prefetch(_ window: DetailPhotoWindow, renderAhead: Bool) async {}
    func leave(window: UUID) async {}
}
