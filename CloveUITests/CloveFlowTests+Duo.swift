import UIKit
import XCTest

extension CloveFlowTests {
    /// The cover is the headless Duo's boot pose. Its marking controls live in a separate toolbar.
    @MainActor
    func testDuoCoverToolbarMarkAndPickers() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4")
        let app = launchSample()
        defer { app.terminate() }
        app.openSampleFolder()
        try XCTSkipUnless(
            app.windows.firstMatch.horizontalSizeClass == .compact, "Requires Closed pose")
        attachCoverScreenshot("duo-cover")
        app.clove("grid.group.burst-2678").tapWhenReady()
        app.clove("detail.region.af.0").expectVisible()
        let preview = app.clove("detail.preview")
        preview.doubleTap()
        expectUI("Native zoom centers the AF region") {
            (preview.value as? String)?.contains("centred at 30%, 35%") == true
        }
        preview.doubleTap()
        app.clove("detail.filmstrip.group.fold").tapWhenReady()
        app.clove("detail.filmstrip.mmq02680").tapWhenReady()
        app.clove("duo.capsule.label").tapWhenReady()
        app.clove("duo.labels.green").expectVisible()
        attachCoverScreenshot("duo-cover-labels")
        app.clove("duo.labels.green").tapWhenReady()
        app.clove("duo.capsule.label").expectLabel("Label, Green")
        app.clove("duo.capsule.rating").tapWhenReady()
        app.clove("duo.capsule.stars").expectVisible()
        attachCoverScreenshot("duo-cover-stars")
        app.clove("duo.capsule.stars.3").tapWhenReady()
        app.clove("detail.fileName").expectLabel("MMQ02682.ARW")
    }

    @MainActor
    private func attachCoverScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The inner display requires the Open pose in Device Hub.
    @MainActor
    func testDuoGridPhotoPreviewDockMarkAndFocusView() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4")
        let original = XCUIDevice.shared.orientation
        let app = launchSample(["CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked"])
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = original
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        app.openSampleFolder()
        try XCTSkipUnless(
            app.windows.firstMatch.horizontalSizeClass == .regular, "Requires Open pose")
        app.clove("grid.group.burst-2678").tapWhenReady()
        app.clove("duo.focus").expectVisible()
        app.clove("detail.gridToggle").tapWhenReady()
        app.clove("duo.photoPreview").expectVisible()
        app.clove("grid.photo.mmq02679").tapWhenReady()
        app.clove("detail.fileName").expectLabel("MMQ02679.ARW")

        XCUIDevice.shared.orientation = .portrait
        app.clove("duo.focus").expectVisible()
        XCTAssertFalse(app.clove("detail.gridToggle").exists)
        XCTAssertFalse(app.clove("detail.compare").exists)
        XCTAssertFalse(app.clove("grid.moveRejects").exists)
        XCTAssertEqual(app.buttons.matching(identifier: "clove.detail.focusToggle").count, 1)
        app.clove("duo.capsule.label").tapWhenReady()
        app.clove("duo.labels.green").tapWhenReady()

        XCUIDevice.shared.orientation = .landscapeLeft
        app.clove("duo.photoPreview").expectVisible()
        app.clove("detail.gridToggle").tapWhenReady()
        app.clove("detail.filmstrip.expandedGroup").expectVisible()
        app.clove("duo.capsule.label").expectLabel("Label, Green")
        app.clove("detail.fileName").expectLabel("MMQ02679.ARW")
    }
}
