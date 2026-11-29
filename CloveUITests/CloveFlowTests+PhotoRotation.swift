import UIKit
import XCTest

extension CloveFlowTests {
    @MainActor
    func testDetailAndGridBatchRotationWithFocusTrackingAndUndo() {
        let app = launchSample()
        defer { app.terminate() }
        openLibrary(app)

        // Open Burst 2678 representative (MMQ02678.ARW), which has a top-left AF region overlay.
        let stack = element(app, "clove.grid.group.burst-2678")
        if stack.waitForExistence(timeout: 5) {
            stack.tap()
        } else {
            let photo = element(app, "clove.grid.photo.mmq02678")
            XCTAssertTrue(photo.waitForExistence(timeout: 5))
            photo.tap()
        }

        let detail = element(app, "clove.detail")
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        let fileName = element(app, "clove.detail.fileName")
        XCTAssertTrue(waitForLabel("MMQ02678.ARW", fileName))

        let preview = element(app, "clove.detail.preview")
        XCTAssertTrue(wait(NSPredicate(format: "value CONTAINS %@", "Loaded"), preview))
        let afRegion = element(app, "clove.detail.region.af.0")
        XCTAssertTrue(afRegion.waitForExistence(timeout: 5))
        let previewMidX = preview.frame.midX
        XCTAssertLessThan(afRegion.frame.midX, previewMidX)

        // 1. Detail More menu -> Rotate Right moves AF region across center without auto-advance.
        let more = element(app, "clove.detail.more")
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        let rotateRight = element(app, "clove.detail.rotateRight")
        let rotateLeft = element(app, "clove.detail.rotateLeft")
        XCTAssertTrue(rotateRight.waitForExistence(timeout: 5))
        XCTAssertTrue(rotateRight.isEnabled)
        XCTAssertTrue(rotateLeft.isEnabled)
        rotateRight.tap()

        XCTAssertTrue(
            waitForFrameCondition(afRegion, timeout: 5) { $0.midX > previewMidX },
            "Expected Rotate Right to move top-left AF box into the right half")
        XCTAssertTrue(waitForLabel("MMQ02678.ARW", fileName))

        // 2. Detail More menu -> Rotate Left restores original orientation.
        more.tap()
        XCTAssertTrue(rotateLeft.waitForExistence(timeout: 5))
        rotateLeft.tap()
        XCTAssertTrue(
            waitForFrameCondition(afRegion, timeout: 5) { $0.midX < previewMidX },
            "Expected Rotate Left to restore top-left AF box")

        // 3. Hardware keyboard Cmd+] rotates CW and Cmd+Z undoes back to original orientation.
        app.typeKey("]", modifierFlags: .command)
        XCTAssertTrue(
            waitForFrameCondition(afRegion, timeout: 5) { $0.midX > previewMidX },
            "Expected Cmd+] to rotate right")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(
            waitForFrameCondition(afRegion, timeout: 5) { $0.midX < previewMidX },
            "Expected Cmd+Z to undo rotation")
        XCTAssertTrue(waitForLabel("MMQ02678.ARW", fileName))

        // 4. Grid multi-select batch Rotate Right updates the selected group photo for Detail.
        element(app, "clove.nav.back").tap()
        XCTAssertTrue(element(app, "clove.grid").waitForExistence(timeout: 5))
        element(app, "clove.grid.more").tap()
        let selectItem = app.buttons["Select"]
        XCTAssertTrue(selectItem.waitForExistence(timeout: 5))
        selectItem.tap()

        let member2678 = element(app, "clove.grid.photo.mmq02678")
        XCTAssertTrue(member2678.waitForExistence(timeout: 5))
        member2678.tap()
        let standalone2680 = element(app, "clove.grid.photo.mmq02680")
        XCTAssertTrue(standalone2680.waitForExistence(timeout: 5))
        standalone2680.tap()

        let actions = element(app, "clove.grid.batch.actions")
        XCTAssertTrue(actions.waitForExistence(timeout: 5))
        XCTAssertTrue(actions.isEnabled)
        actions.tap()
        let batchRotateRight = element(app, "clove.grid.batch.rotateRight")
        let batchRotateLeft = element(app, "clove.grid.batch.rotateLeft")
        XCTAssertTrue(batchRotateRight.waitForExistence(timeout: 5))
        XCTAssertTrue(batchRotateRight.isEnabled)
        XCTAssertTrue(batchRotateLeft.isEnabled)
        batchRotateRight.tap()

        element(app, "clove.grid.batch.done").tap()
        if stack.waitForExistence(timeout: 5) {
            stack.tap()
        } else {
            member2678.tap()
        }
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        let reopenedAF = element(app, "clove.detail.region.af.0")
        XCTAssertTrue(reopenedAF.waitForExistence(timeout: 5))
        let reopenedPreview = element(app, "clove.detail.preview")
        XCTAssertTrue(
            waitForFrameCondition(reopenedAF, timeout: 5) { $0.midX > reopenedPreview.frame.midX },
            "Expected Grid batch rotation to reflect in reopened Detail view")
    }

    @MainActor
    private func waitForFrameCondition(
        _ target: XCUIElement,
        timeout: TimeInterval,
        predicate: (CGRect) -> Bool
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let frame = target.frame
            if !frame.isEmpty && predicate(frame) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return !target.frame.isEmpty && predicate(target.frame)
    }
}
