import UIKit
import XCTest

/// The UI flow tests: longer paths through the real controls, backed by the in-memory library.
///
/// `mise run ui-flows` runs them; the smoke test is `CloveSmokeTests`.
final class CloveFlowTests: XCTestCase {
    /// Run on a throwaway iPad with CLOVE_SIM_DEVICE_TYPE; the default iPhone gate skips it.
    @MainActor
    func testIPadSidebarFiltersAndFullScreenDetail() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = launchSample()
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
        XCUIDevice.shared.orientation = .portrait
        openLibrary(app)
        let sidebar = element(app, "clove.sidebar")
        XCTAssertTrue(sidebar.exists)
        XCTAssertEqual(sidebar.frame.width, 280, accuracy: 2)
        XCTAssertTrue(element(app, "clove.sidebar.rejected").isHittable)
        XCTAssertTrue(element(app, "clove.nav.back").isHittable)
        XCTAssertTrue(app.staticTexts["Color Labels"].exists)
        XCTAssertTrue(app.staticTexts["Similar Groups"].exists)
        capture("ipad-sidebar-grid-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(element(app, "clove.sidebar.rejected").isHittable)
        XCTAssertFalse(element(app, "clove.grid.filter").exists)
        let title = element(app, "clove.grid.title")
        XCTAssertEqual(title.label, "All")
        XCTAssertEqual(element(app, "clove.grid.subtitle").label, "36 photos")
        XCTAssertGreaterThanOrEqual(title.frame.minX, sidebar.frame.maxX - 1)
        XCTAssertLessThan(
            title.frame.midX,
            sidebar.frame.maxX + (app.frame.width - sidebar.frame.maxX) * 0.35)
        let move = element(app, "clove.grid.moveRejects")
        XCTAssertTrue(move.exists)
        XCTAssertLessThan(abs(move.frame.midY - title.frame.midY), 40)
        if #available(iOS 27.1, *) {
            XCTAssertTrue(move.isHittable)
        } else {
            XCTAssertEqual(move.frame.width, 40, accuracy: 1)
        }
        XCTAssertFalse(app.staticTexts["Analyzed"].exists)
        for theme in ["light", "dark"] {
            element(app, "clove.grid.more").tap()
            app.buttons["Settings"].tap()
            XCTAssertFalse(sidebar.exists)
            XCTAssertTrue(element(app, "clove.settings.sidebarTitle").exists)
            chooseTheme(theme, app)
            capture("ipad-settings-back-\(theme)")
            let back = element(app, "clove.nav.back")
            XCTAssertEqual(back.label, "Done")
            back.tap()
            XCTAssertTrue(sidebar.exists)
            capture("ipad-sidebar-grid-\(theme)")
        }
        element(app, "clove.sidebar.rejected").tap()
        XCTAssertEqual(title.label, "Rejected")
        XCTAssertTrue(element(app, "clove.sidebar.rejected").isSelected)
        XCTAssertFalse(element(app, "clove.grid.photo.mmq02680").exists)
        let rejected = element(app, "clove.grid.photo.mmq02679")
        rejected.tap()
        let detail = element(app, "clove.detail")
        XCTAssertTrue(detail.exists)
        XCTAssertFalse(sidebar.exists)
        // The push that covers the grid animates; read the settled state instead of one
        // snapshot taken mid-transition (#203's observed-state pattern).
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), element(app, "clove.grid")))
        XCTAssertGreaterThan(detail.frame.width, app.frame.width * 0.95)
        // Wide iPad opens in Photo Preview (30% filtered grid beside photo, no filmstrip).
        let splitGrid = element(app, "clove.detail.photoGrid")
        let gridToggle = element(app, "clove.detail.gridToggle")
        XCTAssertTrue(splitGrid.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.detail.filmstrip").exists)
        XCTAssertTrue(gridToggle.exists)
        XCTAssertEqual(gridToggle.label, "Hide photo grid")
        XCTAssertEqual(gridToggle.value as? String, "Photo Preview")
        gridToggle.tap()
        XCTAssertTrue(element(app, "clove.detail.filmstrip").waitForExistence(timeout: 5))
        XCTAssertFalse(splitGrid.exists)
        XCTAssertEqual(gridToggle.label, "Show photo grid")
        XCTAssertEqual(gridToggle.value as? String, "Focus View")
        let back = element(app, "clove.nav.back")
        XCTAssertEqual(back.label, "Back")
        capture("ipad-detail-rejected-back")
        back.tap()
        XCTAssertTrue(sidebar.exists)
        XCTAssertEqual(title.label, "Rejected")
        XCTAssertTrue(element(app, "clove.sidebar.rejected").isSelected)
        element(app, "clove.sidebar.folder.DCIM/101CAM").tap()
        XCTAssertEqual(title.label, "DCIM/101CAM")
        XCTAssertFalse(rejected.exists)
        element(app, "clove.sidebar.label.red").tap()
        XCTAssertEqual(title.label, "Red")
        XCTAssertTrue(element(app, "clove.grid.photo.mmq02678").exists)
        element(app, "clove.sidebar.all").tap()
        XCTAssertEqual(title.label, "All")
        element(app, "clove.grid").collectionViews.firstMatch.swipeUp()
        let lastPhoto = element(app, "clove.grid.photo.mmq02713")
        XCTAssertTrue(lastPhoto.isHittable)
        let previousY = lastPhoto.frame.minY
        lastPhoto.tap()
        XCTAssertTrue(detail.exists)
        element(app, "clove.nav.back").tap()
        XCTAssertTrue(sidebar.exists)
        XCTAssertTrue(lastPhoto.isHittable)
        XCTAssertEqual(lastPhoto.frame.minY, previousY, accuracy: 3)
        element(app, "clove.nav.back").tap()
        XCTAssertTrue(element(app, "clove.entry").exists)
    }

    /// Shared bottom-right marking toolbar and tap-picker input replace the retired rail;
    /// screenshots use only the sample library.
    @MainActor
    func testIPadDetailMarkingToolbarPickersAndChrome() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = launchSample()
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        openLibrary(app)
        prepareIPadMarkingSettings(app)
        element(app, "clove.grid.photo.mmq02680").tap()
        let capsule = element(app, "clove.detail.capsule")
        let rating = element(app, "clove.detail.capsule.rating")
        let reject = element(app, "clove.detail.capsule.reject")
        let labelButton = element(app, "clove.detail.capsule.label")
        let starsPicker = element(app, "clove.detail.capsule.stars")
        let labelsPicker = element(app, "clove.detail.labels")
        let preview = element(app, "clove.detail.preview")
        let strip = element(app, "clove.detail.filmstrip")
        let splitGrid = element(app, "clove.detail.photoGrid")
        let gridToggle = element(app, "clove.detail.gridToggle")
        XCTAssertTrue(capsule.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.detail.undo").exists)
        XCTAssertFalse(element(app, "clove.duo.undo").exists)
        XCTAssertFalse(element(app, "clove.detail.rail").exists)
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        XCTAssertEqual(capsule.frame.width, 168, accuracy: 1)
        XCTAssertEqual(capsule.frame.height, 48, accuracy: 1)
        XCTAssertEqual(capsule.frame.maxX, app.frame.maxX - 24, accuracy: 2)
        XCTAssertLessThan(capsule.frame.maxY, app.frame.maxY)
        let photoPreviewCapsuleFrame = capsule.frame

        // iPad opens in Photo Preview (30% folder grid + 70% photo stage, no filmstrip).
        XCTAssertTrue(splitGrid.waitForExistence(timeout: 5))
        XCTAssertFalse(strip.exists)
        XCTAssertTrue(gridToggle.exists)
        XCTAssertEqual(gridToggle.label, "Hide photo grid")
        XCTAssertEqual(gridToggle.value as? String, "Photo Preview")
        XCTAssertEqual(splitGrid.frame.width / app.frame.width, 0.3, accuracy: 0.03)
        XCTAssertLessThanOrEqual(
            element(app, "clove.nav.back").frame.maxX, gridToggle.frame.minX + 1)
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02680.ARW")
        let photoPreviewStageFrame = preview.frame

        // Rating tap picker opens horizontally 12 pt above MarkingToolbar and 16 pt from trailing edge
        // without shifting the stage.
        rating.tap()
        XCTAssertTrue(starsPicker.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(starsPicker.frame.width, starsPicker.frame.height)
        XCTAssertEqual(starsPicker.frame.width, 288, accuracy: 2)
        XCTAssertEqual(starsPicker.frame.height, 52, accuracy: 2)
        XCTAssertEqual(starsPicker.frame.maxY, capsule.frame.minY - 12, accuracy: 2)
        XCTAssertEqual(starsPicker.frame.maxX, app.frame.maxX - 16, accuracy: 2)
        assertSameFrame(preview.frame, photoPreviewStageFrame, "picker moved iPad stage")
        element(app, "clove.detail.capsule.stars.3").tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), starsPicker))
        XCTAssertTrue(String(describing: capsule.value).contains("3 stars"))
        capture("ipad-detail-photo-preview-light")

        // Toggle to Focus View: same photo, marks, and stationary MarkingToolbar stay intact;
        // marking under All shows no transient Undo toast, and clearing in place restores Unmarked.
        gridToggle.tap()
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        XCTAssertFalse(splitGrid.exists)
        XCTAssertEqual(gridToggle.label, "Show photo grid")
        XCTAssertEqual(gridToggle.value as? String, "Focus View")
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02680.ARW")
        XCTAssertTrue(String(describing: capsule.value).contains("3 stars"))
        XCTAssertFalse(element(app, "clove.detail.undo").exists)
        XCTAssertFalse(element(app, "clove.duo.undo").exists)
        XCTAssertFalse(element(app, "clove.detail.undoToast").exists)
        assertSameFrame(
            capsule.frame, photoPreviewCapsuleFrame,
            "MarkingToolbar shifted between Photo Preview and Focus View")
        XCTAssertEqual(capsule.frame.minX - strip.frame.maxX, 24, accuracy: 2)
        rate(3, in: app)
        XCTAssertFalse(element(app, "clove.detail.undoToast").exists)
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Unmarked"), capsule))

        // Toggle back to Photo Preview, step to another photo, then return to Focus View to
        // verify presentation preference persists across photo navigation in Focus View.
        gridToggle.tap()
        XCTAssertTrue(splitGrid.waitForExistence(timeout: 5))
        XCTAssertFalse(strip.exists)
        gridToggle.tap()
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        element(app, "clove.detail.filmstrip.mmq02682").tap()
        XCTAssertTrue(waitForLabel("MMQ02682.ARW", element(app, "clove.detail.fileName")))
        XCTAssertTrue(strip.exists)
        XCTAssertFalse(splitGrid.exists)
        element(app, "clove.detail.filmstrip.mmq02680").tap()
        XCTAssertTrue(waitForLabel("MMQ02680.ARW", element(app, "clove.detail.fileName")))

        let infoButton = element(app, "clove.detail.info")
        XCTAssertTrue(infoButton.isHittable)
        XCTAssertGreaterThanOrEqual(infoButton.frame.width, 44)
        XCTAssertGreaterThanOrEqual(infoButton.frame.height, 44)
        XCTAssertTrue(element(app, "clove.detail.filter").isHittable)
        rate(3, in: app)
        XCTAssertTrue(String(describing: capsule.value).contains("3 stars"))
        rate(3, in: app)
        XCTAssertEqual(capsule.value as? String, "Unmarked")

        // Label picker opens horizontally 12 pt above MarkingToolbar and 16 pt from trailing edge.
        let focusStageFrameBeforePicker = preview.frame
        labelButton.tap()
        XCTAssertTrue(labelsPicker.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(labelsPicker.frame.width, labelsPicker.frame.height)
        XCTAssertEqual(labelsPicker.frame.width, 288, accuracy: 2)
        XCTAssertEqual(labelsPicker.frame.height, 52, accuracy: 2)
        XCTAssertEqual(labelsPicker.frame.maxY, capsule.frame.minY - 12, accuracy: 2)
        XCTAssertEqual(labelsPicker.frame.maxX, app.frame.maxX - 16, accuracy: 2)
        assertSameFrame(preview.frame, focusStageFrameBeforePicker, "label picker moved iPad stage")
        element(app, "clove.detail.labels.green").tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), labelsPicker))
        XCTAssertEqual(capsule.value as? String, "Green")
        labelButton.tap()
        XCTAssertTrue(labelsPicker.waitForExistence(timeout: 5))
        element(app, "clove.detail.labels.green").tap()
        XCTAssertEqual(capsule.value as? String, "Unmarked")
        labelButton.tap()
        XCTAssertTrue(labelsPicker.waitForExistence(timeout: 5))
        element(app, "clove.detail.labels.green").tap()
        rate(3, in: app)
        XCTAssertTrue(String(describing: capsule.value).contains("3 stars"))
        capture("ipad-detail-toolbar-light")

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(String(describing: capsule.value).contains("3 stars"))
        XCTAssertTrue(String(describing: capsule.value).contains("Green"))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02680.ARW")
        XCTAssertEqual(capsule.frame.width, 168, accuracy: 1)
        XCTAssertEqual(capsule.frame.height, 48, accuracy: 1)
        XCTAssertEqual(capsule.frame.maxX, app.frame.maxX - 24, accuracy: 2)

        XCUIDevice.shared.orientation = .landscapeLeft
        let stageFrame = preview.frame
        let capsuleFrame = capsule.frame
        let centre = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        centre.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), strip))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), capsule))
        XCTAssertGreaterThan(preview.frame.height, stageFrame.height)
        XCTAssertFalse(element(app, "clove.detail.filter").exists)
        centre.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), strip))
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), capsule))
        XCTAssertTrue(element(app, "clove.detail.filter").exists)
        assertSameFrame(preview.frame, stageFrame, "restoring chrome resized iPad stage")
        assertSameFrame(capsule.frame, capsuleFrame, "restoring chrome moved iPad MarkingToolbar")
        centre.doubleTap()
        XCTAssertEqual(element(app, "clove.detail.zoom").label, "2 / 32 · 100%")
        XCTAssertTrue(strip.exists)
        // Chrome is one visibility across fit and zoom (#302).
        XCTAssertTrue(element(app, "clove.detail.info").exists)
        XCTAssertTrue(capsule.exists)
        XCTAssertEqual(preview.frame, stageFrame)
        // Toggling to Photo Preview while zoomed preserves zoom at 100%, then back to Focus View.
        gridToggle.tap()
        XCTAssertTrue(splitGrid.waitForExistence(timeout: 5))
        XCTAssertFalse(strip.exists)
        XCTAssertEqual(element(app, "clove.detail.zoom").label, "2 / 32 · 100%")
        gridToggle.tap()
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        XCTAssertFalse(splitGrid.exists)
        XCTAssertEqual(element(app, "clove.detail.zoom").label, "2 / 32 · 100%")
        // Single-tapping while zoomed toggles the bottom control band without stepping or losing 100%.
        centre.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), strip))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), capsule))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02680.ARW")
        XCTAssertEqual(element(app, "clove.detail.zoom").label, "2 / 32 · 100%")
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.4)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), strip))
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), capsule))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02680.ARW")
        XCTAssertEqual(element(app, "clove.detail.zoom").label, "2 / 32 · 100%")
        // Swiping/dragging on the filmstrip while zoomed must not pan the photo or rate via swipe.
        let zoomedPosition = preview.value as? String
        let marksBeforeStrip = capsule.value as? String
        strip.swipeLeft()
        XCTAssertEqual(preview.value as? String, zoomedPosition)
        XCTAssertEqual(capsule.value as? String, marksBeforeStrip)
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02680.ARW")
        let stripVertical = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        stripVertical.press(
            forDuration: 0.05, thenDragTo: stripVertical.withOffset(CGVector(dx: 0, dy: -200)))
        XCTAssertEqual(capsule.value as? String, marksBeforeStrip)
        XCTAssertEqual(preview.value as? String, zoomedPosition)
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02680.ARW")
        // Double-tapping near an edge/corner returns to fit without stepping.
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.85)).doubleTap()
        // The fit that restores the chrome lands after the double tap returns (#203).
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), strip))
        let info = element(app, "clove.detail.info")
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), info))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02680.ARW")
        // Corner and edge single taps at fit toggle chrome and never step photos.
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.08)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), strip))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), capsule))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02680.ARW")
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.4)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), strip))
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), capsule))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02680.ARW")
        reject.tap()
        XCTAssertEqual(reject.label, "Rejected")
        XCTAssertTrue(element(app, "clove.detail.rejectGlyph").exists)
        XCTAssertTrue(String(describing: capsule.value).contains("Rejected"))
        XCTAssertLessThanOrEqual(
            element(app, "clove.detail.rejectGlyph").frame.maxX, preview.frame.maxX)
        capture("ipad-detail-toolbar-rejected")
        centre.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), strip))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), capsule))
        XCTAssertTrue(element(app, "clove.detail.rejectGlyph").exists)
        centre.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), strip))
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), capsule))
        reject.tap()
        XCTAssertEqual(reject.label, "Reject")
        XCTAssertFalse(element(app, "clove.detail.rejectGlyph").exists)
        let start = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -130)))
        XCTAssertTrue(String(describing: capsule.value).contains("stars"))
        element(app, "clove.nav.back").tap()
        element(app, "clove.grid.more").tap()
        app.buttons["Settings"].tap()
        chooseTheme("dark", app)
        element(app, "clove.nav.back").tap()
        element(app, "clove.grid.photo.mmq02680").tap()
        XCTAssertTrue(capsule.waitForExistence(timeout: 5))
        XCTAssertTrue(splitGrid.waitForExistence(timeout: 5))
        capture("ipad-detail-photo-preview-dark")
        gridToggle.tap()
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        capture("ipad-detail-toolbar-dark")
        element(app, "clove.nav.back").tap()
        element(app, "clove.grid.photo.mmq02683").tap()
        let inspectionPill = element(app, "clove.detail.inspectionPill")
        let focusToggle = element(app, "clove.detail.focusToggle")
        let compareButton = element(app, "clove.detail.compare")
        let overlapAF = element(app, "clove.detail.region.af.0")
        let separatedEye = element(app, "clove.detail.region.face.4-1")
        let focusIndicators = element(app, "clove.detail.focusIndicators")
        let faceIndicator = element(app, "clove.detail.focusIndicator.face")
        let missingAFIndicator = element(app, "clove.detail.focusIndicator.autofocus")
        XCTAssertTrue(inspectionPill.waitForExistence(timeout: 5))
        XCTAssertTrue(focusToggle.waitForExistence(timeout: 5))
        XCTAssertTrue(compareButton.exists)
        XCTAssertTrue(compareButton.isEnabled)
        XCTAssertEqual(app.buttons.matching(identifier: "clove.detail.compare").count, 1)
        XCTAssertEqual(inspectionPill.frame.width, 96, accuracy: 2)
        XCTAssertEqual(inspectionPill.frame.height, 44, accuracy: 2)
        XCTAssertEqual(focusToggle.value as? String, "On")
        XCTAssertTrue(overlapAF.waitForExistence(timeout: 5))
        XCTAssertTrue(separatedEye.exists)
        XCTAssertFalse(element(app, "clove.detail.region.face.1-0").exists)
        XCTAssertTrue(faceIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(faceIndicator.label, "Face detected")
        XCTAssertFalse(missingAFIndicator.exists)
        // Corner tap & double-tap on a focus-region photo never step photos and keep filmstrip at zoom.
        gridToggle.tap()
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(inspectionPill.frame.maxY, strip.frame.minY - 10)
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.08)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), strip))
        XCTAssertFalse(inspectionPill.exists)
        XCTAssertFalse(focusIndicators.exists)
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02683.ARW")
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.08)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), strip))
        XCTAssertTrue(inspectionPill.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(inspectionPill.frame.maxY, strip.frame.minY - 10)
        XCTAssertTrue(faceIndicator.waitForExistence(timeout: 5))
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.4)).doubleTap()
        XCTAssertTrue(element(app, "clove.detail.zoom").label.contains("100%"))
        XCTAssertTrue(strip.exists)
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02683.ARW")
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.4)).doubleTap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), info))
        XCTAssertEqual(app.buttons.matching(identifier: "clove.detail.focusToggle").count, 1)
        capture("ipad-detail-focus-on")
        focusToggle.tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Off"), focusToggle))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), overlapAF))
        XCTAssertFalse(separatedEye.exists)
        XCTAssertFalse(focusIndicators.exists)
        capture("ipad-detail-focus-off")
        gridToggle.tap()
        XCTAssertTrue(splitGrid.waitForExistence(timeout: 5))
        XCTAssertEqual(focusToggle.value as? String, "Off")
        XCTAssertFalse(overlapAF.exists)
        preview.swipeLeft()
        XCTAssertTrue(waitForLabel("MMQ02684.ARW", element(app, "clove.detail.fileName")))
        XCTAssertEqual(focusToggle.value as? String, "Off")
        XCTAssertFalse(overlapAF.exists)
        XCTAssertFalse(element(app, "clove.detail.region.face.0-0").exists)
        XCTAssertFalse(focusIndicators.exists)
        focusToggle.tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "On"), focusToggle))
        XCTAssertTrue(overlapAF.waitForExistence(timeout: 5))
        XCTAssertTrue(faceIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(faceIndicator.label, "Face detected")
        XCTAssertFalse(missingAFIndicator.exists)
        app.terminate()
        checkDisabledMarkingToolbar()
    }

    /// #305 on iPad: the pill sits inside the reserved bottom band in Photo Preview (top-aligned
    /// with the toolbar and clear of it) and floats 12 pt above the filmstrip band in Focus View,
    /// so the stage keeps its frame while availability and fit–zoom transitions change.
    @MainActor
    func testIPadFinishingPillNeverResizesTheStage() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = launchSample()
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        openLibrary(app)
        element(app, "clove.grid.group.burst-2678").tap()
        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        let inspectionPill = element(app, "clove.detail.inspectionPill")
        let pill = element(app, "clove.detail.rejectUnmarked")
        let capsule = element(app, "clove.detail.capsule")
        XCTAssertTrue(inspectionPill.waitForExistence(timeout: 5))
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        XCTAssertTrue(capsule.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.detail.filmstrip").exists)
        // Photo Preview places all three controls on one horizontal row inside the 84 pt bottom band.
        XCTAssertLessThanOrEqual(preview.frame.maxY, pill.frame.minY + 1)
        XCTAssertLessThanOrEqual(preview.frame.maxY, inspectionPill.frame.minY + 1)
        XCTAssertEqual(inspectionPill.frame.midY, capsule.frame.midY, accuracy: 1.5)
        XCTAssertEqual(pill.frame.midY, capsule.frame.midY, accuracy: 1.5)
        XCTAssertLessThanOrEqual(inspectionPill.frame.maxX, pill.frame.minX - 10)
        XCTAssertLessThanOrEqual(pill.frame.maxX, capsule.frame.minX - 10)
        XCTAssertTrue(pill.isHittable)

        // Focus View replaces the 30/70 split with the full stage and the 78 pt bottom band,
        // keeping the pill 12 pt above the filmstrip band without moving the stage (#305).
        element(app, "clove.detail.gridToggle").tap()
        let strip = element(app, "clove.detail.filmstrip")
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        let focusStage = preview.frame
        XCTAssertLessThanOrEqual(pill.frame.maxY, strip.frame.minY - 10)
        XCTAssertTrue(pill.isHittable)

        // 100% zoom and then finishing never resize this stage, and the pill stays above the strip.
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).doubleTap()
        XCTAssertTrue(
            wait(NSPredicate(format: "value BEGINSWITH %@", "Loaded, centred at"), preview))
        assertSameFrame(preview.frame, focusStage, "zoom resized the iPad stage")
        XCTAssertLessThanOrEqual(pill.frame.maxY, strip.frame.minY - 10)
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).doubleTap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        pill.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), pill))
        assertSameFrame(preview.frame, focusStage, "finishing resized the iPad stage")
    }

    @MainActor
    private func prepareIPadMarkingSettings(_ app: XCUIApplication) {
        element(app, "clove.grid.more").tap()
        app.buttons["Settings"].tap()
        chooseTheme("light", app)
        turnOffAutoAdvance(app)
        element(app, "clove.nav.back").tap()
    }

    /// Turns the settle that follows a mark off, on the open Settings screen, so a test reads the
    /// marks it set instead of a photo it navigated to.
    @MainActor
    private func turnOffAutoAdvance(_ app: XCUIApplication) {
        openSettingsCategory("clove.settings.category.culling", in: app)
        let destination = element(app, "clove.settings.autoAdvanceDestination")
        for _ in 0..<5 {
            if destination.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
        destination.tap()
        let stay = element(app, "clove.settings.autoAdvance.stay")
        XCTAssertTrue(stay.waitForExistence(timeout: 5))
        stay.tap()
        XCTAssertTrue(stay.isSelected)
    }

    @MainActor
    private func checkDisabledMarkingToolbar() {
        let disconnected = launchSample(["CLOVE_TEST_LIBRARY_LOCATION_LOSS": "location"])
        defer { disconnected.terminate() }
        openLibrary(disconnected)
        // Tap near the lower edge of the first-row tile, clear of the top location-loss banner.
        element(disconnected, "clove.grid.photo.mmq02680")
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
        let capsule = element(disconnected, "clove.detail.capsule")
        XCTAssertTrue(capsule.waitForExistence(timeout: 5))
        XCTAssertFalse(element(disconnected, "clove.detail.rail").exists)
        XCTAssertFalse(element(disconnected, "clove.detail.capsule.rating").isEnabled)
        XCTAssertFalse(element(disconnected, "clove.detail.capsule.reject").isEnabled)
        XCTAssertFalse(element(disconnected, "clove.detail.capsule.label").isEnabled)
        let marks = capsule.value as? String
        element(disconnected, "clove.detail.capsule.rating").tap()
        XCTAssertFalse(element(disconnected, "clove.detail.capsule.stars").exists)
        XCTAssertEqual(capsule.value as? String, marks)
    }

    /// #309: Photo Preview's split grid isolates the active group the same way Focus View's
    /// filmstrip does. Opening a stack shows only that group's visible members, choosing a member
    /// keeps Group Focus, folding returns to the folder on the group's Representative Photo, and
    /// opening the other group scopes the pane to it.
    @MainActor
    func testIPadPhotoPreviewGroupFocusIsolatesTheActiveGroup() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = launchSample(["CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked"])
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        openLibrary(app)
        element(app, "clove.grid.photo.mmq02680").tap()

        let splitGrid = element(app, "clove.detail.photoGrid")
        XCTAssertTrue(splitGrid.waitForExistence(timeout: 5))
        let gridCollection = splitGrid.collectionViews.firstMatch
        XCTAssertTrue(gridCollection.waitForExistence(timeout: 5))
        let fileName = element(app, "clove.detail.fileName")
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")

        // Timeline keeps the folder's own photos and its collapsed stacks.
        XCTAssertTrue(element(app, "clove.grid.photo.mmq02680").exists)
        XCTAssertTrue(element(app, "clove.grid.group.burst-2678").exists)
        let stack = element(app, "clove.grid.group.burst-2696")
        for _ in 0..<8 where !(stack.exists && stack.isHittable) {
            gridCollection.swipeUp()
        }
        XCTAssertTrue(stack.isHittable, "burst-2696 never scrolled into the split pane")
        stack.tap()

        // Group Focus draws only burst-2696's visible members, with its count header and fold.
        let count = element(app, "clove.grid.group.count.burst-2696")
        let fold = element(app, "clove.grid.group.fold")
        let first = element(app, "clove.grid.photo.mmq02696")
        let third = element(app, "clove.grid.photo.mmq02698")
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertEqual(count.label, "3 photos")
        XCTAssertTrue(fold.isHittable)
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(third.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.grid.photo.mmq02695").exists)
        XCTAssertFalse(element(app, "clove.grid.photo.mmq02699").exists)
        XCTAssertFalse(element(app, "clove.grid.group.burst-2678").exists)
        XCTAssertEqual(fileName.label, "MMQ02696.ARW")
        XCTAssertTrue(first.isSelected)
        XCTAssertFalse(third.isSelected)
        capture("ipad-photo-preview-group-focus")

        // Choosing another member changes the photo without leaving Group Focus.
        third.tap()
        XCTAssertTrue(waitForLabel("MMQ02698.ARW", fileName))
        XCTAssertTrue(wait(NSPredicate(format: "isSelected == true"), third))
        XCTAssertTrue(count.exists)
        XCTAssertFalse(element(app, "clove.grid.photo.mmq02699").exists)
        // A mark stays with the member and is readable in the split grid.
        rate(4, in: app)
        XCTAssertTrue(wait(NSPredicate(format: "label CONTAINS %@", "4 stars"), third))

        // Folding returns to the full folder Timeline on the Representative Photo (the rated
        // member) with the group's stack holding it.
        fold.tap()
        XCTAssertTrue(stack.waitForExistence(timeout: 5))
        XCTAssertTrue(waitForLabel("MMQ02698.ARW", fileName))
        XCTAssertTrue(stack.isSelected)
        XCTAssertFalse(element(app, "clove.grid.photo.mmq02696").exists)
        // The whole folder is back above and below the stack.
        let firstGroup = element(app, "clove.grid.group.burst-2678")
        for _ in 0..<8 where !(firstGroup.exists && firstGroup.isHittable) {
            gridCollection.swipeDown()
        }
        XCTAssertTrue(firstGroup.isHittable, "burst-2678 never scrolled into the split pane")
        XCTAssertTrue(element(app, "clove.grid.photo.mmq02680").exists)
        capture("ipad-photo-preview-group-folded")

        // Opening the other group scopes the pane to that group only.
        firstGroup.tap()
        XCTAssertTrue(
            element(app, "clove.grid.group.count.burst-2678").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "clove.grid.photo.mmq02678").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "clove.grid.photo.mmq02679").exists)
        XCTAssertTrue(element(app, "clove.grid.photo.mmq02681").exists)
        XCTAssertFalse(element(app, "clove.grid.photo.mmq02680").exists)
        XCTAssertFalse(element(app, "clove.grid.photo.mmq02696").exists)
        XCTAssertFalse(element(app, "clove.grid.group.burst-2696").exists)
        XCTAssertTrue(waitForLabel("MMQ02678.ARW", fileName))

        // Folding the second group also lands on its Representative Photo in Timeline.
        element(app, "clove.grid.group.fold").tap()
        XCTAssertTrue(
            element(app, "clove.grid.group.burst-2678").waitForExistence(timeout: 5))
        XCTAssertTrue(waitForLabel("MMQ02678.ARW", fileName))
        XCTAssertFalse(element(app, "clove.grid.photo.mmq02678").exists)
    }

    /// Hardware keys mark and navigate through the marking path the capsule uses (PRD P0-06).
    @MainActor
    func testDetailHardwareKeysMarkAndNavigate() {
        let app = launchSample()
        defer { app.terminate() }
        openLibrary(app)
        element(app, "clove.grid.more").tap()
        app.buttons["Settings"].tap()
        turnOffAutoAdvance(app)
        element(app, "clove.nav.back").tap()
        element(app, "clove.grid.photo.mmq02680").tap()
        let capsule = element(app, "clove.detail.capsule")
        let fileName = element(app, "clove.detail.fileName")
        XCTAssertEqual(capsule.value as? String, "Unmarked")
        app.typeKey("3", modifierFlags: [])
        XCTAssertEqual(capsule.value as? String, "3 stars")
        app.typeKey("x", modifierFlags: [])
        XCTAssertEqual(capsule.value as? String, "Rejected")
        app.typeKey(XCUIKeyboardKey.rightArrow.rawValue, modifierFlags: [])
        XCTAssertEqual(fileName.label, "MMQ02682.ARW")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")
        XCTAssertEqual(capsule.value as? String, "3 stars")
        element(app, "clove.detail.info").tap()
        element(app, "clove.detail.info.done").tap()
        app.typeKey("0", modifierFlags: [])
        XCTAssertEqual(capsule.value as? String, "Unmarked")
    }

    @MainActor
    func testDriveLossDropsTheRequestedMarkAndDisablesMarking() {
        let app = launchSample([
            "CLOVE_TEST_LIBRARY_DISCONNECT_ON_WRITE": "1",
            "CLOVE_TEST_LIBRARY_WRITE_DELAY_MS": "500",
        ])
        defer { app.terminate() }
        openLibrary(app)
        element(app, "clove.grid.photo.mmq02680").tap()
        let label = element(app, "clove.detail.capsule.label")
        label.tap()
        element(app, "clove.detail.labels.red").tap()
        XCTAssertTrue(waitForLabel("Not connected", element(app, "clove.detail.saveState")))
        XCTAssertTrue(element(app, "clove.detail.saveStatus.failure.action").exists)
        XCTAssertFalse(element(app, "clove.save.toast").exists)
        XCTAssertEqual(label.label, "Label")
        XCTAssertFalse(label.isEnabled)
        element(app, "clove.nav.back").tap()
        XCTAssertEqual(element(app, "clove.grid.saveState").label, "Not connected")
        XCTAssertTrue(app.staticTexts["The drive disconnected."].exists)
        XCTAssertTrue(element(app, "clove.grid.saveState.failure.action").exists)
        XCTAssertFalse(element(app, "clove.grid.photo.mmq02680").label.contains("Red"))
    }

    @MainActor
    func testDetailInfoLabelsZoomAndMarking() {
        let app = launchSample()
        defer { app.terminate() }
        openLibrary(app)
        element(app, "clove.grid.photo.mmq02680").tap()
        let info = element(app, "clove.detail.info")
        XCTAssertTrue(info.exists)
        let navigationPreview = element(app, "clove.detail.preview")
        let fileName = element(app, "clove.detail.fileName")
        let marksControl = element(app, "clove.detail.capsule")
        let strip = element(app, "clove.detail.filmstrip")
        let chromeTarget = marksControl
        XCTAssertEqual(navigationPreview.label, "MMQ02680.ARW")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), navigationPreview))
        XCTAssertFalse(
            String(describing: navigationPreview.value).localizedCaseInsensitiveContains("loading"))
        let previewFrame = navigationPreview.frame
        let fitMiddle = navigationPreview.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        fitMiddle.press(
            forDuration: 0.1, thenDragTo: fitMiddle.withOffset(CGVector(dx: -50, dy: 0)),
            withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")
        XCTAssertEqual(navigationPreview.frame, previewFrame)
        let navigationStart = ContinuousClock.now
        navigationPreview.swipeLeft()
        XCTAssertEqual(fileName.label, "MMQ02682.ARW")
        XCTAssertEqual(navigationPreview.frame, previewFrame)
        print(
            "Detail navigation swipe to next filename (informational, XCTest input included): \(navigationStart.duration(to: .now))"
        )
        navigationPreview.swipeRight()
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")
        XCTAssertEqual(navigationPreview.frame, previewFrame)
        info.tap()
        XCTAssertTrue(app.staticTexts["Sample camera · 0123"].exists)
        XCTAssertTrue(app.staticTexts["24–70 mm"].exists)
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", ":05.42")).firstMatch
                .exists)
        element(app, "clove.detail.info.done").tap()
        element(app, "clove.detail.capsule.label").tap()
        element(app, "clove.detail.labels.green").tap()
        XCTAssertFalse(element(app, "clove.detail.labels").exists)
        let preview = navigationPreview
        let zoom = element(app, "clove.detail.zoom")
        let centre = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        centre.doubleTap()
        XCTAssertEqual(zoom.label, "2 / 32 · 100%")
        // Chrome is one visibility across fit and zoom: the marking controls, Info and the
        // filmstrip all stay put until a single tap hides them (#302), with no permanent Undo.
        XCTAssertTrue(element(app, "clove.detail.capsule").exists)
        XCTAssertTrue(element(app, "clove.detail.info").exists)
        XCTAssertFalse(element(app, "clove.detail.undo").exists)
        XCTAssertFalse(element(app, "clove.detail.undoToast").exists)
        XCTAssertTrue(strip.exists)
        centre.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), strip))
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")
        centre.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), strip))
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")
        // Filmstrip interactions while zoomed do not pan the preview or trigger rating swipes.
        let zoomedPosition = preview.value as? String
        let marksBeforeStrip = marksControl.value as? String
        strip.swipeLeft()
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")
        XCTAssertEqual(preview.value as? String, zoomedPosition)
        let stripVertical = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        stripVertical.press(
            forDuration: 0.05, thenDragTo: stripVertical.withOffset(CGVector(dx: 0, dy: -200)))
        XCTAssertEqual(marksControl.value as? String, marksBeforeStrip)
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")
        XCTAssertEqual(preview.value as? String, zoomedPosition)
        // A horizontal drag while zoomed switches photos in the default mode, and a photo outside
        // the group opens at fit (#302).
        preview.swipeLeft()
        XCTAssertTrue(waitForLabel("MMQ02682.ARW", fileName))
        XCTAssertFalse(zoom.label.contains("100%"))
        preview.swipeRight()
        XCTAssertTrue(waitForLabel("MMQ02680.ARW", fileName))
        // The fit animation restores the chrome after the double tap returns, so this reads
        // the observed state instead of asserting one immediate snapshot.
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), info))
        XCTAssertTrue(strip.exists)
        XCTAssertEqual(marksControl.value as? String, "Green")
        // Single taps anywhere (centre or outer edges) toggle chrome after waiting for double-tap
        // and never navigate.
        centre.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), chromeTarget))
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.4)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), chromeTarget))
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.4)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), chromeTarget))
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.4)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), chromeTarget))
        rate(4, in: app)
        // A mark waits out the advance pause before the file name changes. On a loaded runner
        // one accessibility query can consume most of a short window while the app is already
        // correct (#203), so this boundary keeps the 10-second budget the browsing flow uses.
        XCTAssertTrue(waitForLabel("MMQ02682.ARW", fileName, timeout: 10))
        preview.swipeRight()
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")
        XCTAssertTrue(String(describing: marksControl.value).contains("4"))
        for (_, horizontalStart, nextPhoto) in [
            ("right", 0.8, "MMQ02682.ARW"),
            // Standalone Timeline swipe-mark moves to the next standalone Timeline slot.
            ("left-third", 0.2, "MMQ02683.ARW"),
        ] {
            let start = preview.coordinate(
                withNormalizedOffset: CGVector(dx: horizontalStart, dy: 0.5))
            let end = start.withOffset(CGVector(dx: 0, dy: -130))
            start.press(
                forDuration: 0.1, thenDragTo: end, withVelocity: .slow,
                thenHoldForDuration: 2)
            // The swipe's mark advances after the pause; the marking gesture leaves the runner
            // busiest, so give the post-auto-advance transition a 15-second budget (#535).
            XCTAssertTrue(waitForLabel(nextPhoto, fileName, timeout: 15))
            XCTAssertFalse(element(app, "clove.detail.swipeFeedback").exists)
        }
    }

    @MainActor
    func testContinuousMarkingSwipeClearsRejectsAndLowersStars() {
        let app = launchSample()
        defer { app.terminate() }
        openLibrary(app)
        element(app, "clove.grid.more").tap()
        app.buttons["Settings"].tap()
        turnOffAutoAdvance(app)
        element(app, "clove.nav.back").tap()
        element(app, "clove.grid.photo.mmq02680").tap()
        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        let capsule = element(app, "clove.detail.capsule")
        let start = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.45))

        // Unrated -> slow down past rejectTravel rejects immediately (no 120pt dead band),
        // then clears in place without a permanent Undo button or toast.
        start.press(
            forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 95)),
            withVelocity: XCUIGestureVelocity(rawValue: 100), thenHoldForDuration: 0)
        XCTAssertTrue((capsule.value as? String)?.contains("Rejected") == true)
        XCTAssertFalse(element(app, "clove.detail.undo").exists)
        XCTAssertFalse(element(app, "clove.detail.undoToast").exists)
        element(app, "clove.detail.capsule.reject").tap()
        XCTAssertFalse(element(app, "clove.detail.undoToast").exists)
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Unmarked"), capsule))

        // Unrated -> up reaches 5 stars across full upSpan, then clears in place.
        start.press(
            forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -150)),
            withVelocity: XCUIGestureVelocity(rawValue: 100), thenHoldForDuration: 0)
        XCTAssertTrue((capsule.value as? String)?.contains("5 stars") == true)
        XCTAssertFalse(element(app, "clove.detail.undoToast").exists)
        rate(5, in: app)
        XCTAssertFalse(element(app, "clove.detail.undoToast").exists)
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Unmarked"), capsule))

        // Unrated -> up raises stars symmetrically to 3 stars.
        start.press(
            forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -90)),
            withVelocity: XCUIGestureVelocity(rawValue: 100), thenHoldForDuration: 0)
        XCTAssertTrue((capsule.value as? String)?.contains("3 stars") == true)

        // From 3 stars, slow first downward step clears to Unmarked (independent of speed).
        start.press(
            forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 52)),
            withVelocity: XCUIGestureVelocity(rawValue: 100), thenHoldForDuration: 0)
        XCTAssertEqual(capsule.value as? String, "Unmarked")
        rate(3, in: app)
        XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "3 stars"), capsule))

        // From 3 stars, fast first downward step also clears to Unmarked.
        start.press(
            forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 52)),
            withVelocity: XCUIGestureVelocity(rawValue: 1200), thenHoldForDuration: 0)
        XCTAssertEqual(capsule.value as? String, "Unmarked")
        rate(3, in: app)
        XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "3 stars"), capsule))

        // From 3 stars, second downward step (>= clearTravel + rejectTravel) rejects regardless of speed.
        start.press(
            forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 135)),
            withVelocity: XCUIGestureVelocity(rawValue: 100), thenHoldForDuration: 0)
        XCTAssertTrue((capsule.value as? String)?.contains("Rejected") == true)
        XCTAssertFalse(element(app, "clove.detail.swipeFeedback").exists)
    }

    @MainActor
    func testRejectedDetailGlyphWithChromeShownAndHidden() throws {
        let app = launchSample()
        defer { app.terminate() }
        openLibrary(app)
        element(app, "clove.grid.photo.mmq02680").tap()
        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        let unmarkedCorner = try rejectGlyphPixels(in: preview)
        let glyph = element(app, "clove.detail.rejectGlyph")
        let reject = element(app, "clove.detail.capsule.reject")
        let fileName = element(app, "clove.detail.fileName")
        let capsule = element(app, "clove.detail.capsule")
        XCTAssertFalse(glyph.exists)
        reject.tap()
        XCTAssertTrue(waitForLabel("MMQ02682.ARW", fileName))
        preview.swipeRight()
        XCTAssertEqual(preview.label, "MMQ02680.ARW, Rejected")
        let rejectedCorner = try rejectGlyphPixels(in: preview)
        XCTAssertNotEqual(rejectedCorner, unmarkedCorner)
        XCTAssertTrue(glyph.exists)
        let glyphFrame = glyph.frame
        capture("detail-rejected-chrome-shown")
        let centre = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        centre.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), capsule))
        XCTAssertTrue(glyph.exists)
        XCTAssertEqual(glyph.frame, glyphFrame)
        XCTAssertEqual(try rejectGlyphPixels(in: preview), rejectedCorner)
        capture("detail-rejected-chrome-hidden")
        centre.doubleTap()
        XCTAssertEqual(element(app, "clove.detail.zoom").label, "2 / 32 · 100%")
        XCTAssertTrue(glyph.exists)
        XCTAssertEqual(glyph.frame, glyphFrame)
        XCTAssertEqual(try rejectGlyphPixels(in: preview), rejectedCorner)
        // A two-finger drag pans the zoomed image in the default mode without switching or
        // marking, and the glyph stays put with it.
        try swipeTwoFingersVertically(in: preview, deltaY: -120, app: app)
        XCTAssertTrue(glyph.exists)
        XCTAssertEqual(glyph.frame, glyphFrame)
        XCTAssertEqual(try rejectGlyphPixels(in: preview), rejectedCorner)
        centre.doubleTap()
        centre.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), capsule))
        reject.tap()
        // Clearing an existing mark keeps focus on the current photo rather than advancing.
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), glyph))
        XCTAssertEqual(preview.label, "MMQ02680.ARW")
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")
        XCTAssertEqual(try rejectGlyphPixels(in: preview), unmarkedCorner)
    }

    /// Sample the opaque centre of the 22 pt glyph, inset 8 pt in the stage.
    @MainActor
    private func rejectGlyphPixels(in preview: XCUIElement) throws -> Data {
        let screenshot = XCUIScreen.main.screenshot().image
        let frame = preview.frame
        let region = CGRect(
            x: frame.maxX - 25, y: frame.minY + 13, width: 12, height: 12
        )
        .applying(CGAffineTransform(scaleX: screenshot.scale, y: screenshot.scale))
        let pixels = try XCTUnwrap(screenshot.cgImage?.cropping(to: region))
        return try XCTUnwrap(UIImage(cgImage: pixels).pngData())
    }

    @MainActor
    func testCameraDisplayChoiceAndDetailZoom() {
        let app = launchSample()
        openLibrary(app)
        element(app, "clove.grid.more").tap()
        app.buttons["Settings"].tap()
        openSettingsCategory("clove.settings.category.photoDisplay", in: app)
        XCTAssertTrue(
            element(app, "clove.settings.section.photoDisplay").waitForExistence(timeout: 5))
        let cameraPreview = scrollToSettingsControl(
            "clove.settings.photoDisplayMode.cameraPreviewFirst", in: app)
        let raw = scrollToSettingsControl("clove.settings.photoDisplayMode.rawFirst", in: app)
        XCTAssertTrue(cameraPreview.exists && cameraPreview.isHittable)
        XCTAssertTrue(raw.exists)
        XCTAssertLessThan(cameraPreview.frame.minY, raw.frame.minY)
        cameraPreview.tap()
        XCTAssertTrue(cameraPreview.isSelected)
        XCTAssertFalse(raw.isSelected)
        element(app, "clove.nav.back").tap()
        element(app, "clove.grid.photo.mmq02680").tap()
        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).doubleTap()
        XCTAssertEqual(element(app, "clove.detail.zoom").label, "2 / 32 · 100%")
    }

    /// #305: the finishing pill is not part of the filmstrip's layout, so its availability and the
    /// fit–zoom transitions never resize the stage or move the fitted photo. It floats above the
    /// strip, where the rest of the chrome already is, and every control it shares that band with
    /// stays usable; finishing Undo restores the pill and its unmarked member in one step.
    @MainActor
    func testFinishingPillNeverResizesTheStage() {
        let app = launchSample()
        defer { app.terminate() }
        openLibrary(app)
        let group = element(app, "clove.grid.group.burst-2678")
        group.tap()
        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        let pill = element(app, "clove.detail.rejectUnmarked")
        XCTAssertTrue(pill.waitForExistence(timeout: 5), "no finishing pill")
        let strip = element(app, "clove.detail.filmstrip")
        let capsule = element(app, "clove.detail.capsule")
        let stage = preview.frame
        XCTAssertLessThanOrEqual(pill.frame.maxY, strip.frame.minY)
        XCTAssertLessThanOrEqual(strip.frame.maxY, capsule.frame.minY)
        XCTAssertTrue(pill.isHittable)
        XCTAssertTrue(strip.isHittable)
        XCTAssertTrue(capsule.isHittable)

        // 100% zoom keeps the stage and the pill's band, and the pill stays usable (#302, #305).
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).doubleTap()
        XCTAssertTrue(
            wait(NSPredicate(format: "value BEGINSWITH %@", "Loaded, centred at"), preview))
        assertSameFrame(preview.frame, stage, "zoom resized the stage")
        XCTAssertLessThanOrEqual(pill.frame.maxY, strip.frame.minY)
        XCTAssertTrue(pill.isHittable)

        // Fit again, then finish the group: the pill goes and the stage and strip stay put,
        // and a transient Detail Undo toast offers to undo the batch reject without a permanent Undo button.
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).doubleTap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        XCTAssertFalse(element(app, "clove.detail.undo").exists)
        let pillLabel = pill.label
        pill.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), pill))
        assertSameFrame(preview.frame, stage, "finishing resized the stage")
        XCTAssertTrue(strip.exists)
        let undoToast = element(app, "clove.detail.undoToast")
        XCTAssertTrue(undoToast.waitForExistence(timeout: 5))
        XCTAssertTrue(undoToast.staticTexts["Rejected 1 photo"].exists)
        XCTAssertLessThanOrEqual(undoToast.frame.maxY, strip.frame.minY)

        // Detail Undo toast restores the finished photo and its finishing pill in one step;
        // returning to Grid clears Detail Undo.
        element(app, "clove.detail.undoToast.action").tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), undoToast))
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        XCTAssertEqual(pill.label, pillLabel)
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02678.ARW")
        element(app, "clove.nav.back").tap()
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.detail.undo").exists)
    }

    /// #305: the failure toast sits in the stage's floating band above the filmstrip and below the
    /// capsule, never shows a spurious action, and restores the failed mark while keeping the pill
    /// usable in Group Focus.
    @MainActor
    func testFinishingPillAndSaveFailureToastStayUsable() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_FAIL_STEMS": "2678"])
        defer { app.terminate() }
        openLibrary(app)
        element(app, "clove.grid.group.burst-2678").tap()
        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        let stage = preview.frame
        // A keeper whose write saves makes the finishing action available; the failing member then
        // brings the toast while the pill is still offered.
        element(app, "clove.detail.filmstrip.mmq02679").tap()
        let label = element(app, "clove.detail.capsule.label")
        label.tap()
        element(app, "clove.detail.labels.green").tap()
        let pill = element(app, "clove.detail.rejectUnmarked")
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        element(app, "clove.detail.filmstrip.mmq02678").tap()
        XCTAssertEqual(label.label, "Label, Red")
        label.tap()
        element(app, "clove.detail.labels.green").tap()
        XCTAssertTrue(app.staticTexts["Couldn't save the mark."].waitForExistence(timeout: 5))
        let toast = element(app, "clove.save.toast")
        let filmstrip = element(app, "clove.detail.filmstrip")
        let capsule = element(app, "clove.detail.capsule")
        XCTAssertTrue(toast.exists)
        XCTAssertLessThan(toast.frame.midY, filmstrip.frame.minY)
        XCTAssertLessThan(toast.frame.maxY, capsule.frame.minY)
        XCTAssertTrue(waitForLabel("Label, Red", label))
        XCTAssertFalse(element(app, "clove.detail.saveState").exists)
        XCTAssertFalse(element(app, "clove.save.toast.action").exists)
        XCTAssertTrue(pill.exists, "the keeper keeps the finishing pill available")
        XCTAssertTrue(pill.isHittable)
        XCTAssertTrue(filmstrip.isHittable)
        assertSameFrame(preview.frame, stage, "the toast resized the stage")
    }

    @MainActor
    func testMoveRejectsConfirmsAndReportsFilesLeftInPlace() {
        let app = launchSample([
            "CLOVE_TEST_LIBRARY_MOVE_FAIL_STEM_SUFFIX": "5",
            "CLOVE_TEST_LIBRARY_KEEP_TOAST": "1",
        ])
        openLibrary(app)
        element(app, "clove.grid.moveRejects").tap()
        XCTAssertEqual(element(app, "clove.moves.confirmation").label, "Move 2 rejected photos")
        XCTAssertEqual(
            element(app, "clove.moves.body").label,
            "To _Rejected in this folder. Nothing is deleted.")
        XCTAssertEqual(element(app, "clove.moves.confirm").label, "Move")
        element(app, "clove.moves.confirm").tap()
        let details = element(app, "clove.moves.toast.action")
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertEqual(details.label, "Details")
        XCTAssertFalse(element(app, "clove.moves.toast.secondaryAction").exists)
        details.tap()
        XCTAssertTrue(element(app, "clove.moves.details.row.mmq02685").exists)
        element(app, "clove.moves.details.done").tap()
        XCTAssertFalse(element(app, "clove.grid.photo.mmq02679").exists)
        XCTAssertTrue(element(app, "clove.grid.photo.mmq02685").label.contains("Rejected"))
    }

    @MainActor
    func testDesignGalleryShowsSharedControls() {
        let app = launchSample(["CLOVE_DESIGN_GALLERY": "1"])
        XCTAssertTrue(element(app, "clove.design.gallery").exists)
        XCTAssertTrue(element(app, "clove.mark.toolbar").exists)
        XCTAssertTrue(element(app, "clove.mark.starBar").exists)
        let dark = element(app, "clove.design.gallery.mode.dark")
        dark.tap()
        XCTAssertTrue(dark.isSelected)
        let nord = element(app, "clove.design.gallery.family.nord")
        nord.tap()
        XCTAssertTrue(nord.isSelected)
    }

    @MainActor
    func testCaptureDetailGroupWhenRequested() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CLOVE_CAPTURE_DETAIL_GROUP"] == "1")
        for theme in ["light", "dark"] {
            let app = launchSample()
            openLibrary(app)
            applyComparisonTheme(theme, app)
            element(app, "clove.grid.group.burst-2678").tap()
            XCTAssertTrue(waitForLabel("MMQ02678.ARW", element(app, "clove.detail.fileName")))
            let pill = element(app, "clove.detail.rejectUnmarked")
            XCTAssertTrue(pill.exists)
            XCTAssertTrue(pill.isHittable)
            XCTAssertLessThanOrEqual(
                pill.frame.maxY, element(app, "clove.detail.capsule").frame.minY)
            capture("detail-expanded-pill-\(theme)")
            app.terminate()
        }
    }

    /// Explicit visual comparison only; the everyday flow run skips this matrix.
    @MainActor
    func testCaptureGroupAndMoveReferencesWhenRequested() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CLOVE_CAPTURE_GROUP_MOVES"] == "1")
        for theme in ["light", "dark", "nord"] {
            let app = launchSample([
                "CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked",
                "CLOVE_TEST_LIBRARY_KEEP_TOAST": "1",
            ])
            openLibrary(app)
            applyComparisonTheme(theme, app)
            element(app, "clove.grid.group.burst-2678").tap()
            rate(3, in: app)
            XCTAssertTrue(waitForLabel("MMQ02679.ARW", element(app, "clove.detail.fileName")))
            XCTAssertTrue(element(app, "clove.detail.rejectUnmarked").exists)
            capture("detail-expanded-group-\(theme)")
            element(app, "clove.detail.rejectUnmarked").tap()
            XCTAssertTrue(waitForLabel("MMQ02680.ARW", element(app, "clove.detail.fileName")))
            element(app, "clove.nav.back").tap()
            element(app, "clove.grid.moveRejects").tap()
            XCTAssertTrue(element(app, "clove.moves.confirmation").waitForExistence(timeout: 5))
            capture("move-confirm-\(theme)")
            element(app, "clove.moves.confirm").tap()
            XCTAssertTrue(element(app, "clove.moves.toast.action").waitForExistence(timeout: 5))
            capture("move-done-\(theme)")
            app.terminate()

            let partial = launchSample([
                "CLOVE_TEST_LIBRARY_MOVE_FAIL_STEM_SUFFIX": "5",
                "CLOVE_TEST_LIBRARY_KEEP_TOAST": "1",
            ])
            openLibrary(partial)
            applyComparisonTheme(theme, partial)
            element(partial, "clove.grid.moveRejects").tap()
            element(partial, "clove.moves.confirm").tap()
            XCTAssertTrue(partial.staticTexts["1 couldn't be moved"].waitForExistence(timeout: 5))
            capture("move-partial-\(theme)")
            element(partial, "clove.moves.toast.action").tap()
            XCTAssertTrue(
                element(partial, "clove.moves.details.sheet").exists)
            capture("move-details-\(theme)")
            partial.terminate()
        }
    }

    /// Opt-in visual evidence for the shared stack and badge in the three reference themes.
    @MainActor
    func testCaptureStackReferencesWhenRequested() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CLOVE_CAPTURE_STACKS"] == "1")
        for theme in ["light", "dark", "nord"] {
            let app = launchSample()
            openLibrary(app)
            applyComparisonTheme(theme, app)
            capture("stacks-collapsed-\(theme)")
            element(app, "clove.grid.photo.mmq02682").tap()
            XCTAssertTrue(element(app, "clove.detail.filmstrip").exists)
            capture("stacks-filmstrip-\(theme)")
            app.terminate()
        }
    }

    /// Opt-in visual evidence for the neutral group badge and the expanded filmstrip surface.
    ///
    /// The sample's first group is widened to two and to three digits for the run, so the
    /// captures show both counts on bright and dimmed photos, and the current group's surface in
    /// the filmstrip. Nothing is asserted about colour: the images are for a person to compare.
    /// The filter lives in the toolbar on iPhone and in the sidebar on iPad, so both are used.
    @MainActor
    func testCaptureGroupBadgeReferencesWhenRequested() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["CLOVE_CAPTURE_GROUP_BADGES"] == "1")
        for count in ["12", "123"] {
            for theme in ["light", "dark", "nord"] {
                let app = launchSample(["CLOVE_TEST_LIBRARY_GROUP_COUNT": count])
                openLibrary(app)
                applyComparisonTheme(theme, app)
                capture("group-badge-\(count)-grid-\(theme)")
                let toolbarFilter = element(app, "clove.grid.filter")
                if toolbarFilter.exists {
                    toolbarFilter.tap()
                    filterMenuItem(app, "Rejected").tap()
                } else {
                    element(app, "clove.sidebar.rejected").tap()
                }
                capture("group-badge-\(count)-grid-rejected-\(theme)")
                if toolbarFilter.exists {
                    toolbarFilter.tap()
                    filterMenuItem(app, "All").tap()
                } else {
                    element(app, "clove.sidebar.all").tap()
                }
                element(app, "clove.grid.photo.mmq02682").tap()
                XCTAssertTrue(element(app, "clove.detail.filmstrip").exists)
                capture("group-badge-\(count)-filmstrip-\(theme)")
                element(app, "clove.detail.filmstrip.group.burst-2678").tap()
                XCTAssertTrue(waitForLabel("MMQ02678.ARW", element(app, "clove.detail.fileName")))
                element(app, "clove.detail.filmstrip.group.burst-2678").tap()
                XCTAssertTrue(element(app, "clove.detail.filmstrip.expandedGroup").exists)
                capture("group-badge-\(count)-filmstrip-expanded-\(theme)")
                // Leave detail before terminating, so the next launch restores the grid.
                element(app, "clove.nav.back").tap()
                XCTAssertTrue(element(app, "clove.grid.more").waitForExistence(timeout: 5))
                app.terminate()
            }
        }
    }

    @MainActor
    private func applyComparisonTheme(_ theme: String, _ app: XCUIApplication) {
        element(app, "clove.grid.more").tap()
        app.buttons["Settings"].tap()
        chooseTheme(theme, app)
        element(app, "clove.nav.back").tap()
    }

    /// Opt-in visual evidence for the detail filmstrip's settled geometry: the strip dragged to
    /// the folder's last photo, so a person can compare where the content rests at its end
    /// before and after the single-reservation fix (#237). Runs on whatever device the runner
    /// picks; nothing is asserted, the captures are for comparison.
    @MainActor
    func testCaptureFilmstripEndReferencesWhenRequested() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CLOVE_CAPTURE_FILMSTRIP"] == "1")
        for theme in ["light", "dark"] {
            let app = launchSample()
            openLibrary(app)
            applyComparisonTheme(theme, app)
            element(app, "clove.grid.photo.mmq02680").tap()
            XCTAssertTrue(element(app, "clove.detail.filmstrip").waitForExistence(timeout: 5))
            capture("filmstrip-start-\(theme)")
            let strip = element(app, "clove.detail.filmstrip")
            let last = element(app, "clove.detail.filmstrip.mmq02713")
            for _ in 0..<14 where !restsAtTrailingEdge(last, of: strip) {
                dragStripForward(strip)
            }
            capture("filmstrip-end-\(theme)")
            element(app, "clove.nav.back").tap()
            app.terminate()
        }
    }

    /// Opt-in visual evidence for the shared marking family: every rating value, clear versus
    /// Reject, labeled-unrated, the ladder and label picker, and both Entry states, in Light,
    /// Dark and one alternate theme (#227).
    @MainActor
    func testCaptureMarkingControlsWhenRequested() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CLOVE_CAPTURE_MARKING"] == "1")
        for theme in ["light", "dark", "nord"] {
            let app = launchSample()
            defer { app.terminate() }
            openLibrary(app)
            applyComparisonTheme(theme, app)
            // Keep each rated photo on screen, so the captures show the value it carries.
            element(app, "clove.grid.more").tap()
            app.buttons["Settings"].tap()
            turnOffAutoAdvance(app)
            element(app, "clove.nav.back").tap()
            element(app, "clove.grid.photo.mmq02680").tap()
            let capsule = element(app, "clove.detail.capsule")
            capture("marking-unrated-\(theme)")
            for value in 1...5 {
                rate(value, in: app)
                XCTAssertTrue(
                    wait(NSPredicate(format: "value CONTAINS %@", "\(value) star"), capsule))
                capture("marking-\(value)star-\(theme)")
            }
            // Clear via tap-current, then label an unrated photo: label and rating stay
            // independent.
            rate(5, in: app)
            XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Unmarked"), capsule))
            capture("marking-cleared-\(theme)")
            element(app, "clove.detail.capsule.label").tap()
            XCTAssertTrue(element(app, "clove.detail.labels.blue").waitForExistence(timeout: 5))
            capture("marking-label-picker-\(theme)")
            element(app, "clove.detail.labels.blue").tap()
            XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "Blue"), capsule))
            capture("marking-labeled-unrated-\(theme)")
            // Reject replaces stars while keeping the active color label visible; the corner glyph shows.
            element(app, "clove.detail.capsule.reject").tap()
            XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "Rejected"), capsule))
            XCTAssertEqual(element(app, "clove.detail.capsule.label").label, "Label, Blue")
            XCTAssertTrue(element(app, "clove.detail.rejectGlyph").exists)
            capture("marking-rejected-\(theme)")
            // The ladder itself, opened from the rating action.
            element(app, "clove.detail.capsule.rating").tap()
            XCTAssertTrue(
                element(app, "clove.detail.capsule.stars").waitForExistence(timeout: 5))
            capture("marking-ladder-\(theme)")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.3)).tap()
            // Mixed batch state in select mode.
            element(app, "clove.nav.back").tap()
            let rated = element(app, "clove.grid.group.burst-2678")
            rated.press(forDuration: 0.6)
            element(app, "clove.grid.photo.mmq02680").tap()
            capture("marking-mixed-batch-\(theme)")
            element(app, "clove.grid.batch.rating").tap()
            XCTAssertTrue(
                element(app, "clove.grid.batch.stars.3").waitForExistence(timeout: 5))
            capture("marking-batch-ladder-\(theme)")
            element(app, "clove.grid.batch.done").tap()
            // Entry's two states: resume with a legible Reconnect is covered by the sample's
            // reconnect variant; the plain resume and Open folder button show here.
            element(app, "clove.nav.back").tap()
            capture("marking-entry-resume-\(theme)")
        }
        // The disconnected-row Reconnect chip stays legible on its neutral capsule; the
        // sample's third recent is a missing drive. The first-launch state has no sample
        // lever, so its Open folder button is covered by the design gallery and flows.
        let entry = launchSample()
        XCTAssertTrue(
            element(entry, "clove.entry.reconnect").waitForExistence(timeout: 5))
        capture("marking-entry-reconnect")
        entry.terminate()
    }

    /// Explicit screenshot run only. The normal flow run skips this comparison matrix.
    @MainActor
    func testCaptureDesignReferencesWhenRequested() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CLOVE_CAPTURE_DESIGN"] == "1")
        if XCUIScreen.main.screenshot().image.size.width > 700 {
            let app = launchSample(["CLOVE_DESIGN_GALLERY": "1"])
            XCTAssertTrue(element(app, "clove.design.gallery").exists)
            capture("gallery-ipad-centred")
            app.swipeUp()
            capture("gallery-ipad-lower")
            return
        }
        let themes =
            ProcessInfo.processInfo.environment["CLOVE_CAPTURE_THEMES"]?
            .split(separator: ",").map(String.init) ?? ["light", "dark", "nord"]
        for theme in themes {
            let app = launchSample()
            openLibrary(app)
            element(app, "clove.grid.more").tap()
            app.buttons["Settings"].tap()
            chooseTheme(theme, app)
            element(app, "clove.nav.back").tap()
            capture("grid-\(theme)")
            element(app, "clove.grid.filter").tap()
            filterMenuItem(app, "Unmarked").tap()
            element(app, "clove.grid.filter").tap()
            XCTAssertTrue(filterMenuItem(app, "All").exists)
            capture("grid-filter-\(theme)")
            filterMenuItem(app, "All").tap()
            element(app, "clove.grid.more").tap()
            XCTAssertTrue(app.buttons["Settings"].exists)
            capture("grid-more-\(theme)")
            // The native menu overlaps the title. A tap to its left dismisses it.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.6)).tap()
            let photo = element(app, "clove.grid.photo.mmq02680")
            photo.press(forDuration: 0.6)
            XCTAssertTrue(element(app, "clove.grid.batch.done").exists)
            capture("grid-select-\(theme)")
            element(app, "clove.grid.batch.done").tap()
            photo.tap()
            XCTAssertTrue(element(app, "clove.detail.capsule").exists)
            capture("detail-\(theme)")
            element(app, "clove.detail.capsule.label").tap()
            XCTAssertTrue(element(app, "clove.detail.labels.green").exists)
            capture("detail-labels-\(theme)")
            element(app, "clove.detail.labels.green").tap()
            element(app, "clove.detail.info").tap()
            XCTAssertTrue(app.staticTexts["Sample camera · 0123"].exists)
            capture("detail-info-\(theme)")
            element(app, "clove.detail.info.done").tap()
            let preview = element(app, "clove.detail.preview")
            preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).doubleTap()
            XCTAssertTrue(element(app, "clove.detail.capsule").exists)
            capture("detail-zoom-\(theme)")
            preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).doubleTap()
            element(app, "clove.detail.capsule.reject").tap()
            XCTAssertTrue(waitForLabel("MMQ02682.ARW", element(app, "clove.detail.fileName")))
            preview.swipeRight()
            XCTAssertTrue(waitForLabel("MMQ02680.ARW", element(app, "clove.detail.fileName")))
            capture("detail-rejected-\(theme)")
            element(app, "clove.nav.back").tap()
            app.swipeUp()
            XCTAssertTrue(element(app, "clove.grid.photo.mmq02700").exists)
            capture("grid-no-preview-\(theme)")
            app.terminate()
        }
        for stage in ["reading", "grouping"] {
            let app = launchSample(["CLOVE_TEST_LIBRARY_OPENING": stage])
            openLibrary(app)
            capture("grid-opening-\(stage)")
            XCTAssertFalse(element(app, "clove.grid.moveRejects").exists)
            element(app, "clove.grid.photo.mmq02680").tap()
            XCTAssertTrue(element(app, "clove.detail.capsule").exists)
            app.terminate()
        }
        let app = launchSample(["CLOVE_TEST_LIBRARY_LOCATION_LOSS": "drive"])
        openLibrary(app)
        capture("grid-disconnected")
    }

    @MainActor
    func testCaptureInformationAndEmptyOpeningWhenRequested() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CLOVE_CAPTURE_DESIGN"] == "1")
        let app = launchSample()
        openLibrary(app)
        element(app, "clove.grid.photo.mmq02680").tap()
        element(app, "clove.detail.info").tap()
        XCTAssertTrue(app.staticTexts["Sample camera · 0123"].exists)
        capture("detail-info-compact")
        element(app, "clove.detail.info.done").tap()
        element(app, "clove.nav.back").tap()
        element(app, "clove.grid.more").tap()
        app.buttons["Settings"].tap()
        openSettingsCategory("clove.settings.category.appearance", in: app)
        XCTAssertTrue(
            element(app, "clove.settings.appearance.family.default").exists)
        capture("theme-tiles")
        app.terminate()
        let opening = launchSample(["CLOVE_TEST_LIBRARY_OPENING": "empty"])
        openLibrary(opening)
        XCTAssertTrue(opening.collectionViews.firstMatch.exists)
        XCTAssertFalse(element(opening, "clove.grid.moveRejects").exists)
        capture("grid-opening-before-first-photo")
    }

    /// Explicit Settings capture run (`TEST_RUNNER_CLOVE_CAPTURE_SETTINGS=1`). Skipped in regular
    /// flow runs; captures every reorganized category, subpage, and reset confirmation in Light
    /// and Dark across both compact (iPhone) and wide split (iPad) layouts.
    @MainActor
    func testCaptureSettingsReferencesWhenRequested() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CLOVE_CAPTURE_SETTINGS"] == "1")
        let isWide = XCUIScreen.main.screenshot().image.size.width > 700
        let prefix = isWide ? "settings-ipad" : "settings-iphone"

        for theme in ["light", "dark"] {
            let app = launchSample()
            openSettings(in: app)
            chooseTheme(theme, app)

            if isWide {
                capture("\(prefix)-appearance-\(theme)")

                openSettingsCategory("clove.settings.category.culling", in: app)
                capture("\(prefix)-culling-\(theme)")

                scrollToSettingsControl("clove.settings.ratingScale", in: app).tap()
                XCTAssertTrue(
                    element(app, "clove.settings.rating.1").waitForExistence(timeout: 5))
                capture("\(prefix)-rating-scale-\(theme)")
                if app.navigationBars.buttons["Culling & marking"].exists {
                    app.navigationBars.buttons["Culling & marking"].tap()
                } else {
                    app.navigationBars.buttons["Settings"].tap()
                    openSettingsCategory("clove.settings.category.culling", in: app)
                }

                scrollToSettingsControl("clove.settings.autoAdvanceDestination", in: app).tap()
                XCTAssertTrue(
                    element(app, "clove.settings.autoAdvance.stay").waitForExistence(timeout: 5))
                capture("\(prefix)-after-marking-\(theme)")
                if app.navigationBars.buttons["Culling & marking"].exists {
                    app.navigationBars.buttons["Culling & marking"].tap()
                } else {
                    app.navigationBars.buttons["Settings"].tap()
                }

                openSettingsCategory("clove.settings.category.browsing", in: app)
                capture("\(prefix)-browsing-\(theme)")

                openSettingsCategory("clove.settings.category.photoDisplay", in: app)
                capture("\(prefix)-photo-display-\(theme)")

                openSettingsCategory("clove.settings.category.moveRejects", in: app)
                capture("\(prefix)-move-rejects-\(theme)")
            } else {
                capture("\(prefix)-appearance-\(theme)")

                app.navigationBars.buttons["Settings"].tap()
                XCTAssertTrue(
                    element(app, "clove.settings.category.appearance").waitForExistence(timeout: 5))
                capture("\(prefix)-home-\(theme)")

                openSettingsCategory("clove.settings.category.culling", in: app)
                capture("\(prefix)-culling-\(theme)")

                scrollToSettingsControl("clove.settings.ratingScale", in: app).tap()
                XCTAssertTrue(
                    element(app, "clove.settings.rating.1").waitForExistence(timeout: 5))
                capture("\(prefix)-rating-scale-\(theme)")
                app.navigationBars.buttons["Culling & marking"].tap()

                scrollToSettingsControl("clove.settings.autoAdvanceDestination", in: app).tap()
                XCTAssertTrue(
                    element(app, "clove.settings.autoAdvance.stay").waitForExistence(timeout: 5))
                capture("\(prefix)-after-marking-\(theme)")
                app.navigationBars.buttons["Culling & marking"].tap()
                app.navigationBars.buttons["Settings"].tap()

                openSettingsCategory("clove.settings.category.browsing", in: app)
                capture("\(prefix)-browsing-\(theme)")
                app.navigationBars.buttons["Settings"].tap()

                openSettingsCategory("clove.settings.category.photoDisplay", in: app)
                capture("\(prefix)-photo-display-\(theme)")
                app.navigationBars.buttons["Settings"].tap()

                openSettingsCategory("clove.settings.category.moveRejects", in: app)
                capture("\(prefix)-move-rejects-\(theme)")
                app.navigationBars.buttons["Settings"].tap()
            }

            let reset = element(app, "clove.settings.reset")
            for _ in 0..<4 where !reset.isHittable { app.swipeUp() }
            reset.tap()
            let alert = app.alerts["Reset settings to defaults?"]
            XCTAssertTrue(alert.waitForExistence(timeout: 5))
            capture("\(prefix)-reset-alert-\(theme)")
            alert.buttons["Reset"].tap()
            app.terminate()
        }
    }

    /// Runs on the Duo's actual inner display. The Open pose must be selected in
    /// Device Hub on an unlocked GUI session; no headless lever exists for it.
    @MainActor
    func testDuoGridPhotoPreviewDockMarkAndFocusView() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4")
        continueAfterFailure = false
        let app = launchSample()
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        openLibrary(app)
        try XCTSkipUnless(
            app.windows.firstMatch.horizontalSizeClass == .regular,
            "the Duo is not in the Open pose; select Open in Device Hub to test the inner display")
        prepareDuo(app)
        exerciseDuo(app)
    }

    @MainActor
    private func prepareDuo(_ app: XCUIApplication) {
        element(app, "clove.grid.more").tap()
        app.buttons["Settings"].tap()
        turnOffAutoAdvance(app)
        element(app, "clove.nav.back").tap()
    }

    @MainActor
    private func exerciseDuo(_ app: XCUIApplication) {
        XCTAssertFalse(element(app, "clove.sidebar").exists)
        XCTAssertFalse(element(app, "clove.duo.rating").exists)
        XCTAssertFalse(element(app, "clove.duo.capsule").exists)
        capture("duo-grid")
        element(app, "clove.grid.photo.mmq02680").tap()
        let focusPane = element(app, "clove.duo.focus")
        XCTAssertTrue(focusPane.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.duo.photoPreview").exists)
        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        XCTAssertFalse(element(app, "clove.detail.rail").exists)
        XCTAssertFalse(element(app, "clove.detail.capsule").exists)
        let filmstrip = element(app, "clove.detail.filmstrip")
        XCTAssertTrue(filmstrip.waitForExistence(timeout: 5))
        let gridToggle = element(app, "clove.detail.gridToggle")
        XCTAssertTrue(gridToggle.exists)
        XCTAssertEqual(gridToggle.label, "Show photo grid")
        XCTAssertEqual(gridToggle.value as? String, "Focus View")
        let dockBack = element(app, "clove.nav.back")
        let dockFilter = element(app, "clove.detail.filter")
        let viewportInfo = element(app, "clove.detail.info")
        XCTAssertTrue(dockBack.exists && dockFilter.exists && viewportInfo.exists)
        XCTAssertFalse(element(app, "clove.grid.more").exists)
        XCTAssertFalse(element(app, "clove.grid.moveRejects").exists)
        XCTAssertFalse(element(app, "clove.duo.undo").exists)
        XCTAssertFalse(element(app, "clove.detail.undo").exists)
        XCTAssertLessThan(dockBack.frame.maxY, gridToggle.frame.minY)
        XCTAssertLessThan(gridToggle.frame.maxY, dockFilter.frame.minY)
        XCTAssertLessThan(viewportInfo.frame.maxX, preview.frame.midX)
        XCTAssertGreaterThanOrEqual(viewportInfo.frame.width, 44)
        XCTAssertGreaterThanOrEqual(viewportInfo.frame.height, 44)
        let inspectionPill = element(app, "clove.detail.inspectionPill")
        let focusToggles = app.buttons.matching(identifier: "clove.detail.focusToggle")
        XCTAssertEqual(focusToggles.count, 1)
        XCTAssertTrue(inspectionPill.waitForExistence(timeout: 5))
        let focusToggle = element(app, "clove.detail.focusToggle")
        let compareButton = element(app, "clove.detail.compare")
        XCTAssertTrue(focusToggle.isHittable)
        XCTAssertTrue(compareButton.isHittable)
        XCTAssertEqual(focusToggle.value as? String, "On")
        XCTAssertGreaterThanOrEqual(inspectionPill.frame.width, 94)
        XCTAssertGreaterThanOrEqual(inspectionPill.frame.height, 43)
        XCTAssertGreaterThanOrEqual(focusToggle.frame.width, 43)
        XCTAssertGreaterThanOrEqual(focusToggle.frame.height, 43)
        XCTAssertLessThanOrEqual(inspectionPill.frame.maxY, filmstrip.frame.minY - 10)
        let cornerFileName = element(app, "clove.detail.fileName")
        let cornerZoom = element(app, "clove.detail.zoom")
        XCTAssertTrue(cornerFileName.exists)
        XCTAssertTrue(cornerZoom.exists)
        XCTAssertGreaterThanOrEqual(cornerFileName.frame.minY, preview.frame.minY + 11)
        XCTAssertGreaterThanOrEqual(cornerFileName.frame.minX, preview.frame.minX + 15)
        XCTAssertGreaterThanOrEqual(cornerZoom.frame.minY, cornerFileName.frame.maxY - 1)
        // #200: the marking capsule reserves its own row beneath the fitted photo, and
        // the side toolbar carries no duplicate marking items.
        let capsule = element(app, "clove.duo.capsule")
        XCTAssertTrue(capsule.exists)
        XCTAssertEqual(capsule.frame.width, 168, accuracy: 1)
        XCTAssertEqual(capsule.frame.height, 48, accuracy: 1)
        XCTAssertGreaterThanOrEqual(capsule.frame.minY, preview.frame.maxY)
        XCTAssertEqual(capsule.frame.maxX, focusPane.frame.maxX - 16, accuracy: 1)
        XCTAssertGreaterThan(capsule.frame.midX, focusPane.frame.midX)
        XCTAssertLessThanOrEqual(filmstrip.frame.maxX, capsule.frame.minX + 1)
        XCTAssertFalse(element(app, "clove.duo.rating").exists)
        XCTAssertFalse(element(app, "clove.duo.reject").exists)
        XCTAssertFalse(element(app, "clove.duo.label").exists)
        // Toggle explicitly into Photo Preview (30/70 split).
        gridToggle.tap()
        let photoPreview = element(app, "clove.duo.photoPreview")
        XCTAssertTrue(photoPreview.waitForExistence(timeout: 5))
        XCTAssertFalse(focusPane.exists)
        XCTAssertFalse(filmstrip.exists)
        XCTAssertEqual(gridToggle.label, "Hide photo grid")
        XCTAssertEqual(gridToggle.value as? String, "Photo Preview")
        let grid = app.collectionViews.firstMatch
        XCTAssertEqual(
            grid.frame.width / (grid.frame.width + photoPreview.frame.width), 0.3, accuracy: 0.02)
        XCTAssertEqual(focusToggles.count, 1)
        XCTAssertGreaterThanOrEqual(inspectionPill.frame.minX, grid.frame.maxX - 1)
        XCTAssertEqual(inspectionPill.frame.midY, capsule.frame.midY, accuracy: 1.5)
        XCTAssertLessThan(inspectionPill.frame.maxX, capsule.frame.minX)
        XCTAssertGreaterThanOrEqual(cornerFileName.frame.minX, preview.frame.minX + 15)
        XCTAssertEqual(capsule.frame.maxX, photoPreview.frame.maxX - 16, accuracy: 1)
        capture("duo-photo-preview")
        rate(3, toolbar: "clove.duo.capsule", in: app)
        XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "3 stars"), capsule))
        rate(5, toolbar: "clove.duo.capsule", in: app)
        XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "5 stars"), capsule))
        XCTAssertFalse(element(app, "clove.duo.undo").exists)
        XCTAssertFalse(element(app, "clove.detail.undoToast").exists)
        // Tapping the current rating clears it in place; rating again restores it.
        rate(5, toolbar: "clove.duo.capsule", in: app)
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Unmarked"), capsule))
        rate(3, toolbar: "clove.duo.capsule", in: app)
        XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "3 stars"), capsule))
        capture("duo-capsule")
        element(app, "clove.duo.capsule.label").tap()
        XCTAssertTrue(element(app, "clove.duo.labels.green").waitForExistence(timeout: 5))
        capture("duo-labels")
        element(app, "clove.duo.labels.green").tap()
        XCTAssertTrue(
            wait(
                NSPredicate(format: "label CONTAINS[c] %@", "green"),
                element(app, "clove.duo.capsule.label")))
        // Off survives Photo Preview <-> Focus View and Focus View keeps a single bottom-left toggle.
        focusToggle.tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Off"), focusToggle))
        // Native toggle switches Photo Preview <-> Focus View cleanly; then return to Photo Preview
        // to verify the divider drag still transitions as well.
        gridToggle.tap()
        XCTAssertTrue(filmstrip.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.duo.photoPreview").exists)
        XCTAssertEqual(gridToggle.label, "Show photo grid")
        XCTAssertEqual(gridToggle.value as? String, "Focus View")
        XCTAssertEqual(focusToggles.count, 1)
        XCTAssertEqual(focusToggle.value as? String, "Off")
        XCTAssertLessThanOrEqual(inspectionPill.frame.maxY, filmstrip.frame.minY - 10)
        XCTAssertGreaterThanOrEqual(
            element(app, "clove.detail.fileName").frame.minY, preview.frame.minY + 11)
        XCTAssertTrue(element(app, "clove.detail.zoom").exists)
        focusToggle.tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "On"), focusToggle))
        gridToggle.tap()
        XCTAssertTrue(photoPreview.waitForExistence(timeout: 5))
        XCTAssertFalse(filmstrip.exists)
        let divider = element(app, "clove.duo.divider")
        let start = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.1,
            thenDragTo: grid.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)))
        XCTAssertTrue(filmstrip.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.duo.photoPreview").exists)
        XCTAssertTrue(element(app, "clove.detail.fileName").exists)
        XCTAssertGreaterThanOrEqual(
            element(app, "clove.detail.fileName").frame.minY, preview.frame.minY + 11)
        XCTAssertEqual(focusToggles.count, 1)
        XCTAssertLessThanOrEqual(inspectionPill.frame.maxY, filmstrip.frame.minY - 10)
        // In Focus View, the capsule stays beneath the photo and beside the narrowed filmstrip.
        XCTAssertGreaterThanOrEqual(capsule.frame.minY, preview.frame.maxY)
        XCTAssertGreaterThan(capsule.frame.midX, element(app, "clove.duo.focus").frame.midX)
        // View frames alone cannot see the interior dead space a content-side reservation leaves
        // (#237), so the content check below inspects where the strip's content actually rests.
        XCTAssertLessThanOrEqual(filmstrip.frame.maxX, capsule.frame.minX + 1)
        capture("duo-focus")
        // The strip's content fills its viewport up to the toolbar: dragged to the folder's last
        // photo, its last thumbnail rests beside the toolbar rather than behind a second,
        // content-padded reservation. The drags advance one viewport at a time, so the resting
        // end is the content's real end, not a jump's estimate (#237).
        let fileName = element(app, "clove.detail.fileName")
        let last = element(app, "clove.detail.filmstrip.mmq02713")
        for _ in 0..<14 where !restsAtTrailingEdge(last, of: filmstrip) {
            dragStripForward(filmstrip)
        }
        XCTAssertTrue(
            wait(NSPredicate { _, _ in self.restsAtTrailingEdge(last, of: filmstrip) }, last),
            "the last thumbnail stops short of the toolbar: the marking area is reserved twice")
        capture("duo-focus-strip-end")
        // Opening it moves the current photo far in one step; the strip must still land on it.
        last.tap()
        XCTAssertTrue(waitForLabel("MMQ02713.ARW", fileName))
        XCTAssertTrue(
            wait(NSPredicate(format: "isHittable == true"), last),
            "the strip went blank after the far jump")
        // Entering the group from its stack and leaving it again cover the other directions of
        // the same identity change beside the toolbar (#237).
        let stack = swipeStripUntilHittable(
            "clove.detail.filmstrip.group.burst-2678", in: app, forward: false)
        stack.tap()
        XCTAssertTrue(waitForLabel("MMQ02678.ARW", fileName))
        XCTAssertFalse(element(app, "clove.detail.filmstrip.expandedGroup").exists)
        stack.tap()
        XCTAssertTrue(
            element(app, "clove.detail.filmstrip.expandedGroup").waitForExistence(timeout: 5))
        element(app, "clove.detail.filmstrip.group.fold").tap()
        XCTAssertTrue(
            wait(
                NSPredicate(format: "exists == false"),
                element(app, "clove.detail.filmstrip.expandedGroup")))
        let exit = swipeStripUntilHittable(
            "clove.detail.filmstrip.mmq02680", in: app, forward: true)
        exit.tap()
        XCTAssertTrue(waitForLabel("MMQ02680.ARW", fileName))
        let current = element(app, "clove.detail.filmstrip.mmq02680")
        XCTAssertTrue(
            wait(NSPredicate(format: "isHittable == true"), current),
            "the strip went blank after leaving the group")
        // Toggle into Photo Preview, return to Grid via Back, and verify opening another photo
        // opens Focus View again by default.
        gridToggle.tap()
        XCTAssertTrue(photoPreview.waitForExistence(timeout: 5))
        element(app, "clove.nav.back").tap()
        XCTAssertTrue(element(app, "clove.grid.photo.mmq02680").waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.duo.capsule").exists)
        element(app, "clove.grid.photo.mmq02682").tap()
        XCTAssertTrue(focusPane.waitForExistence(timeout: 5))
        XCTAssertTrue(filmstrip.waitForExistence(timeout: 5))
        XCTAssertFalse(photoPreview.exists)
        XCTAssertEqual(gridToggle.label, "Show photo grid")
        XCTAssertEqual(gridToggle.value as? String, "Focus View")
        element(app, "clove.nav.back").tap()
        XCTAssertTrue(element(app, "clove.grid.photo.mmq02680").waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.duo.capsule").exists)
    }

    /// #309: a group opened in expanded Duo scopes the split grid to that group, matching the
    /// Focus View filmstrip. Choosing a member keeps Group Focus; folding keeps the photo, its
    /// marks and the route, and the stack reopens it; Back returns to the full folder grid.
    @MainActor
    func testDuoExpandedGroupFocusScopesTheSplitGrid() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4")
        continueAfterFailure = false
        let app = launchSample(["CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked"])
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        openLibrary(app)
        try XCTSkipUnless(
            app.windows.firstMatch.horizontalSizeClass == .regular,
            "Select Open in Device Hub to test the Duo inner display")
        prepareDuo(app)
        element(app, "clove.grid.group.burst-2696").tap()
        let focusPane = element(app, "clove.duo.focus")
        XCTAssertTrue(focusPane.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.duo.photoPreview").exists)
        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02696.ARW")
        XCTAssertTrue(element(app, "clove.detail.filmstrip").waitForExistence(timeout: 5))
        XCTAssertTrue(
            element(app, "clove.detail.filmstrip.expandedGroup").waitForExistence(timeout: 5))
        let gridToggle = element(app, "clove.detail.gridToggle")
        XCTAssertEqual(gridToggle.label, "Show photo grid")
        XCTAssertEqual(gridToggle.value as? String, "Focus View")
        // Toggle explicitly into Photo Preview to verify the split grid scopes to the active group.
        gridToggle.tap()
        XCTAssertTrue(element(app, "clove.duo.photoPreview").waitForExistence(timeout: 5))
        XCTAssertFalse(focusPane.exists)
        XCTAssertEqual(gridToggle.label, "Hide photo grid")
        XCTAssertEqual(gridToggle.value as? String, "Photo Preview")
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", preview))
        // Group Focus draws only burst-2696's visible members: no neighbouring folder photos,
        // no other group and no collapsed stack of this group.
        let before = element(app, "clove.grid.photo.mmq02695")
        let after = element(app, "clove.grid.photo.mmq02699")
        XCTAssertFalse(before.exists, "A photo outside the group stayed in the split grid")
        XCTAssertFalse(after.exists, "A photo outside the group stayed in the split grid")
        XCTAssertFalse(element(app, "clove.grid.group.burst-2678").exists)
        XCTAssertFalse(element(app, "clove.grid.group.burst-2696").exists)
        let count = element(app, "clove.grid.group.count.burst-2696")
        XCTAssertTrue(count.exists, "The focused group has no header")
        XCTAssertEqual(count.label, "3 photos")
        let first = element(app, "clove.grid.photo.mmq02696")
        let third = element(app, "clove.grid.photo.mmq02698")
        XCTAssertTrue(first.isSelected)
        XCTAssertFalse(third.isSelected)
        capture("duo-group-focus-split-grid")
        // Folding changes the level only: the photo, its name and the route stay, and the full
        // folder comes back with the group's stack.
        element(app, "clove.grid.group.fold").tap()
        XCTAssertFalse(element(app, "clove.grid.group.count.burst-2696").exists)
        let stack = element(app, "clove.grid.group.burst-2696")
        XCTAssertTrue(stack.waitForExistence(timeout: 5), "Folding did not leave the group's stack")
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", preview))
        XCTAssertTrue(before.waitForExistence(timeout: 5))
        XCTAssertTrue(after.exists)
        XCTAssertTrue(element(app, "clove.grid.group.burst-2678").exists)
        capture("duo-group-focus-split-grid-folded")
        // The stack reopens the group without leaving the photo.
        stack.tap()
        XCTAssertTrue(
            element(app, "clove.grid.group.count.burst-2696").waitForExistence(timeout: 5))
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", preview))
        XCTAssertTrue(element(app, "clove.grid.photo.mmq02696").isSelected)
        XCTAssertFalse(before.exists)
        XCTAssertFalse(after.exists)
        // A member tap moves the preview, the filename and the marks, without leaving the group.
        third.tap()
        XCTAssertTrue(waitForLabel("MMQ02698.ARW", preview))
        XCTAssertTrue(third.isSelected)
        XCTAssertFalse(first.isSelected)
        XCTAssertTrue(count.exists)
        XCTAssertFalse(element(app, "clove.grid.photo.mmq02699").exists)
        let capsule = element(app, "clove.duo.capsule")
        rate(4, toolbar: "clove.duo.capsule", in: app)
        XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "4 stars"), capsule))
        XCTAssertTrue(third.label.contains("4 stars"))
        // Focus View keeps the same photo, the folder-order counter and the folder-order strip.
        let grid = app.collectionViews.firstMatch
        let divider = element(app, "clove.duo.divider")
        let start = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.1,
            thenDragTo: grid.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)))
        XCTAssertTrue(element(app, "clove.detail.filmstrip").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02698.ARW")
        XCTAssertTrue(
            element(app, "clove.detail.zoom").label.hasPrefix("Group · 3 / 3"),
            "The counter did not scope to the group: \(element(app, "clove.detail.zoom").label)")
        XCTAssertTrue(
            element(app, "clove.detail.filmstrip.expandedGroup").exists,
            "The Focus View strip did not keep the expanded group")
        XCTAssertTrue(element(app, "clove.detail.filmstrip.mmq02696").exists)
        XCTAssertTrue(element(app, "clove.detail.filmstrip.mmq02698").exists)
        XCTAssertFalse(element(app, "clove.detail.filmstrip.mmq02695").exists)
        XCTAssertFalse(element(app, "clove.detail.filmstrip.mmq02699").exists)
        capture("duo-group-focus")
        // Folding the strip returns to Timeline on the representative photo; tapping its stack again
        // re-enters Group Focus.
        element(app, "clove.detail.filmstrip.group.fold").tap()
        XCTAssertFalse(element(app, "clove.detail.filmstrip.expandedGroup").exists)
        let stripStack = element(app, "clove.detail.filmstrip.group.burst-2696")
        XCTAssertTrue(stripStack.waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "clove.detail.filmstrip.mmq02695").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02698.ARW")
        capture("duo-group-focus-folded")
        stripStack.tap()
        XCTAssertTrue(
            element(app, "clove.detail.filmstrip.expandedGroup").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02698.ARW")
        XCTAssertFalse(element(app, "clove.detail.filmstrip.mmq02695").exists)
        // Back returns to the full collapsed folder grid with its filter and browsing position.
        element(app, "clove.nav.back").tap()
        XCTAssertTrue(element(app, "clove.grid.more").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "clove.grid.title").label, "Coastal light")
        XCTAssertTrue(element(app, "clove.grid.group.burst-2696").exists)
        XCTAssertGreaterThanOrEqual(grid.frame.width, app.frame.width * 0.95)
        capture("duo-group-back-to-grid")
        // Opening a stack again after Back resets Detail to Focus View in Group Focus by default.
        element(app, "clove.grid.group.burst-2696").tap()
        XCTAssertTrue(focusPane.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.duo.photoPreview").exists)
        XCTAssertTrue(
            element(app, "clove.detail.filmstrip.expandedGroup").waitForExistence(timeout: 5))
        XCTAssertEqual(gridToggle.label, "Show photo grid")
        XCTAssertEqual(gridToggle.value as? String, "Focus View")
        element(app, "clove.nav.back").tap()
        XCTAssertTrue(element(app, "clove.grid.more").waitForExistence(timeout: 5))
    }

    /// Runs on the Duo's cover display. A Duo simulator boots in the Closed pose
    /// headlessly, so this flow runs with no Device Hub interaction.
    @MainActor
    func testDuoCoverToolbarMarkAndPickers() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = launchSample()
        defer { app.terminate() }
        openLibrary(app)
        try XCTSkipUnless(
            app.windows.firstMatch.horizontalSizeClass == .compact,
            "the Duo is not in the Closed pose; select Closed in Device Hub to test the cover")
        prepareDuo(app)
        XCTAssertFalse(element(app, "clove.duo.dock").exists)
        XCTAssertFalse(element(app, "clove.sidebar").exists)
        XCTAssertFalse(element(app, "clove.duo.undo").exists)
        XCTAssertFalse(element(app, "clove.detail.undo").exists)
        let coverBack = element(app, "clove.nav.back")
        let coverMore = element(app, "clove.grid.more")
        let coverFilter = element(app, "clove.grid.filter")
        let coverMoveRejects = element(app, "clove.grid.moveRejects")
        XCTAssertTrue(
            coverBack.exists && coverMore.exists && coverFilter.exists
                && coverMoveRejects.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(coverMore.frame.maxX, coverBack.frame.minX + 2)
        XCTAssertLessThan(coverMore.frame.maxY, coverBack.frame.minY)
        XCTAssertLessThan(coverBack.frame.maxY, coverMoveRejects.frame.minY)
        XCTAssertLessThan(coverMoveRejects.frame.maxY + 80, coverFilter.frame.minY)
        XCTAssertGreaterThan(coverFilter.frame.midY, app.frame.height * 0.65)
        capture("duo-cover")
        element(app, "clove.grid.photo.mmq02680").tap()
        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        XCTAssertFalse(element(app, "clove.duo.photoPreview").exists)
        let fileName = element(app, "clove.detail.fileName")
        let zoomLabel = element(app, "clove.detail.zoom")
        let cornerInfo = element(app, "clove.detail.info")
        let strip = element(app, "clove.detail.filmstrip")
        let capsule = element(app, "clove.duo.capsule")
        XCTAssertTrue(fileName.waitForExistence(timeout: 5))
        XCTAssertTrue(zoomLabel.exists)
        XCTAssertTrue(cornerInfo.exists)
        XCTAssertTrue(strip.exists)
        XCTAssertTrue(capsule.exists)

        // Cover Detail top-left pins compact dark-scrim DetailPhotoCornerOverlay inside viewport.
        XCTAssertGreaterThanOrEqual(cornerInfo.frame.width, 44)
        XCTAssertGreaterThanOrEqual(cornerInfo.frame.height, 44)
        XCTAssertGreaterThanOrEqual(fileName.frame.minY, preview.frame.minY + 11)
        XCTAssertGreaterThanOrEqual(fileName.frame.minX, preview.frame.minX + 15)
        XCTAssertGreaterThanOrEqual(zoomLabel.frame.minY, fileName.frame.maxY - 1)
        XCTAssertLessThan(cornerInfo.frame.maxX, preview.frame.midX)

        // Cover Detail right rail holds strictly 3 buttons (Back, Focus regions, Filter) and empty bottom.
        let detailBack = element(app, "clove.nav.back")
        let focusToggle = element(app, "clove.detail.focusToggle")
        let detailFilter = element(app, "clove.detail.filter")
        XCTAssertFalse(element(app, "clove.grid.filter").exists)
        XCTAssertTrue(detailBack.exists && focusToggle.exists && detailFilter.exists)
        XCTAssertEqual(app.buttons.matching(identifier: "clove.detail.focusToggle").count, 1)
        XCTAssertLessThan(detailBack.frame.maxY, focusToggle.frame.minY)
        XCTAssertLessThan(focusToggle.frame.maxY, detailFilter.frame.minY)
        XCTAssertFalse(element(app, "clove.grid.more").exists)
        XCTAssertFalse(element(app, "clove.grid.moveRejects").exists)
        XCTAssertFalse(element(app, "clove.detail.gridToggle").exists)
        XCTAssertFalse(element(app, "clove.detail.compare").exists)
        XCTAssertFalse(element(app, "clove.detail.inspectionPill").exists)
        XCTAssertFalse(element(app, "clove.detail.photoGrid").exists)
        XCTAssertFalse(element(app, "clove.detail.capsule").exists)
        XCTAssertFalse(element(app, "clove.detail.rail").exists)
        XCTAssertFalse(element(app, "clove.duo.rating").exists)
        XCTAssertFalse(element(app, "clove.duo.reject").exists)
        XCTAssertFalse(element(app, "clove.duo.label").exists)
        XCTAssertFalse(element(app, "clove.duo.undo").exists)
        XCTAssertFalse(element(app, "clove.detail.undo").exists)

        // Bottom stack places shared 168 × 48 MarkingToolbar centered below DetailFilmstrip.
        XCTAssertEqual(capsule.frame.width, 168, accuracy: 1)
        XCTAssertEqual(capsule.frame.height, 48, accuracy: 1)
        XCTAssertGreaterThanOrEqual(capsule.frame.minY, strip.frame.maxY + 7)
        XCTAssertEqual(capsule.frame.midX, preview.frame.midX, accuracy: 2)
        capture("duo-cover-detail")

        let rating = element(app, "clove.duo.capsule.rating")
        let stars = element(app, "clove.duo.capsule.stars")
        rating.tap()
        XCTAssertTrue(stars.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(stars.frame.width, stars.frame.height)
        XCTAssertTrue(element(app, "clove.duo.capsule.stars.clear").exists)
        element(app, "clove.duo.capsule.stars.3").tap()
        XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "3 stars"), capsule))
        XCTAssertFalse(element(app, "clove.duo.undo").exists)
        XCTAssertFalse(element(app, "clove.detail.undo").exists)
        XCTAssertFalse(element(app, "clove.detail.undoToast").exists)
        // Tapping current rating clears it in place; tapping again restores 3 stars.
        rate(3, toolbar: "clove.duo.capsule", in: app)
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Unmarked"), capsule))
        rate(3, toolbar: "clove.duo.capsule", in: app)
        XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "3 stars"), capsule))
        rating.tap()
        XCTAssertTrue(stars.waitForExistence(timeout: 5))
        capture("duo-cover-stars")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.3)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), stars))

        let labelButton = element(app, "clove.duo.capsule.label")
        labelButton.tap()
        let labels = element(app, "clove.duo.labels")
        XCTAssertTrue(element(app, "clove.duo.labels.green").waitForExistence(timeout: 5))
        XCTAssertGreaterThan(labels.frame.width, labels.frame.height)
        capture("duo-cover-labels")
        element(app, "clove.duo.labels.green").tap()
        XCTAssertTrue(
            wait(NSPredicate(format: "label CONTAINS[c] %@", "green"), labelButton))
        // Explicit Clear in RatingPicker clears stars while preserving the green label.
        rating.tap()
        XCTAssertTrue(stars.waitForExistence(timeout: 5))
        element(app, "clove.duo.capsule.stars.clear").tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Green"), capsule))
        XCTAssertTrue(labelButton.label.localizedCaseInsensitiveContains("green"))
        // Restoring 3 stars in place preserves the green label.
        rate(3, toolbar: "clove.duo.capsule", in: app)
        XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "3 stars"), capsule))
        XCTAssertTrue(labelButton.label.localizedCaseInsensitiveContains("green"))
        // Clearing the label via None keeps 3 stars, and picking Green restores the green label.
        labelButton.tap()
        XCTAssertTrue(element(app, "clove.duo.labels.none").waitForExistence(timeout: 5))
        element(app, "clove.duo.labels.none").tap()
        XCTAssertTrue(
            wait(NSPredicate(format: "NOT (label CONTAINS[c] %@)", "green"), labelButton))
        XCTAssertTrue(String(describing: capsule.value).contains("3 stars"))
        labelButton.tap()
        XCTAssertTrue(element(app, "clove.duo.labels.green").waitForExistence(timeout: 5))
        element(app, "clove.duo.labels.green").tap()
        XCTAssertTrue(
            wait(NSPredicate(format: "label CONTAINS[c] %@", "green"), labelButton))

        // Reject via MarkingToolbar + transient Undo toast on filter-hiding mark.
        let rejectButton = element(app, "clove.duo.capsule.reject")
        rejectButton.tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Green · Rejected"), capsule))
        XCTAssertTrue(
            wait(NSPredicate(format: "label CONTAINS[c] %@", "green"), labelButton))
        rejectButton.tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Green"), capsule))
        labelButton.tap()
        XCTAssertTrue(element(app, "clove.duo.labels.none").waitForExistence(timeout: 5))
        element(app, "clove.duo.labels.none").tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Unmarked"), capsule))

        detailFilter.tap()
        let unmarkedFilter = filterMenuItem(app, "Unmarked")
        XCTAssertTrue(unmarkedFilter.waitForExistence(timeout: 5))
        unmarkedFilter.tap()
        XCTAssertTrue(waitForLabel("MMQ02680.ARW", fileName))
        rejectButton.tap()
        let undoToast = element(app, "clove.detail.undoToast")
        XCTAssertTrue(undoToast.waitForExistence(timeout: 5))
        XCTAssertTrue(undoToast.staticTexts["Rejected · hidden by filter"].exists)
        XCTAssertLessThanOrEqual(undoToast.frame.maxY, strip.frame.minY)
        element(app, "clove.detail.undoToast.action").tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), undoToast))
        XCTAssertTrue(waitForLabel("MMQ02680.ARW", fileName))
        detailFilter.tap()
        let allFilter = filterMenuItem(app, "All")
        XCTAssertTrue(allFilter.waitForExistence(timeout: 5))
        allFilter.tap()

        element(app, "clove.nav.back").tap()
        XCTAssertTrue(element(app, "clove.grid.photo.mmq02680").waitForExistence(timeout: 5))
        element(app, "clove.grid.photo.mmq02683").tap()
        let overlapAF = element(app, "clove.detail.region.af.0")
        let separatedEye = element(app, "clove.detail.region.face.4-1")
        let focusIndicators = element(app, "clove.detail.focusIndicators")
        let faceIndicator = element(app, "clove.detail.focusIndicator.face")
        let missingAFIndicator = element(app, "clove.detail.focusIndicator.autofocus")
        XCTAssertTrue(focusToggle.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "clove.detail.focusToggle").count, 1)
        XCTAssertEqual(focusToggle.value as? String, "On")
        XCTAssertTrue(overlapAF.waitForExistence(timeout: 5))
        XCTAssertTrue(separatedEye.exists)
        XCTAssertFalse(element(app, "clove.detail.region.face.1-0").exists)
        XCTAssertTrue(faceIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(faceIndicator.label, "Face detected")
        XCTAssertFalse(missingAFIndicator.exists)
        capture("duo-cover-focus-on")
        focusToggle.tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Off"), focusToggle))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), overlapAF))
        XCTAssertFalse(separatedEye.exists)
        XCTAssertFalse(focusIndicators.exists)
        capture("duo-cover-focus-off")
        element(app, "clove.detail.preview").swipeLeft()
        XCTAssertTrue(waitForLabel("MMQ02684.ARW", element(app, "clove.detail.fileName")))
        XCTAssertEqual(focusToggle.value as? String, "Off")
        XCTAssertFalse(overlapAF.exists)
        XCTAssertFalse(element(app, "clove.detail.region.face.0-0").exists)
        XCTAssertFalse(focusIndicators.exists)
        focusToggle.tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "On"), focusToggle))
        XCTAssertTrue(overlapAF.waitForExistence(timeout: 5))
        XCTAssertTrue(faceIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(faceIndicator.label, "Face detected")
        XCTAssertFalse(missingAFIndicator.exists)

        // Vertical rail Filter menu anchors beside the trailing rail and re-opens reliably (#470).
        let coverDetailFilter = element(app, "clove.detail.filter")
        XCTAssertTrue(coverDetailFilter.waitForExistence(timeout: 5))
        coverDetailFilter.tap()
        let coverDetailRejected = filterMenuItem(app, "Rejected")
        XCTAssertTrue(coverDetailRejected.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(coverDetailRejected.frame.midX, app.frame.midX)
        XCTAssertGreaterThan(coverDetailRejected.frame.minY, 60)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.3)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), coverDetailRejected))

        coverDetailFilter.tap()
        XCTAssertTrue(coverDetailRejected.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(coverDetailRejected.frame.midX, app.frame.midX)
        coverDetailRejected.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), coverDetailRejected))
        XCTAssertTrue(waitForLabel("MMQ02679.ARW", element(app, "clove.detail.fileName")))

        coverDetailFilter.tap()
        let coverDetailAll = filterMenuItem(app, "All")
        XCTAssertTrue(coverDetailAll.waitForExistence(timeout: 5))
        coverDetailAll.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), coverDetailAll))
        XCTAssertTrue(coverDetailFilter.isHittable)
    }

    /// Runs on the Duo's cover display: the strip's content fills its viewport after leaving a
    /// group, and the last photo lands at the strip's trailing edge, not behind a padded gap.
    /// The strip is the same layout code on the cover and the expanded inner display; the
    /// expanded photo-only geometry beside the toolbar has no headless runner and is re-checked
    /// by the owner on TestFlight (#237).
    @MainActor
    func testDuoCoverFilmstripScrollsToTheCurrentPhotoAndFillsItsViewport() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = launchSample(["CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked"])
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
        openLibrary(app)
        try XCTSkipUnless(
            app.windows.firstMatch.horizontalSizeClass == .compact,
            "the Duo is not in the Closed pose; select Closed in Device Hub to test the cover")
        prepareDuo(app)
        let fileName = element(app, "clove.detail.fileName")
        let strip = element(app, "clove.detail.filmstrip")

        // Folding Group Focus swaps the strip's isolated member row back to the Timeline strip, so
        // this verifies the strip stays populated across both transition directions.
        element(app, "clove.grid.group.burst-2678").tap()
        XCTAssertTrue(waitForLabel("MMQ02678.ARW", fileName))
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "clove.detail.filmstrip.expandedGroup").exists)
        // #305: the dock keeps its height as the pill comes and goes, so the stage never resizes.
        // Every member starts unmarked, so Group Focus offers no pill; folding to Timeline on the
        // collapsed stack offers "Expand N photos" above the dock.
        let duoPreview = element(app, "clove.detail.preview")
        let stageWithoutPill = duoPreview.frame
        XCTAssertFalse(element(app, "clove.detail.rejectUnmarked").exists)
        element(app, "clove.detail.filmstrip.group.fold").tap()
        XCTAssertTrue(
            wait(
                NSPredicate(format: "exists == false"),
                element(app, "clove.detail.filmstrip.expandedGroup")))
        let expandPill = element(app, "clove.detail.expandGroup")
        XCTAssertTrue(expandPill.waitForExistence(timeout: 5))
        assertSameFrame(
            duoPreview.frame, stageWithoutPill, "the pill resized the Duo cover stage")
        XCTAssertTrue(expandPill.isHittable)
        element(app, "clove.detail.filmstrip.mmq02680").tap()
        XCTAssertTrue(waitForLabel("MMQ02680.ARW", fileName))
        XCTAssertTrue(element(app, "clove.detail.filmstrip.group.burst-2678").exists)
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), expandPill))
        assertSameFrame(
            duoPreview.frame, stageWithoutPill, "the pill leaving resized the Duo cover stage")
        // The strip shows its content around the current photo, not blank.
        let current = element(app, "clove.detail.filmstrip.mmq02680")
        XCTAssertTrue(
            wait(NSPredicate(format: "isHittable == true"), current),
            "the strip went blank after leaving the group")
        capture("duo-cover-strip-after-group-exit")

        // The strip's content fills its viewport: dragged to the folder's last photo, the last
        // thumbnail rests at the strip's trailing edge instead of behind a reserved gap. The
        // drags advance one viewport at a time, so the lazy cells materialize as the offset
        // moves and the resting end is the content's real end, not a jump's estimate (#237).
        let last = element(app, "clove.detail.filmstrip.mmq02713")
        let stripTrailingEdge = duoPreview.frame.maxX
        for _ in 0..<14 where !restsAtTrailingEdge(last, of: strip, trailingEdge: stripTrailingEdge)
        {
            dragStripForward(strip)
        }
        XCTAssertTrue(
            wait(
                NSPredicate { _, _ in
                    self.restsAtTrailingEdge(last, of: strip, trailingEdge: stripTrailingEdge)
                },
                last
            ),
            "the last thumbnail stops short of the strip's edge: its trailing area is reserved twice"
        )
        capture("duo-cover-strip-last-photo")
        // Opening it moves the current photo far in one step; the strip must still land on it.
        last.tap()
        XCTAssertTrue(waitForLabel("MMQ02713.ARW", fileName))
        XCTAssertTrue(
            wait(NSPredicate(format: "isHittable == true"), last),
            "the strip went blank after the far jump")

        // Entering a group from its stack, a within-group move, and folding back to Timeline cover
        // the two-level filmstrip transitions and off-screen destinations (#237, #304).
        let stack = swipeStripUntilHittable(
            "clove.detail.filmstrip.group.burst-2696", in: app, forward: false)
        stack.tap()
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", fileName))
        XCTAssertFalse(element(app, "clove.detail.filmstrip.expandedGroup").exists)
        stack.tap()
        XCTAssertTrue(
            element(app, "clove.detail.filmstrip.expandedGroup").waitForExistence(timeout: 5),
            "the strip stayed blank after entering the group")
        let member = swipeStripUntilHittable(
            "clove.detail.filmstrip.mmq02698", in: app, forward: true)
        member.tap()
        XCTAssertTrue(waitForLabel("MMQ02698.ARW", fileName))
        element(app, "clove.detail.filmstrip.group.fold").tap()
        XCTAssertTrue(
            wait(
                NSPredicate(format: "exists == false"),
                element(app, "clove.detail.filmstrip.expandedGroup")))
        let preview = element(app, "clove.detail.preview")
        preview.swipeLeft()
        XCTAssertTrue(waitForLabel("MMQ02699.ARW", fileName))
        let afterGroup = element(app, "clove.detail.filmstrip.mmq02699")
        XCTAssertTrue(
            wait(NSPredicate(format: "isHittable == true"), afterGroup),
            "the strip went blank after leaving the group by navigation")
        capture("duo-cover-strip-after-navigation-exit")
    }

    /// Runs on the Duo's cover display headlessly: verifies region-centred 100% zoom across
    /// double-taps and region taps when hiding the Duo filmstrip resizes the preview container
    /// (#272). The expanded Photo Preview split (`clove.duo.photoPreview`) cannot enter Open pose
    /// headlessly and is verified on TestFlight.
    @MainActor
    func testDuoCoverFocusRegionsCentreNativeZoom() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = launchSample()
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
        openLibrary(app)
        try XCTSkipUnless(
            app.windows.firstMatch.horizontalSizeClass == .compact,
            "the Duo is not in the Closed pose; select Closed in Device Hub to test the cover")
        prepareDuo(app)

        element(app, "clove.grid.group.burst-2678").tap()
        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        let toggle = element(app, "clove.detail.focusToggle")
        let autofocus = element(app, "clove.detail.region.af.0")
        let eye = element(app, "clove.detail.region.face.1-0")
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "On")
        XCTAssertTrue(autofocus.waitForExistence(timeout: 5))
        XCTAssertTrue(eye.waitForExistence(timeout: 5))

        let zoom = element(app, "clove.detail.zoom")
        autofocus.tap()
        XCTAssertTrue(wait(NSPredicate(format: "label ENDSWITH %@", "100%"), zoom))
        XCTAssertTrue(
            wait(NSPredicate(format: "value CONTAINS %@", "centred at 30%, 35%"), preview),
            "The region tap did not keep 100% centred on the AF rectangle after Duo chrome hid")
        XCTAssertTrue(autofocus.exists)
        XCTAssertFalse(eye.exists)

        preview.doubleTap()
        XCTAssertTrue(wait(NSPredicate(format: "NOT (label ENDSWITH %@)", "100%"), zoom))
        XCTAssertTrue(eye.waitForExistence(timeout: 5))

        // Double-tapping the photo body away from the AF rectangle (and near the edges) must still
        // centre 100% on AF after the Duo filmstrip leaves the VStack and resizes the preview.
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).doubleTap()
        XCTAssertTrue(wait(NSPredicate(format: "label ENDSWITH %@", "100%"), zoom))
        XCTAssertTrue(
            wait(NSPredicate(format: "value CONTAINS %@", "centred at 30%, 35%"), preview),
            "Double-tap in Duo should keep zoom centred on the AF region after layout settles")

        preview.doubleTap()
        XCTAssertTrue(wait(NSPredicate(format: "NOT (label ENDSWITH %@)", "100%"), zoom))
        XCTAssertTrue(eye.waitForExistence(timeout: 5))

        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).doubleTap()
        XCTAssertTrue(wait(NSPredicate(format: "label ENDSWITH %@", "100%"), zoom))
        XCTAssertTrue(
            wait(NSPredicate(format: "value CONTAINS %@", "centred at 30%, 35%"), preview),
            "Edge double-tap in Duo should zoom on the preferred AF region rather than navigate")

        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5)).doubleTap()
        XCTAssertTrue(wait(NSPredicate(format: "NOT (label ENDSWITH %@)", "100%"), zoom))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02678.ARW")
    }

    @MainActor
    func testFilmstripAnchorsVisibleGroupAndCentersOffscreenNavigation() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked"])
        defer { app.terminate() }
        openLibrary(app)

        element(app, "clove.grid.photo.mmq02695").tap()
        let fileName = element(app, "clove.detail.fileName")
        XCTAssertTrue(waitForLabel("MMQ02695.ARW", fileName))

        let strip = element(app, "clove.detail.filmstrip")
        let neighborLeft = element(app, "clove.detail.filmstrip.mmq02694")
        let neighborCurrent = element(app, "clove.detail.filmstrip.mmq02695")
        let stack = element(app, "clove.detail.filmstrip.group.burst-2696")
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), neighborCurrent))
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), stack))
        XCTAssertTrue(neighborLeft.isHittable)

        XCTAssertEqual(neighborCurrent.frame.midX, strip.frame.midX, accuracy: 3)
        XCTAssertTrue(neighborCurrent.isSelected)
        XCTAssertFalse(neighborLeft.isSelected)
        XCTAssertFalse(stack.isSelected)

        // First tap on a collapsed stack opens its representative in Timeline without expanding,
        // centers the stack in the strip viewport, and shows the Expand nudge.
        stack.tap()
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", fileName))
        XCTAssertFalse(element(app, "clove.detail.filmstrip.expandedGroup").exists)
        XCTAssertTrue(element(app, "clove.detail.expandGroup").waitForExistence(timeout: 5))
        XCTAssertTrue(wait(NSPredicate(format: "isSelected == true"), stack))
        XCTAssertFalse(neighborCurrent.isSelected)
        XCTAssertEqual(stack.frame.midX, strip.frame.midX, accuracy: 3)

        // Second tap on the selected group's stack enters isolated Group Focus.
        stack.tap()
        XCTAssertTrue(
            element(app, "clove.detail.filmstrip.expandedGroup").waitForExistence(timeout: 5))
        let firstMember = element(app, "clove.detail.filmstrip.mmq02696")
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), firstMember))
        XCTAssertTrue(firstMember.isSelected)
        XCTAssertFalse(neighborCurrent.exists)

        // Tapping another visible member keeps a short non-overflowing group centered without scrolling.
        let firstMemberBeforeTap = firstMember.frame
        let secondMember = element(app, "clove.detail.filmstrip.mmq02697")
        XCTAssertTrue(secondMember.isHittable)
        secondMember.tap()
        XCTAssertTrue(waitForLabel("MMQ02697.ARW", fileName))
        XCTAssertEqual(firstMember.frame.minX, firstMemberBeforeTap.minX, accuracy: 2)
        XCTAssertTrue(wait(NSPredicate(format: "isSelected == true"), secondMember))
        XCTAssertFalse(firstMember.isSelected)

        // Folding returns to Timeline on the Representative Photo (MMQ02696), preserving the
        // centered stack; tapping a neighbor centers that neighbor in the viewport.
        element(app, "clove.detail.filmstrip.group.fold").tap()
        XCTAssertTrue(
            wait(
                NSPredicate(format: "exists == false"),
                element(app, "clove.detail.filmstrip.expandedGroup")))
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", fileName))
        XCTAssertTrue(stack.waitForExistence(timeout: 5))
        XCTAssertTrue(stack.isSelected)
        XCTAssertEqual(stack.frame.midX, strip.frame.midX, accuracy: 3)
        XCTAssertTrue(neighborCurrent.waitForExistence(timeout: 5))
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), neighborCurrent))
        neighborCurrent.tap()
        XCTAssertTrue(waitForLabel("MMQ02695.ARW", fileName))
        XCTAssertTrue(wait(NSPredicate(format: "isSelected == true"), neighborCurrent))
        XCTAssertFalse(stack.isSelected)
        XCTAssertEqual(neighborCurrent.frame.midX, strip.frame.midX, accuracy: 3)

        // Manual drag browsing on the strip stays scrolled without snapping back until `current` changes.
        dragStripForward(strip)
        Thread.sleep(forTimeInterval: 0.4)
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02695.ARW")
        XCTAssertTrue(!neighborCurrent.exists || neighborCurrent.frame.midX < strip.frame.midX - 60)

        // Navigating forward across collapsed burst-2696 to an off-screen photo re-centers the destination (#252, #255).
        let preview = element(app, "clove.detail.preview")
        for _ in 0..<6 {
            preview.swipeLeft()
        }
        XCTAssertTrue(waitForLabel("MMQ02703.ARW", fileName))
        let offscreenTarget = element(app, "clove.detail.filmstrip.mmq02703")
        XCTAssertTrue(
            wait(NSPredicate(format: "isHittable == true"), offscreenTarget),
            "off-screen navigation did not bring the destination thumbnail into view")
        XCTAssertEqual(offscreenTarget.frame.midX, strip.frame.midX, accuracy: 3)
    }

    @MainActor
    func testGroupFocusUpSwipeOverMemberCollapsesAndAllowsImmediateTimelineFlick() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked"])
        defer { app.terminate() }
        openLibrary(app)

        element(app, "clove.grid.photo.mmq02695").tap()
        let fileName = element(app, "clove.detail.fileName")
        XCTAssertTrue(waitForLabel("MMQ02695.ARW", fileName))

        let stack = element(app, "clove.detail.filmstrip.group.burst-2696")
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), stack))
        stack.tap()
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", fileName))

        // Downward vertical swipe on the collapsed stack enters Group Focus.
        let stackCenter = stack.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        stackCenter.press(
            forDuration: 0.05,
            thenDragTo: stackCenter.withOffset(CGVector(dx: 0, dy: 70)))
        let expandedTray = element(app, "clove.detail.filmstrip.expandedGroup")
        XCTAssertTrue(expandedTray.waitForExistence(timeout: 5))

        let fold = element(app, "clove.detail.filmstrip.group.fold")
        let firstMember = element(app, "clove.detail.filmstrip.mmq02696")
        let secondMember = element(app, "clove.detail.filmstrip.mmq02697")
        let thirdMember = element(app, "clove.detail.filmstrip.mmq02698")
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), fold))
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), thirdMember))
        XCTAssertGreaterThanOrEqual(fold.frame.minX, thirdMember.frame.maxX - 1)
        XCTAssertLessThan(fold.frame.maxX - firstMember.frame.minX, 230)

        secondMember.tap()
        XCTAssertTrue(waitForLabel("MMQ02697.ARW", fileName))

        // Upward vertical swipe directly over a non-first member collapses to Timeline on the
        // Representative Photo without firing the underlying member tap action.
        let thirdCenter = thirdMember.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        thirdCenter.press(
            forDuration: 0.05,
            thenDragTo: thirdCenter.withOffset(CGVector(dx: 0, dy: -80)))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), expandedTray))
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", fileName))
        XCTAssertTrue(element(app, "clove.detail.expandGroup").waitForExistence(timeout: 5))
        XCTAssertTrue(
            wait(
                NSPredicate(format: "isHittable == true"),
                element(app, "clove.detail.filmstrip.mmq02695")))

        // Immediately flicking left on the stage advances cleanly across Timeline slots.
        element(app, "clove.detail.preview").swipeLeft(velocity: .fast)
        XCTAssertTrue(waitForLabel("MMQ02699.ARW", fileName))
    }

    @MainActor
    func testFilmstripHorizontalScrollOverCollapsedStacksAndOverflowingGroupFocus() {
        let app = launchSample([
            "CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked",
            "CLOVE_TEST_LIBRARY_DENSE_GROUPS": "1",
            "CLOVE_TEST_LIBRARY_OVERFLOW_GROUP": "1",
        ])
        defer { app.terminate() }
        openLibrary(app)

        element(app, "clove.grid.photo.mmq02678").tap()
        let fileName = element(app, "clove.detail.fileName")
        XCTAssertTrue(waitForLabel("MMQ02678.ARW", fileName))

        let strip = element(app, "clove.detail.filmstrip")
        let expandedTray = element(app, "clove.detail.filmstrip.expandedGroup")
        let visibleStack = element(app, "clove.detail.filmstrip.group.burst-2685")
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), visibleStack))

        // Horizontal and slightly diagonal drags starting directly on a collapsed group stack
        // in a Timeline packed with consecutive stacks scroll smoothly without expanding or stalling.
        let initialMidX = visibleStack.frame.midX
        let stackOrigin = visibleStack.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        stackOrigin.press(
            forDuration: 0.03,
            thenDragTo: stackOrigin.withOffset(CGVector(dx: -160, dy: 14)),
            withVelocity: .slow, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 0.25)
        XCTAssertFalse(expandedTray.exists)
        XCTAssertEqual(fileName.label, "MMQ02678.ARW")
        XCTAssertTrue(!visibleStack.isHittable || visibleStack.frame.midX < initialMidX - 60)

        // Continue horizontal scrolling starting from the top edge and bottom edge of the band,
        // and directly over subsequent collapsed stacks until burst-2696 arrives.
        let topBandPoint = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.05))
        topBandPoint.press(
            forDuration: 0.03,
            thenDragTo: strip.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.05)),
            withVelocity: .slow, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 0.2)
        XCTAssertFalse(expandedTray.exists)
        XCTAssertEqual(fileName.label, "MMQ02678.ARW")

        let overflowStack = element(app, "clove.detail.filmstrip.group.burst-2696")
        for _ in 0..<8 where !overflowStack.isHittable {
            let bottomBandPoint = strip.coordinate(
                withNormalizedOffset: CGVector(dx: 0.75, dy: 0.95))
            bottomBandPoint.press(
                forDuration: 0.03,
                thenDragTo: strip.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.95)),
                withVelocity: .slow, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertTrue(overflowStack.isHittable, "Timeline never scrolled to burst-2696")
        XCTAssertFalse(expandedTray.exists)
        XCTAssertEqual(fileName.label, "MMQ02678.ARW")

        // Downward vertical swipe directly on the collapsed stack still expands Group Focus.
        let overflowCenter = overflowStack.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        overflowCenter.press(
            forDuration: 0.05,
            thenDragTo: overflowCenter.withOffset(CGVector(dx: 0, dy: 70)))
        XCTAssertTrue(expandedTray.waitForExistence(timeout: 5))
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", fileName))
        XCTAssertTrue(
            element(app, "clove.detail.filmstrip.group.gridPicker").waitForExistence(timeout: 5))

        // Horizontal drags starting directly on a member tile inside overflowing Group Focus
        // scroll the member strip without collapsing or firing the member tap.
        let member2697 = element(app, "clove.detail.filmstrip.mmq02697")
        let tailMember = element(app, "clove.detail.filmstrip.mmq02806")
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), member2697))
        XCTAssertFalse(tailMember.isHittable)
        let memberStart = member2697.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        memberStart.press(
            forDuration: 0.03,
            thenDragTo: memberStart.withOffset(CGVector(dx: -180, dy: -12)),
            withVelocity: .slow, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 0.25)
        XCTAssertTrue(expandedTray.exists)
        XCTAssertEqual(fileName.label, "MMQ02696.ARW")

        for _ in 0..<6 where !tailMember.isHittable {
            let focusBandBottom = expandedTray.coordinate(
                withNormalizedOffset: CGVector(dx: 0.72, dy: 0.97))
            focusBandBottom.press(
                forDuration: 0.03,
                thenDragTo: expandedTray.coordinate(
                    withNormalizedOffset: CGVector(dx: 0.25, dy: 0.97)),
                withVelocity: .slow, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertTrue(tailMember.isHittable, "Group Focus never scrolled to tail member")
        XCTAssertTrue(expandedTray.exists)
        XCTAssertEqual(fileName.label, "MMQ02696.ARW")

        // Dragging horizontally along the top margin of the 76 pt band scrolls Group Focus back
        // toward its first member instead of hitting a dead Color.clear margin.
        let tailMidXBeforeTopDrag = tailMember.frame.midX
        let focusBandTop = expandedTray.coordinate(
            withNormalizedOffset: CGVector(dx: 0.25, dy: 0.03))
        focusBandTop.press(
            forDuration: 0.03,
            thenDragTo: expandedTray.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.03)),
            withVelocity: .slow, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 0.25)
        XCTAssertTrue(expandedTray.exists)
        XCTAssertEqual(fileName.label, "MMQ02696.ARW")
        XCTAssertTrue(
            !tailMember.isHittable || tailMember.frame.midX > tailMidXBeforeTopDrag + 40,
            "Top margin drag did not scroll Group Focus")

        // Swipe back to tail member if needed, then upward vertical swipe over a member collapses
        // cleanly back to Timeline.
        for _ in 0..<4 where !tailMember.isHittable {
            let focusBandBottom = expandedTray.coordinate(
                withNormalizedOffset: CGVector(dx: 0.72, dy: 0.97))
            focusBandBottom.press(
                forDuration: 0.03,
                thenDragTo: expandedTray.coordinate(
                    withNormalizedOffset: CGVector(dx: 0.25, dy: 0.97)),
                withVelocity: .slow, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertTrue(tailMember.isHittable)

        // Upward vertical swipe directly on the scrolled tail member collapses back to Timeline.
        let tailCenter = tailMember.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        tailCenter.press(
            forDuration: 0.05,
            thenDragTo: tailCenter.withOffset(CGVector(dx: 0, dy: -80)))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), expandedTray))
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", fileName))
    }

    @MainActor
    func testDetailFocusRegionsCentreNativeZoom() throws {
        let app = launchSample()
        defer { app.terminate() }
        openLibrary(app)
        element(app, "clove.grid.more").tap()
        app.buttons["Settings"].tap()
        turnOffAutoAdvance(app)
        element(app, "clove.nav.back").tap()
        element(app, "clove.grid.group.burst-2678").tap()
        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        let toggle = element(app, "clove.detail.focusToggle")
        let autofocus = element(app, "clove.detail.region.af.0")
        let eye = element(app, "clove.detail.region.face.1-0")
        let focusIndicators = element(app, "clove.detail.focusIndicators")
        let faceIndicator = element(app, "clove.detail.focusIndicator.face")
        let missingAFIndicator = element(app, "clove.detail.focusIndicator.autofocus")
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "On")
        XCTAssertTrue(autofocus.waitForExistence(timeout: 5))
        XCTAssertTrue(eye.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.detail.region.face.0-0").exists)
        XCTAssertFalse(element(app, "clove.detail.region.face.2-0").exists)
        XCTAssertTrue(faceIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(faceIndicator.label, "Face detected")
        XCTAssertFalse(missingAFIndicator.exists)
        capture("detail-focus-regions-fit")

        let fileName = element(app, "clove.detail.fileName").label
        let marks = element(app, "clove.detail.capsule").value as? String
        autofocus.tap()
        let zoom = element(app, "clove.detail.zoom")
        XCTAssertTrue(wait(NSPredicate(format: "label ENDSWITH %@", "100%"), zoom))
        XCTAssertTrue(
            wait(
                NSPredicate(format: "value CONTAINS %@", "centred at 30%, 35%"), preview),
            "The region tap did not centre the existing native zoom on the AF rectangle")
        XCTAssertEqual(element(app, "clove.detail.fileName").label, fileName)
        XCTAssertTrue(autofocus.exists)
        XCTAssertFalse(eye.exists)
        capture("detail-focus-region-native-zoom")

        preview.doubleTap()
        XCTAssertFalse(zoom.label.hasSuffix("100%"))
        XCTAssertTrue(eye.waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "clove.detail.capsule").value as? String, marks)

        // Double-tapping away from the AF rectangle (including near the edges, #252) still
        // centres 100% on AF; a second double-tap anywhere returns to fit.
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).doubleTap()
        XCTAssertTrue(wait(NSPredicate(format: "label ENDSWITH %@", "100%"), zoom))
        XCTAssertTrue(
            wait(
                NSPredicate(format: "value CONTAINS %@", "centred at 30%, 35%"), preview),
            "Double-tap near the edge should zoom on the preferred region rather than navigate")
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5)).doubleTap()
        XCTAssertFalse(zoom.label.hasSuffix("100%"))
        XCTAssertTrue(eye.waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, fileName)

        let eyeSwipe = eye.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        eyeSwipe.press(
            forDuration: 0.1,
            thenDragTo: eyeSwipe.withOffset(CGVector(dx: 0, dy: 55)),
            withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertEqual(element(app, "clove.detail.fileName").label, fileName)
        let eyeMarkValue = element(app, "clove.detail.capsule").value as? String
        XCTAssertEqual(
            eyeMarkValue, "Red",
            "Marks after eye swipe: \(eyeMarkValue ?? "nil")")
        let autofocusSwipe = autofocus.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        autofocusSwipe.press(
            forDuration: 0.1,
            thenDragTo: autofocusSwipe.withOffset(CGVector(dx: -160, dy: 0)))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02679.ARW")
        let tiny = element(app, "clove.detail.region.af.0")
        XCTAssertTrue(tiny.waitForExistence(timeout: 5))
        XCTAssertTrue(
            wait(NSPredicate(format: "value CONTAINS %@", "region too small"), tiny))
        XCTAssertTrue(faceIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(faceIndicator.label, "No faces detected")
        XCTAssertFalse(missingAFIndicator.exists)
        tiny.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02679.ARW")
        XCTAssertFalse(zoom.label.hasSuffix("100%"))
        capture("detail-focus-region-tiny-unavailable")

        // Local AF overlap suppression & shared Off/On toggle across photo navigation.
        element(app, "clove.nav.back").tap()
        element(app, "clove.grid.photo.mmq02683").tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        let overlapAF = element(app, "clove.detail.region.af.0")
        let personOneEye = element(app, "clove.detail.region.face.4-1")
        XCTAssertTrue(overlapAF.waitForExistence(timeout: 5))
        XCTAssertTrue(personOneEye.exists)
        XCTAssertFalse(element(app, "clove.detail.region.face.0-0").exists)
        XCTAssertFalse(element(app, "clove.detail.region.face.1-0").exists)
        XCTAssertFalse(element(app, "clove.detail.region.face.3-1").exists)
        XCTAssertTrue(faceIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(faceIndicator.label, "Face detected")
        XCTAssertFalse(missingAFIndicator.exists)
        capture("detail-focus-regions-overlap-light")

        toggle.tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Off"), toggle))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), overlapAF))
        XCTAssertFalse(personOneEye.exists)
        XCTAssertFalse(focusIndicators.exists)
        capture("detail-focus-regions-off-light")

        // Navigating while Off keeps regions and indicators suppressed.
        preview.swipeLeft()
        XCTAssertTrue(waitForLabel("MMQ02684.ARW", element(app, "clove.detail.fileName")))
        XCTAssertEqual(toggle.value as? String, "Off")
        XCTAssertFalse(element(app, "clove.detail.region.af.0").exists)
        XCTAssertFalse(element(app, "clove.detail.region.face.0-0").exists)
        XCTAssertFalse(focusIndicators.exists)

        // Turning On reveals AF + face fallback (four corner brackets) on MMQ02684.
        toggle.tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "On"), toggle))
        XCTAssertTrue(element(app, "clove.detail.region.af.0").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "clove.detail.region.face.0-0").exists)
        XCTAssertTrue(faceIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(faceIndicator.label, "Face detected")
        XCTAssertFalse(missingAFIndicator.exists)
        capture("detail-focus-regions-face-fallback-light")

        // Photo with no focus regions keeps tap-point double-tap zoom anywhere, shows missing-AF +
        // no-faces indicators, passes upper-leading corner taps through, and hides with chrome.
        element(app, "clove.nav.back").tap()
        element(app, "clove.grid.photo.mmq02680").tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        XCTAssertFalse(element(app, "clove.detail.region.af.0").exists)
        XCTAssertFalse(element(app, "clove.detail.region.face.0-0").exists)
        XCTAssertTrue(faceIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(faceIndicator.label, "No faces detected")
        XCTAssertTrue(missingAFIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(missingAFIndicator.label, "No autofocus metadata")
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5)).doubleTap()
        XCTAssertTrue(wait(NSPredicate(format: "label ENDSWITH %@", "100%"), zoom))
        XCTAssertTrue(
            wait(
                NSPredicate(format: "value CONTAINS %@", "centred at 65%, 50%"), preview),
            "Double-tap on a photo with no focus regions should centre on the tap point")
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5)).doubleTap()
        XCTAssertFalse(zoom.label.hasSuffix("100%"))
        XCTAssertEqual(element(app, "clove.detail.fileName").label, "MMQ02680.ARW")
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.08)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), focusIndicators))
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.08)).tap()
        XCTAssertTrue(faceIndicator.waitForExistence(timeout: 5))
        XCTAssertTrue(missingAFIndicator.exists)
    }

    @MainActor
    func testTapPickersSelectionClearDismissAndOrientation() {
        let app = launchSample()
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
        XCUIDevice.shared.orientation = .portrait
        openLibrary(app)

        // Turn off auto-advance so clearing and labelling stay on the same photo.
        element(app, "clove.grid.more").tap()
        app.buttons["Settings"].tap()
        turnOffAutoAdvance(app)
        element(app, "clove.nav.back").tap()

        // 1. Detail tap color picker (iPhone): horizontal geometry, outside-tap dismissal, select, clear, landscape.
        if UIDevice.current.userInterfaceIdiom == .phone {
            element(app, "clove.grid.photo.mmq02680").tap()
            let labelButton = element(app, "clove.detail.capsule.label")
            let capsule = element(app, "clove.detail.capsule")
            XCTAssertTrue(labelButton.waitForExistence(timeout: 5))
            rate(3, in: app)
            XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "3 stars"), capsule))

            labelButton.tap()
            let picker = element(app, "clove.detail.labels")
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertGreaterThan(picker.frame.width, picker.frame.height)
            XCTAssertGreaterThanOrEqual(picker.frame.width, 280)
            XCTAssertGreaterThanOrEqual(picker.frame.height, 48)
            XCTAssertLessThanOrEqual(picker.frame.maxX, app.frame.maxX)

            // Outside tap dismisses without toggling chrome or changing marks.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.3)).tap()
            XCTAssertTrue(wait(NSPredicate(format: "exists == false"), picker))
            XCTAssertTrue(capsule.exists)
            XCTAssertEqual(labelButton.label, "Label")

            // Pick green, verify selection ring / state, then clear via None while keeping 3 stars.
            labelButton.tap()
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            element(app, "clove.detail.labels.green").tap()
            XCTAssertTrue(wait(NSPredicate(format: "exists == false"), picker))
            XCTAssertEqual(labelButton.label, "Label, Green")

            labelButton.tap()
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertTrue(element(app, "clove.detail.labels.green").isSelected)
            element(app, "clove.detail.labels.none").tap()
            XCTAssertTrue(wait(NSPredicate(format: "exists == false"), picker))
            XCTAssertEqual(labelButton.label, "Label")
            XCTAssertTrue(wait(NSPredicate(format: "value == %@", "3 stars"), capsule))

            // Rotate to landscape: floating picker stays inside safe bounds and dismisses on outside tap.
            XCUIDevice.shared.orientation = .landscapeLeft
            labelButton.tap()
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(picker.frame.minX, 0)
            XCTAssertLessThanOrEqual(picker.frame.maxX, app.frame.maxX)
            XCTAssertGreaterThanOrEqual(picker.frame.minY, 0)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.25)).tap()
            XCTAssertTrue(wait(NSPredicate(format: "exists == false"), picker))
            XCUIDevice.shared.orientation = .portrait

            element(app, "clove.nav.back").tap()
        }

        // 2. Select all before selection, mixed batch labels/Clear rating, and outside-tap dismiss.
        element(app, "clove.grid.more").tap()
        app.buttons["Select"].tap()
        XCTAssertEqual(element(app, "clove.grid.batch.count").label, "0 selected")
        let selectAllButton = element(app, "clove.grid.selectAll")
        XCTAssertTrue(selectAllButton.waitForExistence(timeout: 5))
        XCTAssertEqual(selectAllButton.label, "Select All")
        selectAllButton.tap()
        XCTAssertEqual(element(app, "clove.grid.batch.count").label, "36 selected")
        XCTAssertTrue(waitForLabel("Deselect All", selectAllButton))
        XCTAssertTrue(element(app, "clove.grid.batch.rating").isEnabled)
        element(app, "clove.grid.batch.done").tap()

        // Pair unrated mmq02684 with standalone 2-star Purple mmq02699 (collapsed group covers omit
        // member marks from their accessibility label).
        let unmarked = element(app, "clove.grid.photo.mmq02684")
        XCTAssertTrue(unmarked.waitForExistence(timeout: 5))
        unmarked.press(forDuration: 0.6)
        let batchBar = element(app, "clove.grid.batch")
        XCTAssertTrue(batchBar.waitForExistence(timeout: 5))
        let rated = element(app, "clove.grid.photo.mmq02699")
        let gridCollection = element(app, "clove.grid").collectionViews.firstMatch
        for _ in 0..<6 {
            if rated.exists && rated.isHittable && rated.frame.maxY < batchBar.frame.minY - 8 {
                break
            }
            gridCollection.swipeUp()
        }
        XCTAssertTrue(rated.waitForExistence(timeout: 5))
        rated.tap()
        XCTAssertEqual(element(app, "clove.grid.batch.count").label, "2 selected")

        element(app, "clove.grid.batch.label").tap()
        let batchPicker = element(app, "clove.grid.batch.labels")
        XCTAssertTrue(batchPicker.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.grid.batch.labels.none").isSelected)
        XCTAssertFalse(element(app, "clove.grid.batch.labels.purple").isSelected)
        element(app, "clove.grid").coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.3))
            .tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), batchPicker))

        element(app, "clove.grid.batch.bar").press(forDuration: 0.6)
        app.buttons["Clear rating"].tap()
        XCTAssertTrue(wait(NSPredicate(format: "NOT (label CONTAINS %@)", "stars"), rated))
        XCTAssertTrue(rated.label.contains("Purple"))

        element(app, "clove.grid.batch.label").tap()
        XCTAssertTrue(batchPicker.waitForExistence(timeout: 5))
        element(app, "clove.grid.batch.labels.none").tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), batchPicker))
        XCTAssertTrue(wait(NSPredicate(format: "NOT (label CONTAINS %@)", "Purple"), rated))
        element(app, "clove.grid.batch.done").tap()

        rated.tap()
        let marksControl = element(app, "clove.detail.capsule")
        XCTAssertTrue(marksControl.waitForExistence(timeout: 5))
        XCTAssertEqual(marksControl.value as? String, "Unmarked")
    }

    @MainActor
    func testSelectModeUnfoldsGroupsIntoInlineTraysAndPreservesSinglePhotoSelection() throws {
        for theme in ["light", "dark"] {
            let app = launchSample()
            defer { app.terminate() }
            openLibrary(app)
            applyComparisonTheme(theme, app)

            let collapsedGroup = element(app, "clove.grid.group.burst-2678")
            let member1 = element(app, "clove.grid.photo.mmq02678")
            let member2 = element(app, "clove.grid.photo.mmq02679")
            let member3 = element(app, "clove.grid.photo.mmq02681")
            let standalone = element(app, "clove.grid.photo.mmq02680")
            XCTAssertTrue(collapsedGroup.waitForExistence(timeout: 5))
            XCTAssertFalse(member2.exists)

            element(app, "clove.grid.more").tap()
            app.buttons["Select"].tap()
            let countLabel = element(app, "clove.grid.batch.count")
            XCTAssertTrue(countLabel.waitForExistence(timeout: 5))
            XCTAssertEqual(countLabel.label, "0 selected")

            XCTAssertTrue(member1.waitForExistence(timeout: 5))
            XCTAssertTrue(member2.waitForExistence(timeout: 5))
            XCTAssertTrue(member3.waitForExistence(timeout: 5))
            XCTAssertTrue(wait(NSPredicate(format: "exists == false"), collapsedGroup))
            XCTAssertTrue(member1.label.contains("Group 1 of 3"))
            XCTAssertTrue(member2.label.contains("Group 2 of 3"))
            XCTAssertTrue(member3.label.contains("Group 3 of 3"))

            member2.tap()
            XCTAssertTrue(waitForLabel("1 selected", countLabel))
            standalone.tap()
            XCTAssertTrue(waitForLabel("2 selected", countLabel))
            capture("select-mode-unfolded-trays-\(theme)")

            member3.tap()
            XCTAssertTrue(waitForLabel("3 selected", countLabel))
            element(app, "clove.grid.batch.done").tap()

            XCTAssertTrue(collapsedGroup.waitForExistence(timeout: 5))
            XCTAssertTrue(wait(NSPredicate(format: "exists == false"), member2))

            if theme == "light" {
                collapsedGroup.press(forDuration: 0.6)
                XCTAssertTrue(element(app, "clove.grid.batch").waitForExistence(timeout: 5))
                XCTAssertTrue(waitForLabel("1 selected", countLabel))
                XCTAssertTrue(member2.waitForExistence(timeout: 5))
                standalone.tap()
                XCTAssertTrue(waitForLabel("2 selected", countLabel))
                element(app, "clove.grid.batch.done").tap()
                XCTAssertTrue(collapsedGroup.waitForExistence(timeout: 5))
            }
        }
    }

    /// #302: the default zoomed mode keeps one-finger rating and photo switching, `Pan` keeps the
    /// one-finger pan with a two-finger rating swipe, and the chrome stays steady at both scales.
    @MainActor
    func testZoomedRatingSwipeModesAndPinchSafety() throws {
        let app = launchSample()
        defer { app.terminate() }
        openLibrary(app)

        element(app, "clove.grid.photo.mmq02680").tap()
        let preview = element(app, "clove.detail.preview")
        let fileName = element(app, "clove.detail.fileName")
        let capsule = element(app, "clove.detail.capsule")
        let zoom = element(app, "clove.detail.zoom")
        let strip = element(app, "clove.detail.filmstrip")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        XCTAssertEqual(capsule.value as? String, "Unmarked")

        // Fit gestures remain unchanged in the default mode.
        preview.swipeLeft()
        XCTAssertTrue(waitForLabel("MMQ02682.ARW", fileName))
        preview.swipeRight()
        XCTAssertTrue(waitForLabel("MMQ02680.ARW", fileName))

        // Pinching zooms and never rates, and every togglable chrome item stays where it was.
        preview.pinch(withScale: 2.0, velocity: 1.0)
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")
        XCTAssertEqual(capsule.value as? String, "Unmarked")
        XCTAssertTrue(strip.exists)
        XCTAssertTrue(element(app, "clove.detail.info").exists)
        let centre = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        centre.doubleTap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        centre.doubleTap()
        XCTAssertEqual(zoom.label, "2 / 32 · 100%")
        XCTAssertEqual(capsule.value as? String, "Unmarked")
        XCTAssertTrue(strip.exists)

        // A one-finger horizontal drag while zoomed switches photo instead of panning the image,
        // and the photo outside the group opens at fit.
        preview.swipeLeft()
        XCTAssertTrue(waitForLabel("MMQ02682.ARW", fileName))
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        preview.swipeRight()
        XCTAssertTrue(waitForLabel("MMQ02680.ARW", fileName))

        // A one-finger vertical drag while zoomed rates, auto-advances, and returns to fit.
        centre.doubleTap()
        XCTAssertEqual(zoom.label, "2 / 32 · 100%")
        let verticalStart = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        verticalStart.press(
            forDuration: 0.02, thenDragTo: verticalStart.withOffset(CGVector(dx: 0, dy: -180)),
            withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(waitForLabel("MMQ02682.ARW", fileName, timeout: 10))
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), capsule))
        XCTAssertFalse(element(app, "clove.detail.swipeFeedback").exists)
        preview.swipeRight()
        XCTAssertTrue(waitForLabel("MMQ02680.ARW", fileName))
        XCTAssertTrue((capsule.value as? String)?.contains("stars") == true)

        // Switch the zoomed mode to Pan.
        element(app, "clove.nav.back").tap()
        element(app, "clove.grid.more").tap()
        app.buttons["Settings"].tap()
        openSettingsCategory("clove.settings.category.culling", in: app)
        let zoomedGesturesSetting = element(app, "clove.settings.zoomedGestures")
        for _ in 0..<8 {
            if zoomedGesturesSetting.exists && zoomedGesturesSetting.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(zoomedGesturesSetting.isHittable)
        zoomedGesturesSetting.tap()
        app.buttons["Pan"].tap()
        XCTAssertTrue(
            String(describing: zoomedGesturesSetting.value).contains("Pan")
                || zoomedGesturesSetting.label.contains("Pan"))
        element(app, "clove.nav.back").tap()

        // Open standalone unrated photo MMQ02682.ARW in Pan mode.
        let standalone = element(app, "clove.grid.photo.mmq02682")
        XCTAssertTrue(standalone.waitForExistence(timeout: 5))
        standalone.tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        let panModeMarks = capsule.value as? String
        XCTAssertEqual(panModeMarks, "Green")

        // Fit horizontal navigation still works with the Pan mode active.
        preview.swipeLeft()
        XCTAssertTrue(waitForLabel("MMQ02683.ARW", fileName))
        preview.swipeRight()
        XCTAssertTrue(waitForLabel("MMQ02682.ARW", fileName))

        // Pinching still zooms and never rates.
        preview.pinch(withScale: 2.0, velocity: 1.0)
        XCTAssertEqual(fileName.label, "MMQ02682.ARW")
        XCTAssertEqual(capsule.value as? String, panModeMarks)
        centre.doubleTap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))

        // Zoom to 100%: one-finger drags pan the image without navigating or rating, and a
        // two-finger vertical swipe rates + auto-advances + returns to fit.
        centre.doubleTap()
        XCTAssertEqual(zoom.label, "3 / 32 · 100%")
        let centredBeforePan = preview.value as? String
        let panStart = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        panStart.press(
            forDuration: 0.05, thenDragTo: panStart.withOffset(CGVector(dx: 0, dy: -150)),
            withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertEqual(fileName.label, "MMQ02682.ARW")
        XCTAssertEqual(zoom.label, "3 / 32 · 100%")
        XCTAssertEqual(capsule.value as? String, panModeMarks)
        XCTAssertNotEqual(preview.value as? String, centredBeforePan)

        try swipeTwoFingersVertically(in: preview, deltaY: -180, app: app)
        XCTAssertTrue(waitForLabel("MMQ02683.ARW", fileName, timeout: 10))
        XCTAssertTrue(wait(NSPredicate(format: "exists == true"), capsule))
        XCTAssertFalse(element(app, "clove.detail.swipeFeedback").exists)
        preview.swipeRight()
        XCTAssertTrue(waitForLabel("MMQ02682.ARW", fileName))
        XCTAssertTrue((capsule.value as? String)?.contains("stars") == true)
    }

    @MainActor
    func testOverlappingZoomPanTwoFingerSwipeAndPinchRemainResponsive() throws {
        let app = launchSample()
        defer { app.terminate() }
        openLibrary(app)

        let stack = element(app, "clove.grid.group.burst-2678")
        if stack.exists {
            stack.tap()
        } else {
            element(app, "clove.grid.photo.mmq02678").tap()
        }
        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "Loaded"), preview))
        let frame = preview.frame

        for round in 0..<4 {
            try synthesizeOverlappingZoomPanSwipe(
                in: frame,
                swipeDeltaY: round.isMultiple(of: 2) ? -160 : 160,
                includePostSwipePinch: round >= 2,
                includeChromeTap: round.isMultiple(of: 2))
            XCTAssertTrue(preview.waitForExistence(timeout: 5), "App wedged in round \(round)")
            if (preview.value as? String)?.contains("centred at") == true {
                preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
            }
        }
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
    }

    @MainActor
    private func synthesizeOverlappingZoomPanSwipe(
        in frame: CGRect,
        swipeDeltaY: CGFloat,
        includePostSwipePinch: Bool,
        includeChromeTap: Bool
    ) throws {
        guard
            let pathClass = NSClassFromString("XCPointerEventPath") as? NSObject.Type,
            let recordClass = NSClassFromString("XCSynthesizedEventRecord") as? NSObject.Type
        else { return }
        let allocSel = NSSelectorFromString("alloc")
        let initTouchSel = NSSelectorFromString("initForTouchAtPoint:offset:")
        let moveSel = NSSelectorFromString("moveToPoint:atOffset:")
        let liftSel = NSSelectorFromString("liftUpAtOffset:")
        let initRecordSel = NSSelectorFromString("initWithName:interfaceOrientation:")
        let addPathSel = NSSelectorFromString("addPointerEventPath:")
        let synthesizeErrorSel = NSSelectorFromString("synthesizeWithError:")

        typealias AllocIMP = @convention(c) (AnyClass, Selector) -> AnyObject
        typealias InitTouchIMP =
            @convention(c) (AnyObject, Selector, CGPoint, TimeInterval) -> AnyObject
        typealias MoveIMP = @convention(c) (AnyObject, Selector, CGPoint, TimeInterval) -> Void
        typealias LiftIMP = @convention(c) (AnyObject, Selector, TimeInterval) -> Void
        typealias InitRecordIMP =
            @convention(c) (AnyObject, Selector, NSString, Int) -> AnyObject
        typealias AddPathIMP = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        typealias SynthesizeErrorIMP =
            @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>?) -> Bool

        let allocPath = unsafeBitCast(
            class_getMethodImplementation(object_getClass(pathClass), allocSel), to: AllocIMP.self)
        let initTouch = unsafeBitCast(
            class_getMethodImplementation(pathClass, initTouchSel), to: InitTouchIMP.self)
        let moveTo = unsafeBitCast(
            class_getMethodImplementation(pathClass, moveSel), to: MoveIMP.self)
        let liftUp = unsafeBitCast(
            class_getMethodImplementation(pathClass, liftSel), to: LiftIMP.self)
        let allocRecord = unsafeBitCast(
            class_getMethodImplementation(object_getClass(recordClass), allocSel),
            to: AllocIMP.self)
        let initRecord = unsafeBitCast(
            class_getMethodImplementation(recordClass, initRecordSel), to: InitRecordIMP.self)
        let addPath = unsafeBitCast(
            class_getMethodImplementation(recordClass, addPathSel), to: AddPathIMP.self)
        let synthesize = unsafeBitCast(
            class_getMethodImplementation(recordClass, synthesizeErrorSel),
            to: SynthesizeErrorIMP.self)

        let mid = CGPoint(x: frame.midX, y: frame.midY)
        let record = initRecord(
            allocRecord(recordClass, allocSel), initRecordSel, "ZoomPanTwoFinger" as NSString, 1)

        // Tap 1 + Tap 2 (double tap to 100%)
        let tap1 = initTouch(allocPath(pathClass, allocSel), initTouchSel, mid, 0.0)
        liftUp(tap1, liftSel, 0.03)
        let tap2 = initTouch(allocPath(pathClass, allocSel), initTouchSel, mid, 0.08)
        liftUp(tap2, liftSel, 0.11)
        addPath(record, addPathSel, tap1)
        addPath(record, addPathSel, tap2)

        // Pan immediately at t=0.22..0.38 (fast enough to leave UIScrollView decelerating)
        let panStart = CGPoint(x: frame.midX + 40, y: frame.midY + 40)
        let pan = initTouch(allocPath(pathClass, allocSel), initTouchSel, panStart, 0.22)
        for step in 1...6 {
            let f = CGFloat(step) / 6.0
            let point = CGPoint(x: panStart.x - 110 * f, y: panStart.y - 75 * f)
            moveTo(pan, moveSel, point, 0.22 + 0.025 * Double(step))
        }
        liftUp(pan, liftSel, 0.38)
        addPath(record, addPathSel, pan)

        // Two-finger vertical swipe immediately at t=0.41 while decelerating
        let startY = frame.midY + (swipeDeltaY < 0 ? 70 : -70)
        let leftStart = CGPoint(x: frame.midX - 35, y: startY)
        let rightStart = CGPoint(x: frame.midX + 35, y: startY)
        let left = initTouch(allocPath(pathClass, allocSel), initTouchSel, leftStart, 0.41)
        let right = initTouch(allocPath(pathClass, allocSel), initTouchSel, rightStart, 0.41)
        for step in 1...8 {
            let f = CGFloat(step) / 8.0
            let t = 0.43 + 0.025 * Double(step)
            moveTo(left, moveSel, CGPoint(x: leftStart.x, y: leftStart.y + swipeDeltaY * f), t)
            moveTo(right, moveSel, CGPoint(x: rightStart.x, y: rightStart.y + swipeDeltaY * f), t)
        }
        liftUp(left, liftSel, 0.65)
        liftUp(right, liftSel, 0.66)
        addPath(record, addPathSel, left)
        addPath(record, addPathSel, right)

        // Collide a pan or pinch right around the 0.3s auto-advance window (t=0.90..1.10)
        if includePostSwipePinch {
            let p1Start = CGPoint(x: frame.midX - 30, y: frame.midY)
            let p2Start = CGPoint(x: frame.midX + 30, y: frame.midY)
            let p1 = initTouch(allocPath(pathClass, allocSel), initTouchSel, p1Start, 0.90)
            let p2 = initTouch(allocPath(pathClass, allocSel), initTouchSel, p2Start, 0.90)
            for step in 1...6 {
                let f = CGFloat(step) / 6.0
                let t = 0.92 + 0.025 * Double(step)
                moveTo(p1, moveSel, CGPoint(x: p1Start.x - 50 * f, y: p1Start.y), t)
                moveTo(p2, moveSel, CGPoint(x: p2Start.x + 50 * f, y: p2Start.y), t)
            }
            liftUp(p1, liftSel, 1.10)
            liftUp(p2, liftSel, 1.10)
            addPath(record, addPathSel, p1)
            addPath(record, addPathSel, p2)
        } else {
            let collidePan = initTouch(allocPath(pathClass, allocSel), initTouchSel, mid, 0.92)
            for step in 1...5 {
                let f = CGFloat(step) / 5.0
                let point = CGPoint(x: mid.x + 80 * f, y: mid.y + 60 * f)
                moveTo(collidePan, moveSel, point, 0.92 + 0.03 * Double(step))
            }
            liftUp(collidePan, liftSel, 1.10)
            addPath(record, addPathSel, collidePan)
        }
        if includeChromeTap {
            let chromePoint = CGPoint(x: frame.midX + 50, y: frame.midY - 50)
            let chromeTap = initTouch(
                allocPath(pathClass, allocSel), initTouchSel, chromePoint, 0.16)
            liftUp(chromeTap, liftSel, 0.19)
            addPath(record, addPathSel, chromeTap)
        }

        var error: NSError?
        XCTAssertTrue(
            synthesize(record, synthesizeErrorSel, &error), "\(String(describing: error))")
    }

    @MainActor
    private func swipeTwoFingersVertically(
        in element: XCUIElement, deltaY: CGFloat, app: XCUIApplication
    ) throws {
        guard
            let pathClass = NSClassFromString("XCPointerEventPath") as? NSObject.Type,
            let recordClass = NSClassFromString("XCSynthesizedEventRecord") as? NSObject.Type
        else {
            XCTFail("XCTAutomationSupport multi-touch synthesis classes are unavailable")
            return
        }
        let allocSel = NSSelectorFromString("alloc")
        let initTouchSel = NSSelectorFromString("initForTouchAtPoint:offset:")
        let moveSel = NSSelectorFromString("moveToPoint:atOffset:")
        let liftSel = NSSelectorFromString("liftUpAtOffset:")
        let initRecordSel = NSSelectorFromString("initWithName:interfaceOrientation:")
        let addPathSel = NSSelectorFromString("addPointerEventPath:")
        let synthesizeErrorSel = NSSelectorFromString("synthesizeWithError:")

        typealias AllocIMP = @convention(c) (AnyClass, Selector) -> AnyObject
        typealias InitTouchIMP =
            @convention(c) (
                AnyObject, Selector, CGPoint, TimeInterval
            ) -> AnyObject
        typealias MoveIMP = @convention(c) (AnyObject, Selector, CGPoint, TimeInterval) -> Void
        typealias LiftIMP = @convention(c) (AnyObject, Selector, TimeInterval) -> Void
        typealias InitRecordIMP = @convention(c) (AnyObject, Selector, NSString, Int) -> AnyObject
        typealias AddPathIMP = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        typealias SynthesizeErrorIMP =
            @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>?) -> Bool

        let allocPath = unsafeBitCast(
            class_getMethodImplementation(object_getClass(pathClass), allocSel), to: AllocIMP.self)
        let initTouch = unsafeBitCast(
            class_getMethodImplementation(pathClass, initTouchSel), to: InitTouchIMP.self)
        let moveTo = unsafeBitCast(
            class_getMethodImplementation(pathClass, moveSel), to: MoveIMP.self)
        let liftUp = unsafeBitCast(
            class_getMethodImplementation(pathClass, liftSel), to: LiftIMP.self)

        let allocRecord = unsafeBitCast(
            class_getMethodImplementation(object_getClass(recordClass), allocSel),
            to: AllocIMP.self)
        let initRecord = unsafeBitCast(
            class_getMethodImplementation(recordClass, initRecordSel), to: InitRecordIMP.self)
        let addPath = unsafeBitCast(
            class_getMethodImplementation(recordClass, addPathSel), to: AddPathIMP.self)
        let synthesizeWithError = unsafeBitCast(
            class_getMethodImplementation(recordClass, synthesizeErrorSel),
            to: SynthesizeErrorIMP.self)

        let frame = element.frame
        let startY = frame.midY + (deltaY < 0 ? 80 : -80)
        let leftStart = CGPoint(x: frame.midX - 35, y: startY)
        let rightStart = CGPoint(x: frame.midX + 35, y: startY)

        let leftPath = initTouch(allocPath(pathClass, allocSel), initTouchSel, leftStart, 0.0)
        let rightPath = initTouch(allocPath(pathClass, allocSel), initTouchSel, rightStart, 0.0)
        let steps = 12
        let duration: TimeInterval = 0.6
        for step in 1...steps {
            let fraction = CGFloat(step) / CGFloat(steps)
            let offset = 0.05 + duration * Double(fraction)
            moveTo(
                leftPath, moveSel,
                CGPoint(x: leftStart.x, y: leftStart.y + deltaY * fraction), offset)
            moveTo(
                rightPath, moveSel,
                CGPoint(x: rightStart.x, y: rightStart.y + deltaY * fraction), offset)
        }
        // Stagger release slightly to verify first-finger-lift termination cleanly commits.
        liftUp(leftPath, liftSel, 0.72)
        liftUp(rightPath, liftSel, 0.76)

        let rawOrientation = XCUIDevice.shared.orientation.rawValue
        let orientation = rawOrientation == 0 ? 1 : rawOrientation
        let record = initRecord(
            allocRecord(recordClass, allocSel), initRecordSel,
            "Two-finger vertical swipe" as NSString, orientation)
        addPath(record, addPathSel, leftPath)
        addPath(record, addPathSel, rightPath)

        var error: NSError?
        let ok = synthesizeWithError(record, synthesizeErrorSel, &error)
        XCTAssertTrue(ok, "Two-finger swipe synthesis failed: \(String(describing: error))")
        XCTAssertNil(error)
    }

    @MainActor
    func testFolderPreparationInlineIndicatorAndDetailsPresentation() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_PREPARATION": "preparing"])
        defer { app.terminate() }
        openLibrary(app)

        let gridPrep = element(app, "clove.grid.preparation")
        XCTAssertTrue(gridPrep.waitForExistence(timeout: 5))
        XCTAssertTrue(gridPrep.isHittable)
        XCTAssertEqual(gridPrep.label, "Folder preparation")
        XCTAssertEqual(gridPrep.value as? String, "15 of 36 ready")
        XCTAssertGreaterThanOrEqual(gridPrep.frame.width, 43)
        XCTAssertGreaterThanOrEqual(gridPrep.frame.height, 43)

        if UIDevice.current.userInterfaceIdiom == .phone {
            let gridTitle = element(app, "clove.grid.title")
            XCTAssertTrue(gridTitle.exists)
            XCTAssertGreaterThanOrEqual(gridPrep.frame.midX, gridTitle.frame.maxX - 4)
        }

        gridPrep.tap()
        let details = element(app, "clove.preparation.details")
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "clove.preparation.title").label, "Preparing folder")
        XCTAssertEqual(
            element(app, "clove.preparation.folderName").label, "Coastal light · 36 photos")
        XCTAssertEqual(
            element(app, "clove.preparation.analysis.title").label, "Face & focus analysis")
        XCTAssertEqual(
            element(app, "clove.preparation.previews.title").label, "Preview optimization")
        XCTAssertEqual(
            element(app, "clove.preparation.summary").label, "15 photos ready for both")
        XCTAssertEqual(
            element(app, "clove.preparation.footer").label,
            "You can keep browsing. The current photo is prioritized. Originals are unchanged.")
        XCTAssertEqual(element(app, "clove.preparation.analysis.count").label, "18 of 36 analyzed")
        XCTAssertEqual(element(app, "clove.preparation.previews.count").label, "29 of 36 prepared")
        XCTAssertEqual(element(app, "clove.preparation.grouping.status").label, "2 groups")
        XCTAssertTrue(
            element(app, "clove.preparation.analysis.progress").waitForExistence(timeout: 5))
        XCTAssertTrue(
            element(app, "clove.preparation.previews.progress").waitForExistence(timeout: 5))
        XCTAssertTrue(
            element(app, "clove.preparation.grouping.progress").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Pause"].exists)
        XCTAssertFalse(app.buttons["Cancel"].exists)

        let doneButton = element(app, "clove.preparation.done")
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertFalse(doneButton.exists)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.85)).tap()
        } else {
            XCTAssertTrue(doneButton.exists)
            doneButton.tap()
        }
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), details))

        // Open Detail and verify inline progress bar beside position without separate prep ring.
        element(app, "clove.grid.photo.mmq02680").tap()
        let fileName = element(app, "clove.detail.fileName")
        XCTAssertTrue(fileName.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.detail.preparation").exists)
        let detailPrepBar = element(app, "clove.detail.preparation.progress")
        XCTAssertTrue(detailPrepBar.waitForExistence(timeout: 5))
        XCTAssertEqual(detailPrepBar.value as? String, "15 of 36 ready")

        let focusToggle = element(app, "clove.detail.focusToggle")
        let zoom = element(app, "clove.detail.zoom")
        XCTAssertTrue(zoom.exists)
        XCTAssertGreaterThanOrEqual(detailPrepBar.frame.minX, zoom.frame.maxX - 2)
        if focusToggle.exists {
            XCTAssertFalse(focusToggle.frame.intersects(detailPrepBar.frame))
        }

        // Tapping filename opens Info sheet with Folder preparation row -> details -> Done.
        let info = element(app, "clove.detail.info")
        XCTAssertTrue(info.waitForExistence(timeout: 5))
        XCTAssertTrue(info.isHittable)
        XCTAssertGreaterThanOrEqual(info.frame.width, 44)
        XCTAssertGreaterThanOrEqual(info.frame.height, 44)
        info.tap()
        XCTAssertTrue(element(app, "clove.detail.info.sheet").waitForExistence(timeout: 5))
        let prepRow = element(app, "clove.detail.info.preparation")
        XCTAssertTrue(prepRow.waitForExistence(timeout: 5))
        prepRow.tap()
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "clove.preparation.title").label, "Preparing folder")
        XCTAssertEqual(
            element(app, "clove.preparation.summary").label, "15 photos ready for both")
        let sheetDone = element(app, "clove.preparation.done")
        XCTAssertTrue(sheetDone.waitForExistence(timeout: 5))
        sheetDone.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), details))

        // Culling remains active and responsive with inline preparation bar shown.
        let rejectButton = element(app, "clove.detail.capsule.reject")
        rejectButton.tap()
        XCTAssertTrue(waitForLabel("MMQ02682.ARW", fileName))
    }

    @MainActor
    func testDetailCompactIdentityAndLiveFilterAcrossDevices() throws {
        let app = launchSample(["CLOVE_TEST_LIBRARY_METADATA_SAMPLES": "1"])
        defer { app.terminate() }
        openLibrary(app)

        element(app, "clove.grid.photo.mmq02680").tap()
        let fileName = element(app, "clove.detail.fileName")
        XCTAssertTrue(fileName.waitForExistence(timeout: 5))
        XCTAssertEqual(fileName.label, "MMQ02680.ARW")
        XCTAssertFalse(element(app, "clove.detail.preparation").exists)

        // Legacy + JPG / + HIF companion suffixes are removed from Detail subtitle.
        let zoom = element(app, "clove.detail.zoom")
        XCTAssertTrue(zoom.waitForExistence(timeout: 5))
        XCTAssertFalse(zoom.label.contains("+ JPG"))
        XCTAssertFalse(zoom.label.contains("+ HIF"))

        // Tapping the unified filename Info button (>= 44 pt hit target) opens Info sheet.
        let info = element(app, "clove.detail.info")
        XCTAssertTrue(info.isHittable)
        XCTAssertGreaterThanOrEqual(info.frame.width, 44)
        XCTAssertGreaterThanOrEqual(info.frame.height, 44)
        info.tap()
        XCTAssertTrue(element(app, "clove.detail.info.sheet").waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.detail.info.preparation").exists)
        element(app, "clove.detail.info.done").tap()
        XCTAssertTrue(
            wait(NSPredicate(format: "exists == false"), element(app, "clove.detail.info.sheet")))

        // Detail Filter anchors beside the button, re-opens after dismissal, and switches filters live.
        let filterButton = element(app, "clove.detail.filter")
        XCTAssertTrue(filterButton.waitForExistence(timeout: 5))
        if let value = filterButton.value as? String, !value.isEmpty {
            XCTAssertEqual(value, "Off")
        }
        filterButton.tap()
        let rejectedRow = filterMenuItem(app, "Rejected")
        XCTAssertTrue(rejectedRow.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(rejectedRow.frame.midX, app.frame.midX)
        XCTAssertGreaterThan(rejectedRow.frame.minY, 40)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), rejectedRow))

        filterButton.tap()
        XCTAssertTrue(rejectedRow.waitForExistence(timeout: 5))
        rejectedRow.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), rejectedRow))
        if let value = filterButton.value as? String, !value.isEmpty {
            XCTAssertEqual(value, "On")
        }
        XCTAssertTrue(waitForLabel("MMQ02679.ARW", fileName))

        // More filters opens cleanly from Detail Filter menu into MetadataFilterSheet.
        filterButton.tap()
        let moreFilters = filterMenuItem(app, "More filters")
        XCTAssertTrue(moreFilters.waitForExistence(timeout: 5))
        moreFilters.tap()
        let metadataSheet = element(app, "clove.grid.metadataFilter.sheet")
        XCTAssertTrue(metadataSheet.waitForExistence(timeout: 5))
        let cameraOption = element(app, "clove.grid.metadataFilter.camera.ILCE-1M2")
        XCTAssertTrue(cameraOption.waitForExistence(timeout: 5))
        cameraOption.tap()
        let summary = element(app, "clove.grid.metadataFilter.summary")
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(waitForLabel("Showing 0 of 36", summary))
        element(app, "clove.grid.metadataFilter.done").tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), metadataSheet))

        // 0 matching photos under combined Rejected + ILCE-1M2 shows empty Detail with Clear filters.
        let emptyDetail = element(app, "clove.detail.empty")
        XCTAssertTrue(emptyDetail.waitForExistence(timeout: 5))
        let clearDetail = element(app, "clove.detail.empty.clearFilters")
        XCTAssertTrue(clearDetail.waitForExistence(timeout: 5))
        clearDetail.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), emptyDetail))
        XCTAssertTrue(fileName.waitForExistence(timeout: 5))
        if let value = filterButton.value as? String, !value.isEmpty {
            XCTAssertEqual(value, "Off")
        }
        XCTAssertTrue(filterButton.isHittable)
    }

    @MainActor
    func testFolderPreparationGroupingSubtitleAndPauseDetails() {
        let activeApp = launchSample(["CLOVE_TEST_LIBRARY_OPENING": "grouping"])
        openLibrary(activeApp)

        let subtitle = element(activeApp, "clove.grid.subtitle")
        XCTAssertTrue(subtitle.waitForExistence(timeout: 5))
        XCTAssertEqual(subtitle.label, "36 photos")
        XCTAssertFalse(activeApp.staticTexts["Finding similar shots…"].exists)

        let prep = element(activeApp, "clove.grid.preparation")
        XCTAssertTrue(prep.waitForExistence(timeout: 5))
        XCTAssertEqual(prep.value as? String, "Finding similar shots, 12 of 24 analyzed")

        prep.tap()
        let details = element(activeApp, "clove.preparation.details")
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertEqual(
            element(activeApp, "clove.preparation.grouping.status").label,
            "12 of 24 analyzed")
        XCTAssertTrue(
            element(activeApp, "clove.preparation.grouping.progress").waitForExistence(timeout: 5))
        activeApp.terminate()

        let pausedApp = launchSample([
            "CLOVE_TEST_LIBRARY_OPENING": "grouping",
            "CLOVE_TEST_LIBRARY_PREPARATION": "waiting_pressure",
        ])
        openLibrary(pausedApp)

        let pausedSubtitle = element(pausedApp, "clove.grid.subtitle")
        XCTAssertTrue(pausedSubtitle.waitForExistence(timeout: 5))
        XCTAssertEqual(pausedSubtitle.label, "36 photos")

        let pausedPrep = element(pausedApp, "clove.grid.preparation")
        XCTAssertTrue(pausedPrep.waitForExistence(timeout: 5))
        XCTAssertEqual(pausedPrep.value as? String, "Paused for memory, 15 of 36 ready")

        pausedPrep.tap()
        XCTAssertTrue(element(pausedApp, "clove.preparation.details").waitForExistence(timeout: 5))
        XCTAssertTrue(element(pausedApp, "clove.preparation.waiting").exists)
        XCTAssertEqual(element(pausedApp, "clove.preparation.grouping.status").label, "Paused")
        XCTAssertTrue(
            element(pausedApp, "clove.preparation.grouping.progress").waitForExistence(timeout: 5))
        pausedApp.terminate()
    }

    @MainActor
    func testCaptureTapPickerReferencesWhenRequested() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CLOVE_CAPTURE_TAP_PICKERS"] == "1")
        defer { XCUIDevice.shared.orientation = .portrait }

        // 1. Design gallery across Light, Dark, and Nord (values 0–5, rejected, disabled, mixed, vertical, all labels).
        let gallery = launchSample(["CLOVE_DESIGN_GALLERY": "1"])
        for (mode, family, theme) in [
            ("light", "default", "light"),
            ("dark", "default", "dark"),
            ("dark", "nord", "nord"),
        ] {
            element(gallery, "clove.design.gallery.mode.\(mode)").tap()
            element(gallery, "clove.design.gallery.family.\(family)").tap()
            let scroll = gallery.scrollViews.firstMatch
            let ratingAnchor = element(gallery, "clove.mark.ratingPicker")
            for _ in 0..<4 where !ratingAnchor.isHittable { scroll.swipeUp() }
            capture("gallery-tap-pickers-rating-\(theme)")
            let labelAnchor = element(gallery, "clove.design.gallery.labelPicker.vertical")
            for _ in 0..<4 where !labelAnchor.isHittable { scroll.swipeUp() }
            capture("gallery-tap-pickers-label-\(theme)")
            for _ in 0..<6
            where !element(gallery, "clove.design.gallery.family.\(family)").isHittable {
                scroll.swipeDown()
            }
        }
        gallery.terminate()

        // 2. Detail + Mixed Batch on real screen (Light, Dark, Portrait & Landscape).
        for theme in ["light", "dark"] {
            let app = launchSample()
            openLibrary(app)
            applyComparisonTheme(theme, app)
            if theme == "light" {
                let rated = element(app, "clove.grid.group.burst-2678")
                rated.press(forDuration: 0.6)
                element(app, "clove.grid.photo.mmq02680").tap()
                element(app, "clove.grid.batch.label").tap()
                XCTAssertTrue(element(app, "clove.grid.batch.labels").waitForExistence(timeout: 5))
                capture("grid-batch-labels-mixed-\(theme)")
                element(app, "clove.grid").coordinate(
                    withNormalizedOffset: CGVector(dx: 0.65, dy: 0.3)
                )
                .tap()
                element(app, "clove.grid.batch.done").tap()
            }
            element(app, "clove.grid.photo.mmq02680").tap()
            if UIDevice.current.userInterfaceIdiom == .phone {
                element(app, "clove.detail.capsule.label").tap()
                XCTAssertTrue(element(app, "clove.detail.labels").waitForExistence(timeout: 5))
                capture("detail-labels-portrait-\(theme)")
                if theme == "light" {
                    XCUIDevice.shared.orientation = .landscapeLeft
                    XCTAssertTrue(element(app, "clove.detail.labels").waitForExistence(timeout: 5))
                    capture("detail-labels-landscape-\(theme)")
                    XCUIDevice.shared.orientation = .portrait
                }
            } else {
                capture("ipad-rail-\(theme)")
            }
            app.terminate()
        }
    }

    @MainActor
    func testPhoneLandscapeGridAndDetailWorkflow() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            throw XCTSkip("Dedicated iPhone landscape workflow")
        }
        let app = launchSample()
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
        XCUIDevice.shared.orientation = .portrait
        openLibrary(app)

        // Portrait -> landscapeLeft in Grid: full safe-area grid, no iPad rail or sidebar toggle.
        XCUIDevice.shared.orientation = .landscapeLeft
        let grid = element(app, "clove.grid")
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        XCTAssertTrue(wait(NSPredicate { _, _ in grid.frame.width > grid.frame.height }, grid))
        XCTAssertFalse(element(app, "clove.detail.gridToggle").exists)

        // Tapping a group stack opens single-photo Group Focus (never Photo Preview) with the
        // dedicated bottom review row and compact inline header pill.
        let groupTile = element(app, "clove.grid.group.burst-2678")
        XCTAssertTrue(groupTile.waitForExistence(timeout: 5))
        groupTile.tap()

        let bottomRow = element(app, "clove.detail.landscapeBottomRow")
        let filmstrip = element(app, "clove.detail.filmstrip")
        let capsule = element(app, "clove.detail.capsule")
        XCTAssertTrue(bottomRow.waitForExistence(timeout: 5))
        XCTAssertTrue(filmstrip.waitForExistence(timeout: 5))
        XCTAssertTrue(capsule.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.detail.gridToggle").exists)
        XCTAssertFalse(element(app, "clove.detail.photoGrid").exists)
        XCTAssertFalse(element(app, "clove.detail.rail").exists)
        XCTAssertLessThanOrEqual(filmstrip.frame.maxX, capsule.frame.minX + 1)

        // Header controls & Group Focus pill coexist without overlapping inside the header.
        let back = element(app, "clove.nav.back")
        let focus = element(app, "clove.detail.focusToggle")
        let fileName = element(app, "clove.detail.fileName")
        let info = element(app, "clove.detail.info")
        let rejectPill = element(app, "clove.detail.rejectUnmarked")
        let filter = element(app, "clove.detail.filter")
        XCTAssertTrue(back.exists)
        XCTAssertTrue(focus.exists)
        XCTAssertTrue(fileName.exists)
        XCTAssertTrue(info.exists)
        XCTAssertTrue(rejectPill.waitForExistence(timeout: 5))
        XCTAssertTrue(filter.exists)
        XCTAssertFalse(element(app, "clove.detail.undo").exists)
        XCTAssertLessThanOrEqual(back.frame.maxX, focus.frame.minX + 1)
        XCTAssertLessThanOrEqual(focus.frame.maxX, info.frame.minX + 1)
        XCTAssertLessThanOrEqual(info.frame.maxX, rejectPill.frame.minX + 1)
        XCTAssertLessThanOrEqual(rejectPill.frame.maxX, filter.frame.minX + 1)

        // Single tap on stage in landscapeLeft hides top nav bar and bottom row, second tap restores cleanly.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), bottomRow))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), back))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), fileName))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), filter))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertTrue(bottomRow.waitForExistence(timeout: 5))
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(fileName.waitForExistence(timeout: 5))
        XCTAssertTrue(info.waitForExistence(timeout: 5))
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.detail.undo").exists)
        XCTAssertGreaterThanOrEqual(back.frame.minX, 0)
        XCTAssertLessThanOrEqual(filter.frame.maxX, app.frame.maxX)

        // Collapse Group Focus via trailing chevron.up -> returns to Timeline & Expand pill in header.
        let foldButton = element(app, "clove.detail.filmstrip.group.fold")
        XCTAssertTrue(foldButton.waitForExistence(timeout: 5))
        foldButton.tap()
        let expandPill = element(app, "clove.detail.expandGroup")
        XCTAssertTrue(expandPill.waitForExistence(timeout: 5))
        expandPill.tap()
        XCTAssertTrue(rejectPill.waitForExistence(timeout: 5))

        // Rotate to landscapeRight -> stays cleanly within safe bounds and horizontal pickers open above.
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertTrue(bottomRow.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(capsule.frame.minX, 0)
        XCTAssertLessThanOrEqual(capsule.frame.maxX, app.frame.maxX)

        element(app, "clove.detail.capsule.rating").tap()
        let stars = element(app, "clove.detail.capsule.stars")
        XCTAssertTrue(stars.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(stars.frame.width, stars.frame.height)
        XCTAssertLessThanOrEqual(stars.frame.maxY, capsule.frame.minY + 1)
        element(app, "clove.detail.capsule.stars.4").tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), stars))

        // Single tap on stage in landscapeRight hides top nav bar and landscapeBottomRow,
        // second tap restores them cleanly within safe bounds.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), bottomRow))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), back))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), fileName))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), filter))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertTrue(bottomRow.waitForExistence(timeout: 5))
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(fileName.waitForExistence(timeout: 5))
        XCTAssertTrue(info.waitForExistence(timeout: 5))
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.detail.undo").exists)
        XCTAssertGreaterThanOrEqual(back.frame.minX, 0)
        XCTAssertLessThanOrEqual(filter.frame.maxX, app.frame.maxX)

        // Rotate back to portrait -> returns to stacked portrait layout and Back exits to Grid.
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), bottomRow))
        XCTAssertTrue(capsule.waitForExistence(timeout: 5))
        XCTAssertTrue(filmstrip.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
    }

    @MainActor
    func testGroupFocusGridPickerListsMembersSelectsAndDismisses() {
        let app = launchSample([
            "CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked",
            "CLOVE_TEST_LIBRARY_OVERFLOW_GROUP": "1",
        ])
        defer { app.terminate() }
        openLibrary(app)

        // Small group (3 members) fits in the filmstrip, so only the 36 pt fold button renders.
        element(app, "clove.grid.group.burst-2678").tap()
        let fileName = element(app, "clove.detail.fileName")
        XCTAssertTrue(waitForLabel("MMQ02678.ARW", fileName))
        XCTAssertTrue(
            element(app, "clove.detail.filmstrip.expandedGroup").waitForExistence(timeout: 5))
        let foldButton = element(app, "clove.detail.filmstrip.group.fold")
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), foldButton))
        XCTAssertEqual(foldButton.frame.width, 36, accuracy: 1)
        XCTAssertEqual(foldButton.frame.height, 36, accuracy: 1)
        XCTAssertFalse(element(app, "clove.detail.filmstrip.group.gridPicker").exists)
        foldButton.tap()
        XCTAssertTrue(
            wait(
                NSPredicate(format: "exists == false"),
                element(app, "clove.detail.filmstrip.expandedGroup")))

        // Timeline must keep the leading grid picker button hidden.
        element(app, "clove.nav.back").tap()
        XCTAssertTrue(element(app, "clove.grid").waitForExistence(timeout: 5))
        element(app, "clove.grid.photo.mmq02695").tap()
        XCTAssertTrue(waitForLabel("MMQ02695.ARW", fileName))
        XCTAssertFalse(element(app, "clove.detail.filmstrip.group.gridPicker").exists)

        // Enter Group Focus on the overflowing burst-2696 (9 members) via the stack & Expand pill.
        let stack = element(app, "clove.detail.filmstrip.group.burst-2696")
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), stack))
        stack.tap()
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", fileName))
        let expandPill = element(app, "clove.detail.expandGroup")
        XCTAssertTrue(expandPill.waitForExistence(timeout: 5))
        expandPill.tap()
        XCTAssertTrue(
            element(app, "clove.detail.filmstrip.expandedGroup").waitForExistence(timeout: 5))

        let gridPickerButton = element(app, "clove.detail.filmstrip.group.gridPicker")
        let firstMember = element(app, "clove.detail.filmstrip.mmq02696")
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), gridPickerButton))
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), foldButton))
        XCTAssertLessThanOrEqual(gridPickerButton.frame.maxX, firstMember.frame.minX + 1)
        XCTAssertGreaterThan(foldButton.frame.minX, firstMember.frame.maxX)
        XCTAssertEqual(gridPickerButton.frame.width, 36, accuracy: 1)
        XCTAssertEqual(gridPickerButton.frame.height, 36, accuracy: 1)
        XCTAssertEqual(gridPickerButton.frame.width, foldButton.frame.width, accuracy: 1)
        XCTAssertEqual(gridPickerButton.frame.height, foldButton.frame.height, accuracy: 1)

        // Open the picker: shows larger 3-column square thumbnails for visible members only.
        gridPickerButton.tap()
        let picker = element(app, "clove.detail.groupPicker")
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "clove.detail.groupPicker.count").waitForExistence(timeout: 5))
        let pick2696 = element(app, "clove.detail.groupPicker.photo.mmq02696")
        let pick2697 = element(app, "clove.detail.groupPicker.photo.mmq02697")
        let pick2698 = element(app, "clove.detail.groupPicker.photo.mmq02698")
        let pick2801 = element(app, "clove.detail.groupPicker.photo.mmq02801")
        let pick2806 = element(app, "clove.detail.groupPicker.photo.mmq02806")
        XCTAssertTrue(pick2696.waitForExistence(timeout: 5))
        XCTAssertTrue(pick2697.exists)
        XCTAssertTrue(pick2698.exists)
        XCTAssertTrue(pick2801.exists)
        XCTAssertTrue(pick2806.exists)
        XCTAssertGreaterThan(pick2696.frame.width, 100)
        XCTAssertEqual(pick2696.frame.width, pick2696.frame.height, accuracy: 2)
        XCTAssertEqual(pick2696.frame.minY, pick2697.frame.minY, accuracy: 2)
        XCTAssertEqual(pick2697.frame.minY, pick2698.frame.minY, accuracy: 2)
        XCTAssertGreaterThan(pick2801.frame.minY, pick2696.frame.maxY)
        XCTAssertFalse(element(app, "clove.detail.groupPicker.photo.mmq02695").exists)
        XCTAssertFalse(element(app, "clove.detail.groupPicker.photo.mmq02699").exists)
        XCTAssertTrue(pick2696.isSelected)
        XCTAssertFalse(pick2698.isSelected)

        let doneButton = element(app, "clove.detail.groupPicker.done")
        if doneButton.exists {
            doneButton.tap()
            XCTAssertTrue(wait(NSPredicate(format: "exists == false"), picker))
            XCTAssertTrue(waitForLabel("MMQ02696.ARW", fileName))
            gridPickerButton.tap()
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
        }

        // Selecting another member jumps to it and dismisses while keeping Group Focus expanded.
        element(app, "clove.detail.groupPicker.photo.mmq02698").tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), picker))
        XCTAssertTrue(waitForLabel("MMQ02698.ARW", fileName))
        XCTAssertTrue(element(app, "clove.detail.filmstrip.expandedGroup").exists)

        // Rate mmq02698 and filter Grid to Unmarked so only visible members appear in the picker.
        rate(4, in: app)
        element(app, "clove.nav.back").tap()
        XCTAssertTrue(element(app, "clove.grid").waitForExistence(timeout: 5))
        element(app, "clove.grid.filter").tap()
        let unmarkedFilter = filterMenuItem(app, "Unmarked")
        XCTAssertTrue(unmarkedFilter.waitForExistence(timeout: 5))
        unmarkedFilter.tap()

        element(app, "clove.grid.group.burst-2696").tap()
        XCTAssertTrue(
            element(app, "clove.detail.filmstrip.expandedGroup").waitForExistence(timeout: 5))
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), gridPickerButton))
        gridPickerButton.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(
            element(app, "clove.detail.groupPicker.photo.mmq02696").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "clove.detail.groupPicker.photo.mmq02697").exists)
        XCTAssertFalse(element(app, "clove.detail.groupPicker.photo.mmq02698").exists)

        element(app, "clove.detail.groupPicker.photo.mmq02697").tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), picker))
        XCTAssertTrue(waitForLabel("MMQ02697.ARW", fileName))
    }

    /// Run on a throwaway iPad with CLOVE_SIM_DEVICE_TYPE; the default iPhone gate skips it.
    @MainActor
    func testCompareFilmstripSelectionStaysOnChallenger() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = launchSample(["CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked"])
        defer { app.terminate() }
        openLibrary(app)

        element(app, "clove.grid.group.burst-2696").tap()
        let compareButton = element(app, "clove.detail.compare")
        XCTAssertTrue(compareButton.waitForExistence(timeout: 5))
        compareButton.tap()

        XCTAssertTrue(element(app, "clove.compare.filmstrip").waitForExistence(timeout: 5))

        let tileA = element(app, "clove.compare.filmstrip.mmq02696")
        let tileB = element(app, "clove.compare.filmstrip.mmq02697")
        let tileC = element(app, "clove.compare.filmstrip.mmq02698")
        XCTAssertTrue(tileA.waitForExistence(timeout: 5))
        XCTAssertTrue(tileB.waitForExistence(timeout: 5))
        XCTAssertFalse(tileA.isSelected)
        XCTAssertTrue(tileB.isSelected)

        // Switching active side to A marks pane A's badge selected while keeping .isSelected on
        // challenger B in the filmstrip and omitting any bottom activeSideBadge.
        element(app, "clove.compare.paneA.header").tap()
        let paneABadge = element(app, "clove.compare.paneA.badge")
        let paneBBadge = element(app, "clove.compare.paneB.badge")
        XCTAssertTrue(wait(NSPredicate(format: "isSelected == true"), paneABadge))
        XCTAssertFalse(paneBBadge.isSelected)
        XCTAssertFalse(element(app, "clove.compare.activeSideBadge").exists)
        XCTAssertFalse(tileA.isSelected)
        XCTAssertTrue(tileB.isSelected)

        // Stepping B moves .isSelected to the new challenger and clears the prior one.
        element(app, "clove.compare.next").tap()
        XCTAssertTrue(tileC.waitForExistence(timeout: 5))
        XCTAssertTrue(wait(NSPredicate(format: "isSelected == true"), tileC))
        XCTAssertFalse(tileB.isSelected)
        XCTAssertFalse(tileA.isSelected)
        XCTAssertFalse(element(app, "clove.compare.undo").exists)
    }

    /// Verifies Compare top-bar Focus toggle, removal of permanent Undo button, and `Cmd+Z` undo
    /// across both iPhone Landscape and iPad.
    @MainActor
    func testCompareFocusToggleAndCommandZUndoWithoutPermanentUndoButton() {
        let app = launchSample()
        defer {
            if UIDevice.current.userInterfaceIdiom == .phone {
                XCUIDevice.shared.orientation = .portrait
            }
            app.terminate()
        }
        openLibrary(app)
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCUIDevice.shared.orientation = .landscapeLeft
        }

        let gridCollection = element(app, "clove.grid").collectionViews.firstMatch
        let targetTile = element(app, "clove.grid.photo.mmq02683")
        for _ in 0..<4 where !(targetTile.exists && targetTile.isHittable) {
            gridCollection.swipeUp()
        }
        XCTAssertTrue(targetTile.waitForExistence(timeout: 5))
        targetTile.tap()

        let compareButton = element(app, "clove.detail.compare")
        XCTAssertTrue(compareButton.waitForExistence(timeout: 5))
        compareButton.tap()

        XCTAssertTrue(element(app, "clove.compare").waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.compare.undo").exists)
        XCTAssertFalse(element(app, "clove.compare.activeSideBadge").exists)
        XCTAssertTrue(element(app, "clove.compare.setAsA").waitForExistence(timeout: 5))

        let paneABadge = element(app, "clove.compare.paneA.badge")
        let paneBBadge = element(app, "clove.compare.paneB.badge")
        XCTAssertTrue(paneABadge.waitForExistence(timeout: 5))
        XCTAssertTrue(paneBBadge.waitForExistence(timeout: 5))
        XCTAssertFalse(paneABadge.isSelected)
        XCTAssertTrue(paneBBadge.isSelected)
        element(app, "clove.compare.paneA.header").tap()
        XCTAssertTrue(wait(NSPredicate(format: "isSelected == true"), paneABadge))
        XCTAssertFalse(paneBBadge.isSelected)
        element(app, "clove.compare.paneB.header").tap()
        XCTAssertTrue(wait(NSPredicate(format: "isSelected == true"), paneBBadge))
        XCTAssertFalse(paneABadge.isSelected)

        let focusToggle = element(app, "clove.compare.focusRegions")
        let syncToggle = element(app, "clove.compare.syncToggle")
        XCTAssertTrue(focusToggle.waitForExistence(timeout: 5))
        XCTAssertTrue(syncToggle.waitForExistence(timeout: 5))
        XCTAssertEqual(focusToggle.frame.width, 44, accuracy: 2)
        XCTAssertEqual(focusToggle.frame.height, 44, accuracy: 2)
        XCTAssertLessThanOrEqual(focusToggle.frame.maxX, syncToggle.frame.minX + 1)
        XCTAssertEqual(focusToggle.value as? String, "On")

        let afOverlay = element(app, "clove.detail.region.af.0")
        XCTAssertTrue(afOverlay.waitForExistence(timeout: 5))

        // Toggle Focus OFF -> overlays disappear without leaving Compare, and state persists back to Detail.
        focusToggle.tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Off"), focusToggle))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), afOverlay))

        element(app, "clove.compare.done").tap()
        let detailFocusToggle = element(app, "clove.detail.focusToggle")
        XCTAssertTrue(detailFocusToggle.waitForExistence(timeout: 5))
        XCTAssertEqual(detailFocusToggle.value as? String, "Off")

        // Re-enter Compare, restore Focus ON, mark active photo, and verify Cmd+Z undoes in place.
        XCTAssertTrue(compareButton.waitForExistence(timeout: 5))
        compareButton.tap()
        XCTAssertTrue(focusToggle.waitForExistence(timeout: 5))
        XCTAssertEqual(focusToggle.value as? String, "Off")
        focusToggle.tap()
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "On"), focusToggle))
        XCTAssertTrue(afOverlay.waitForExistence(timeout: 5))

        let capsule = element(app, "clove.compare.capsule")
        XCTAssertTrue(capsule.waitForExistence(timeout: 5))
        let initialValue = capsule.value as? String
        app.typeKey("3", modifierFlags: [])
        XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "3 stars"), capsule))
        app.typeKey("z", modifierFlags: .command)
        if let initialValue {
            XCTAssertTrue(wait(NSPredicate(format: "value == %@", initialValue), capsule))
        } else {
            XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Unmarked"), capsule))
        }
        XCTAssertTrue(element(app, "clove.compare").exists)
    }

    @MainActor
    func testDetailUndoToastOnFilterHiddenMarkAndNoToastUnderAllFilter() {
        let app = launchSample()
        defer { app.terminate() }
        openLibrary(app)

        // Under the All filter, Detail has no permanent Undo button and marking/clearing in place
        // shows no Undo toast.
        element(app, "clove.grid.photo.mmq02680").tap()
        let preview = element(app, "clove.detail.preview")
        let capsule = element(app, "clove.detail.capsule")
        let fileName = element(app, "clove.detail.fileName")
        XCTAssertTrue(capsule.waitForExistence(timeout: 5))
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        XCTAssertFalse(element(app, "clove.detail.undo").exists)
        XCTAssertFalse(element(app, "clove.duo.undo").exists)

        rate(3, in: app)
        XCTAssertFalse(element(app, "clove.detail.undoToast").exists)
        XCTAssertTrue(waitForLabel("MMQ02682.ARW", fileName))
        preview.swipeRight()
        XCTAssertTrue(waitForLabel("MMQ02680.ARW", fileName))
        XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "3 stars"), capsule))
        rate(3, in: app)
        XCTAssertFalse(element(app, "clove.detail.undoToast").exists)
        XCTAssertTrue(waitForLabel("MMQ02680.ARW", fileName))
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Unmarked"), capsule))

        // Return to Grid, enable the Unmarked filter, and open an unmarked photo.
        element(app, "clove.nav.back").tap()
        let filterButton = element(app, "clove.grid.filter")
        if filterButton.exists {
            filterButton.tap()
            filterMenuItem(app, "Unmarked").tap()
        } else {
            element(app, "clove.sidebar.unmarked").tap()
        }
        element(app, "clove.grid.photo.mmq02680").tap()
        XCTAssertTrue(capsule.waitForExistence(timeout: 5))
        XCTAssertTrue(waitForLabel("MMQ02680.ARW", fileName))

        // Rejecting hides MMQ02680 from the Unmarked filter and shows the transient Undo toast
        // centered above the bottom controls, surviving auto-advance.
        element(app, "clove.detail.capsule.reject").tap()
        let undoToast = element(app, "clove.detail.undoToast")
        XCTAssertTrue(undoToast.waitForExistence(timeout: 5))
        XCTAssertTrue(undoToast.staticTexts["Rejected · hidden by filter"].exists)
        let filmstrip = element(app, "clove.detail.filmstrip")
        if filmstrip.exists {
            XCTAssertLessThanOrEqual(undoToast.frame.maxY, filmstrip.frame.minY)
        } else {
            XCTAssertLessThanOrEqual(undoToast.frame.maxY, capsule.frame.minY)
        }

        // Tapping the toast's Undo button restores MMQ02680 and navigates back to it cleanly.
        let undoAction = element(app, "clove.detail.undoToast.action")
        XCTAssertTrue(undoAction.isHittable)
        undoAction.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), undoToast))
        XCTAssertTrue(waitForLabel("MMQ02680.ARW", fileName))
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Unmarked"), capsule))

        // Manual navigation while a filter-hidden Undo toast is visible dismisses it immediately.
        element(app, "clove.detail.capsule.reject").tap()
        XCTAssertTrue(undoToast.waitForExistence(timeout: 5))
        preview.swipeLeft()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), undoToast))

        // Plural batch Reject N unmarked in Group Focus ("Rejected 2 photos") + Undo.
        element(app, "clove.nav.back").tap()
        if filterButton.exists {
            filterButton.tap()
            filterMenuItem(app, "All").tap()
        } else {
            element(app, "clove.sidebar.all").tap()
        }
        let burst = element(app, "clove.grid.group.burst-2696")
        let gridCollection = app.collectionViews.firstMatch
        for _ in 0..<4 where !(burst.exists && burst.isHittable) {
            gridCollection.swipeUp()
        }
        XCTAssertTrue(burst.waitForExistence(timeout: 5))
        burst.tap()
        XCTAssertTrue(capsule.waitForExistence(timeout: 5))
        rate(4, in: app)
        let pill = element(app, "clove.detail.rejectUnmarked")
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        XCTAssertEqual(pill.label, "Reject 2 unmarked")
        pill.tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), pill))
        XCTAssertTrue(undoToast.waitForExistence(timeout: 5))
        XCTAssertTrue(undoToast.staticTexts["Rejected 2 photos"].exists)
        element(app, "clove.detail.undoToast.action").tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), undoToast))
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        XCTAssertEqual(pill.label, "Reject 2 unmarked")
    }

    @MainActor
    func testDetailAllReviewedToastOnLastMarkAndBackToGrid() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_ONLY_UNMARKED_STEM": "MMQ02680"])
        defer { app.terminate() }
        openLibrary(app)

        element(app, "clove.grid.photo.mmq02680").tap()
        let gridToggle = element(app, "clove.detail.gridToggle")
        if element(app, "clove.detail.photoGrid").waitForExistence(timeout: 1), gridToggle.exists {
            gridToggle.tap()
        }

        let preview = element(app, "clove.detail.preview")
        let capsule = element(app, "clove.detail.capsule")
        XCTAssertTrue(capsule.waitForExistence(timeout: 5))
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))

        rate(4, in: app)

        let toast = element(app, "clove.detail.allReviewedToast")
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "clove.detail.undoToast").exists)
        XCTAssertTrue(toast.staticTexts["All 36 reviewed"].exists)
        XCTAssertEqual(toast.buttons.count, 1)

        let backToGrid = element(app, "clove.detail.allReviewedToast.backToGrid")
        XCTAssertTrue(backToGrid.exists)
        XCTAssertTrue(backToGrid.isHittable)
        XCTAssertEqual(backToGrid.label, "Back to Grid")

        let filmstrip = element(app, "clove.detail.filmstrip")
        if filmstrip.exists {
            XCTAssertLessThanOrEqual(toast.frame.maxY, filmstrip.frame.minY)
        } else {
            XCTAssertLessThanOrEqual(toast.frame.maxY, capsule.frame.minY)
        }

        backToGrid.tap()
        XCTAssertTrue(element(app, "clove.grid").waitForExistence(timeout: 5))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), element(app, "clove.detail")))
    }

    @MainActor
    func testSwipeRatingCollapsedGroupRepresentativeEntersGroupFocus() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked"])
        defer { app.terminate() }
        openLibrary(app)

        element(app, "clove.grid.photo.mmq02695").tap()
        let fileName = element(app, "clove.detail.fileName")
        XCTAssertTrue(waitForLabel("MMQ02695.ARW", fileName))

        let stack = element(app, "clove.detail.filmstrip.group.burst-2696")
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), stack))
        stack.tap()
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", fileName))

        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Loaded"), preview))
        XCTAssertFalse(element(app, "clove.detail.filmstrip.expandedGroup").exists)
        let expandPill = element(app, "clove.detail.expandGroup")
        XCTAssertTrue(expandPill.waitForExistence(timeout: 5))
        let zoomLabel = element(app, "clove.detail.zoom")
        XCTAssertFalse(zoomLabel.label.hasPrefix("Group"))

        // Swipe-rating the collapsed representative unfolds directly into Group Focus, applies the
        // mark, updates the header/filmstrip, surfaces Reject N unmarked, and advances in-group.
        let start = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -130)))

        let expandedStrip = element(app, "clove.detail.filmstrip.expandedGroup")
        XCTAssertTrue(expandedStrip.waitForExistence(timeout: 5))
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), expandPill))
        XCTAssertTrue(
            wait(NSPredicate(format: "label BEGINSWITH %@", "Group · "), zoomLabel),
            "Header did not switch to Group Focus: \(zoomLabel.label)")
        XCTAssertTrue(element(app, "clove.detail.filmstrip.mmq02696").exists)
        XCTAssertTrue(element(app, "clove.detail.filmstrip.mmq02697").exists)
        XCTAssertTrue(element(app, "clove.detail.filmstrip.mmq02698").exists)
        XCTAssertFalse(element(app, "clove.detail.filmstrip.mmq02695").exists)

        let rejectPill = element(app, "clove.detail.rejectUnmarked")
        XCTAssertTrue(rejectPill.waitForExistence(timeout: 5))
        XCTAssertEqual(rejectPill.label, "Reject 2 unmarked")
        XCTAssertTrue(waitForLabel("MMQ02697.ARW", fileName))
        XCTAssertTrue(
            wait(NSPredicate(format: "label BEGINSWITH %@", "Group · 2 / 3"), zoomLabel))

        // Undo reverts the mark on MMQ02696 and stays in Group Focus without collapsing.
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", fileName))
        XCTAssertTrue(expandedStrip.exists)
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), rejectPill))
        XCTAssertTrue(
            wait(NSPredicate(format: "label BEGINSWITH %@", "Group · 1 / 3"), zoomLabel))
        let capsule = element(app, "clove.detail.capsule")
        XCTAssertTrue(wait(NSPredicate(format: "value == %@", "Unmarked"), capsule))
    }

    @MainActor
    func testGroupFocusFilmstripSharpnessAdvisories() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked"])
        defer { app.terminate() }
        openLibrary(app)

        // Open a photo outside burst-2696 first so we observe Timeline state clearly.
        element(app, "clove.grid.photo.mmq02695").tap()
        let fileName = element(app, "clove.detail.fileName")
        XCTAssertTrue(waitForLabel("MMQ02695.ARW", fileName))

        // Timeline stack never exposes relative group sharpness advisories.
        let stack = element(app, "clove.detail.filmstrip.group.burst-2696")
        XCTAssertTrue(wait(NSPredicate(format: "isHittable == true"), stack))
        XCTAssertEqual(stack.value as? String, "Unmarked")

        // Tap twice on the burst-2696 stack to open Representative Photo then enter Group Focus.
        stack.tap()
        XCTAssertTrue(waitForLabel("MMQ02696.ARW", fileName))
        XCTAssertEqual(stack.value as? String, "Unmarked")

        stack.tap()
        let expandedStrip = element(app, "clove.detail.filmstrip.expandedGroup")
        XCTAssertTrue(expandedStrip.waitForExistence(timeout: 5))

        let bestTile = element(app, "clove.detail.filmstrip.mmq02696")
        let neutralTile = element(app, "clove.detail.filmstrip.mmq02697")
        let softTile = element(app, "clove.detail.filmstrip.mmq02698")
        XCTAssertTrue(bestTile.waitForExistence(timeout: 5))
        XCTAssertTrue(neutralTile.waitForExistence(timeout: 5))
        XCTAssertTrue(softTile.waitForExistence(timeout: 5))

        XCTAssertTrue(
            wait(NSPredicate(format: "value == %@", "Unmarked · Sharper in group"), bestTile),
            "Unexpected best tile value: \(String(describing: bestTile.value))")
        XCTAssertEqual(neutralTile.value as? String, "Unmarked")
        XCTAssertTrue(
            wait(NSPredicate(format: "value == %@", "Unmarked · Softer in group"), softTile),
            "Unexpected soft tile value: \(String(describing: softTile.value))")

        // Rejecting the softer member hides its advisory badge/copy; toggling Reject off restores it.
        softTile.tap()
        XCTAssertTrue(waitForLabel("MMQ02698.ARW", fileName))
        let rejectButton = element(app, "clove.detail.capsule.reject")
        XCTAssertTrue(rejectButton.waitForExistence(timeout: 5))
        rejectButton.tap()
        XCTAssertTrue(
            wait(NSPredicate(format: "value == %@", "Rejected"), softTile),
            "Rejected tile must hide sharpness advisory: \(String(describing: softTile.value))")
        XCTAssertEqual(bestTile.value as? String, "Unmarked · Sharper in group")

        softTile.tap()
        XCTAssertTrue(waitForLabel("MMQ02698.ARW", fileName))
        XCTAssertTrue(rejectButton.waitForExistence(timeout: 5))
        rejectButton.tap()
        XCTAssertTrue(
            wait(NSPredicate(format: "value == %@", "Unmarked · Softer in group"), softTile),
            "Clearing Reject did not restore softer tile advisory: \(String(describing: softTile.value))"
        )

        // Folding back to Timeline removes advisories from the stack tile again.
        element(app, "clove.detail.filmstrip.group.fold").tap()
        XCTAssertTrue(wait(NSPredicate(format: "exists == false"), expandedStrip))
        XCTAssertTrue(stack.waitForExistence(timeout: 5))
        XCTAssertEqual(stack.value as? String, "Unmarked")
    }

    @MainActor
    func launchSample(_ environment: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = ["CLOVE_TEST_LIBRARY": "1"].merging(environment) { _, new in new }
        app.launch()
        let root =
            environment["CLOVE_DESIGN_GALLERY"] == "1" ? "clove.design.gallery" : "clove.root"
        XCTAssertTrue(element(app, root).waitForExistence(timeout: 30))
        return app
    }

    @MainActor
    func openLibrary(_ app: XCUIApplication) {
        let open = element(app, "clove.entry.openFolder")
        if open.exists {
            open.tap()
            let detail = element(app, "clove.detail")
            let grid = element(app, "clove.grid")
            let deadline = Date().addingTimeInterval(5)
            while Date() < deadline && !detail.exists && !grid.exists {
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
        }
        if element(app, "clove.detail").exists {
            let back = element(app, "clove.nav.back")
            if back.waitForExistence(timeout: 5) { back.tap() }
        }
        XCTAssertTrue(element(app, "clove.grid").waitForExistence(timeout: 10))
    }

    @MainActor
    func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    func filterMenuItem(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        let predicate = NSPredicate(
            format: "(label == %@ OR label BEGINSWITH %@) AND identifier != %@",
            title, "\(title), ", "clove.grid.metadataFilter.bar.edit")
        return app.collectionViews.buttons.matching(predicate).firstMatch
    }

    @MainActor
    func waitForLabel(
        _ label: String, _ target: XCUIElement, timeout: TimeInterval = 5
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if target.exists && target.label == label {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return target.exists && target.label == label
    }

    /// Opens the marking toolbar's rating ladder and taps a level: the compact toolbar's rating
    /// action is a popover trigger, so tests reach the stars through it (#227).
    @MainActor
    func rate(_ level: Int, toolbar: String = "clove.detail.capsule", in app: XCUIApplication) {
        element(app, "\(toolbar).rating").tap()
        let star = element(app, "\(toolbar).stars.\(level)")
        XCTAssertTrue(star.waitForExistence(timeout: 5), "the rating ladder did not open")
        star.tap()
    }

    /// Drags the filmstrip one viewport towards its end and waits for the scroll to settle, so
    /// the strip's lazy cells materialize as the offset advances and the read that follows sees
    /// the content's real extent, not a programmatic jump's estimate (#237).
    @MainActor
    private func dragStripForward(_ strip: XCUIElement) {
        let start = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        start.press(
            forDuration: 0.05,
            thenDragTo: strip.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)),
            withVelocity: .slow, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 0.3)
    }

    /// Whether a filmstrip cell is on screen and flush with the strip's trailing edge, within
    /// one thumbnail's width: the position the strip's content rests at when it fills its
    /// viewport (#237).
    @MainActor
    private func restsAtTrailingEdge(
        _ cell: XCUIElement, of strip: XCUIElement, trailingEdge: CGFloat? = nil
    ) -> Bool {
        guard cell.exists else { return false }
        let frame = cell.frame
        let edge = trailingEdge ?? strip.frame.maxX
        return frame.maxX <= edge && frame.maxX >= edge - 27 && frame.minX >= strip.frame.minX
    }

    /// Swipes the filmstrip until the thumbnail is on screen, bounded, because a lazy strip does
    /// not build its far entries until they scroll near. `forward` swipes towards the strip's
    /// trailing end; the caller picks the direction from the current photo (#237).
    @MainActor
    func swipeStripUntilHittable(
        _ identifier: String, in app: XCUIApplication, forward: Bool = true
    ) -> XCUIElement {
        let target = element(app, identifier)
        let strip = element(app, "clove.detail.filmstrip")
        for _ in 0..<12 where !target.isHittable {
            if forward {
                strip.swipeLeft(velocity: .fast)
            } else {
                strip.swipeRight(velocity: .fast)
            }
        }
        XCTAssertTrue(target.isHittable, "the strip never brought \(identifier) on screen")
        return target
    }

    @MainActor
    func wait(_ predicate: NSPredicate, _ target: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        // Real async work may already be finished. Read once before starting a predicate timer:
        // under load, that first accessibility snapshot can itself exceed a short deadline.
        if predicate.evaluate(with: target) { return true }
        return XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: predicate, object: target)], timeout: timeout
        )
            == .completed
    }

    @MainActor
    func assertSameFrame(
        _ first: CGRect, _ second: CGRect, _ message: String, accuracy: CGFloat = 0.5
    ) {
        XCTAssertEqual(first.minX, second.minX, accuracy: accuracy, message)
        XCTAssertEqual(first.minY, second.minY, accuracy: accuracy, message)
        XCTAssertEqual(first.width, second.width, accuracy: accuracy, message)
        XCTAssertEqual(first.height, second.height, accuracy: accuracy, message)
    }

    @MainActor
    func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
