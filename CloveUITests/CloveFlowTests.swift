import UIKit
import XCTest

final class CloveFlowTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    @MainActor
    func testGroupFocusFilmstripSharpnessAdvisories() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked"])
        defer { app.terminate() }
        app.openSampleFolder()
        app.clove("grid.photo.mmq02695").tapWhenReady()
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.clove("detail.gridToggle").tapWhenReady()
        }
        let name = app.clove("detail.fileName")
        name.expectLabel("MMQ02695.ARW")
        let stack = app.clove("detail.filmstrip.group.burst-2696")
        expectUI("Timeline stack has no advisory") { stack.value as? String == "Unmarked" }
        stack.tapWhenReady()
        name.expectLabel("MMQ02696.ARW")
        XCTAssertEqual(stack.value as? String, "Unmarked")
        stack.tapWhenReady()

        let best = app.clove("detail.filmstrip.mmq02696")
        let soft = app.clove("detail.filmstrip.mmq02698")
        expectUI("Default-OFF hides sharper advisory") { best.value as? String == "Unmarked" }
        XCTAssertEqual(app.clove("detail.filmstrip.mmq02697").value as? String, "Unmarked")
        XCTAssertEqual(soft.value as? String, "Unmarked")

        app.clove("nav.back").tapWhenReady()
        app.clove("grid.more").tapWhenReady()
        app.buttons["Settings"].firstMatch.tapWhenReady()
        app.clove("settings.category.browsing").tapWhenReady()
        let hintsToggle = app.switches["clove.settings.groupSharpnessHintsEnabled"]
        expectUI("Group sharpness hints defaults to OFF") {
            hintsToggle.exists && hintsToggle.isHittable && (hintsToggle.value as? String) == "0"
        }
        let nestedSwitch = hintsToggle.switches.firstMatch
        if nestedSwitch.exists {
            nestedSwitch.tapWhenReady()
        } else {
            let width = max(1, hintsToggle.frame.width)
            let dx = max(0.85, (width - 40) / width)
            hintsToggle.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: 0.5)).tap()
        }
        expectUI("Group sharpness hints toggles ON") { (hintsToggle.value as? String) == "1" }
        if !app.clove("nav.back").exists {
            app.navigationBars.buttons.firstMatch.tapWhenReady()
        }
        app.clove("nav.back").tapWhenReady()

        app.clove("grid.photo.mmq02695").tapWhenReady()
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.clove("detail.gridToggle").tapWhenReady()
        }
        name.expectLabel("MMQ02695.ARW")
        stack.tapWhenReady()
        name.expectLabel("MMQ02696.ARW")
        stack.tapWhenReady()

        let softer = "Unmarked · Softer in group"
        let sharper = "Unmarked · Sharper in group"
        expectUI("Sharper member receives its advisory") { best.value as? String == sharper }
        XCTAssertEqual(app.clove("detail.filmstrip.mmq02697").value as? String, "Unmarked")
        expectUI("Softer member receives its advisory") { soft.value as? String == softer }
        let reject = app.clove("detail.capsule.reject")
        soft.tapWhenReady()
        name.expectLabel("MMQ02698.ARW")
        reject.tapWhenReady()
        expectUI("Reject hides the member advisory") { soft.value as? String == "Rejected" }
        XCTAssertEqual(best.value as? String, sharper)
        soft.tapWhenReady()
        name.expectLabel("MMQ02698.ARW")
        reject.tapWhenReady()
        expectUI("Unmark restores the member advisory") { soft.value as? String == softer }
        app.clove("detail.filmstrip.group.fold").tapWhenReady()
        expectUI("Fold returns to the timeline stack") { stack.value as? String == "Unmarked" }
    }

    @MainActor
    func testSwipeRatingExpandsStackAndFinishesGroup() {
        let app = launchSample([
            "CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked",
            "CLOVE_TEST_LIBRARY_KEEP_TOAST": "1",
        ])
        defer { app.terminate() }
        app.openSampleFolder()
        app.clove("grid.photo.mmq02695").tapWhenReady()
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.clove("detail.gridToggle").tapWhenReady()
        }
        app.clove("detail.filmstrip.group.burst-2696").tapWhenReady()
        app.clove("detail.fileName").expectLabel("MMQ02696.ARW")
        app.clove("detail.expandGroup").expectVisible()
        let preview = app.clove("detail.preview")
        let start = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -130)))
        app.clove("detail.fileName").expectLabel("MMQ02697.ARW")
        let finish = app.clove("detail.rejectUnmarked")
        finish.expectLabel("Reject 2 unmarked")
        finish.tapWhenReady()
        app.clove("detail.undoToast.action").tapWhenReady()
        finish.expectLabel("Reject 2 unmarked")
    }

    @MainActor
    func testFilteredRejectAndUndoRestoresCurrentPhoto() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_KEEP_TOAST": "1"])
        defer { app.terminate() }
        app.openSampleFolder()
        if app.clove("sidebar.unmarked").exists {
            app.clove("sidebar.unmarked").tapWhenReady()
        } else {
            app.clove("grid.filter").tapWhenReady()
            app.filterOption("Unmarked").tapWhenReady()
        }
        app.clove("grid.photo.mmq02680").tapWhenReady()
        app.clove("detail.capsule.reject").tapWhenReady()
        app.clove("detail.undoToast.action").tapWhenReady()
        app.clove("detail.fileName").expectLabel("MMQ02680.ARW")
        XCTAssertEqual(app.clove("detail.capsule").value as? String, "Unmarked")
        app.clove("nav.back").tapWhenReady()
        app.clove("grid.photo.mmq02680").expectVisible()
    }

    @MainActor
    func testInspectAtNativeZoomThenRateAndAdvance() {
        let app = launchSample()
        defer { app.terminate() }
        app.openSampleFolder()
        app.clove("grid.photo.mmq02680").tapWhenReady()
        let preview = app.clove("detail.preview")
        expectUI("The preview is loaded") { preview.value as? String == "Loaded" }
        preview.doubleTap()
        let zoom = app.clove("detail.zoom")
        expectUI("Double tap opens native zoom") { zoom.label.hasSuffix("100%") }
        app.clove("detail.capsule.rating").tapWhenReady()
        app.clove("detail.capsule.stars.4").tapWhenReady()
        let name = app.clove("detail.fileName")
        name.expectLabel("MMQ02682.ARW")
        preview.swipeRight()
        name.expectLabel("MMQ02680.ARW")
        XCTAssertEqual(app.clove("detail.capsule").value as? String, "4 stars")
    }

    @MainActor
    func testGroupPickerJumpsToMemberThenFoldsToTimeline() throws {
        try XCTSkipUnless(
            UIDevice.current.userInterfaceIdiom == .phone,
            "Nine-photo overflow fixture fits without overflowing on landscape iPad"
        )
        let app = launchSample([
            "CLOVE_TEST_LIBRARY_GROUP_STATE": "unmarked", "CLOVE_TEST_LIBRARY_OVERFLOW_GROUP": "1",
        ])
        defer { app.terminate() }
        app.openSampleFolder()
        let lastCell = app.clove("grid.photo.mmq02713")
        XCTAssertFalse(lastCell.isHittable)
        app.clove("grid.group.burst-2696").tapWhenReady()
        app.clove("detail.filmstrip.group.gridPicker").tapWhenReady()
        app.clove("detail.groupPicker.photo.mmq02806").tapWhenReady()
        app.clove("detail.fileName").expectLabel("MMQ02806.ARW")
        let member = app.clove("detail.filmstrip.mmq02806")
        expectUI("Filmstrip scrolls to the chosen group member") { member.isHittable }
        let center = member.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: 0, dy: -80)))
        app.clove("detail.fileName").expectLabel("MMQ02696.ARW")
        app.clove("detail.preview").swipeLeft()
        app.clove("detail.fileName").expectLabel("MMQ02699.ARW")

        let lastSlot = app.clove("detail.filmstrip.mmq02713")
        for _ in 0..<5 where !lastSlot.isHittable {
            app.clove("detail.filmstrip.timeline").swipeLeft()
        }
        lastSlot.tapWhenReady()
        app.clove("detail.fileName").expectLabel("MMQ02713.ARW")
        app.clove("nav.back").tapWhenReady()
        expectUI("Back reveals the selected photo in the grid") { lastCell.isHittable }
    }

    @MainActor
    func testMoveRejectsReportsFileLeftInPlace() {
        let app = launchSample([
            "CLOVE_TEST_LIBRARY_MOVE_FAIL_STEM_SUFFIX": "5", "CLOVE_TEST_LIBRARY_KEEP_TOAST": "1",
        ])
        defer { app.terminate() }
        app.openSampleFolder()
        app.clove("grid.moveRejects").tapWhenReady()
        app.clove("moves.confirmation").expectLabel("Move 2 rejected photos")
        app.clove("moves.confirm").tapWhenReady()
        app.staticTexts["Moved 1 to _Rejected"].firstMatch.expectVisible()
        app.clove("moves.toast.action").tapWhenReady()
        app.clove("moves.details.row.mmq02685").expectVisible()
        app.clove("moves.details.done").tapWhenReady()
        XCTAssertTrue(app.clove("grid.photo.mmq02685").label.contains("Rejected"))
    }

    @MainActor
    func testDisconnectDuringMarkShowsLossInDetailAndGrid() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_DISCONNECT_ON_WRITE": "1"])
        defer { app.terminate() }
        app.openSampleFolder()
        app.clove("grid.photo.mmq02680").tapWhenReady()
        app.clove("detail.capsule.label").tapWhenReady()
        app.clove("detail.labels.red").tapWhenReady()
        app.clove("detail.saveState").expectLabel("Not connected")
        XCTAssertFalse(app.clove("detail.capsule.label").isEnabled)
        app.clove("nav.back").tapWhenReady()
        app.clove("grid.saveState").expectLabel("Not connected")
        XCTAssertFalse(app.clove("grid.photo.mmq02680").label.contains("Red"))
    }

    @MainActor
    func testFolderPreparationFromInfoThenContinueReview() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_PREPARATION": "preparing"])
        defer { app.terminate() }
        app.openSampleFolder()
        app.clove("grid.preparation").expectVisible()
        app.clove("grid.photo.mmq02680").tapWhenReady()
        app.clove("detail.info").tapWhenReady()
        app.clove("detail.info.preparation").tapWhenReady()
        app.clove("preparation.summary").expectLabel("15 photos ready for both")
        app.clove("preparation.done").tapWhenReady()
        app.clove("detail.capsule.reject").tapWhenReady()
        app.clove("detail.fileName").expectLabel("MMQ02682.ARW")
    }

    @MainActor
    func testLandscapeCompareChangesActivePaneAndReturnsToDetail() {
        let orientation = XCUIDevice.shared.orientation
        let app = launchSample()
        defer {
            XCUIDevice.shared.orientation = orientation
            app.terminate()
        }
        app.openSampleFolder()
        app.clove("grid.photo.mmq02683").tapWhenReady()
        app.clove("detail.fileName").expectLabel("MMQ02683.ARW")
        XCUIDevice.shared.orientation = .landscapeLeft
        app.clove("detail.compare").tapWhenReady()
        app.clove("compare.paneA.header").tapWhenReady()
        let active = app.clove("compare.paneA.badge")
        expectUI("Pane A becomes active") { active.isSelected }
        app.clove("compare.focusRegions").tapWhenReady()
        app.clove("compare.done").tapWhenReady()
        let focus = app.clove("detail.focusToggle")
        expectUI("The focus overlay stays off in Detail") {
            focus.exists && focus.value as? String == "Off"
        }
    }
}
