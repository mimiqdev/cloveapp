import XCTest

extension CloveFlowTests {
    @MainActor
    func testRotateFromDetailAndBatchMenu() {
        let app = launchSample()
        defer { app.terminate() }
        app.openSampleFolder()
        let stack = app.clove("grid.group.burst-2678")
        stack.tapWhenReady()
        let region = app.clove("detail.region.af.0")
        let preview = app.clove("detail.preview")
        region.expectVisible()
        XCTAssertLessThan(region.frame.midX, preview.frame.midX)
        app.clove("detail.more").tapWhenReady()
        app.clove("detail.rotateRight").tapWhenReady()
        expectUI("Rotate Right moves the AF box to the right") {
            region.exists && region.frame.midX > preview.frame.midX
        }
        app.clove("detail.fileName").expectLabel("MMQ02678.ARW")
        app.clove("nav.back").tapWhenReady()
        app.beginSelection()
        app.clove("grid.photo.mmq02678").tapWhenReady()
        app.clove("grid.photo.mmq02680").tapWhenReady()
        app.clove("grid.batch.actions").tapWhenReady()
        app.clove("grid.batch.rotateLeft").tapWhenReady()
        app.clove("grid.batch.done").tapWhenReady()
        stack.tapWhenReady()
        expectUI("Batch Rotate Left restores the AF box on the reopened photo") {
            region.exists && region.frame.midX < preview.frame.midX
        }
    }
}
