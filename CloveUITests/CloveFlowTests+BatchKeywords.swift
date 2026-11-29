import XCTest

extension CloveFlowTests {
    @MainActor
    func testBatchKeywordsAppearInPhotoInfo() {
        let app = launchSample()
        defer { app.terminate() }
        app.openSampleFolder()
        app.clove("grid.photo.mmq02680").press(forDuration: 0.7)
        app.clove("grid.batch.count").expectLabel("1 selected")
        app.clove("grid.photo.mmq02681").tapWhenReady()
        app.clove("grid.batch.count").expectLabel("2 selected")
        app.clove("grid.batch.actions").tapWhenReady()
        app.clove("grid.batch.keywords").tapWhenReady()
        let input = app.textFields["clove.keywords.input"]
        input.tapWhenReady()
        input.typeText("Harbour, Dawn")
        app.clove("keywords.apply").tapWhenReady()
        app.clove("grid.batch.done").tapWhenReady()
        app.clove("grid.photo.mmq02680").tapWhenReady()
        app.clove("detail.info").tapWhenReady()
        let row = app.clove("detail.info.keywords")
        row.expectVisible()
        XCTAssertTrue(row.label.contains("Harbour"))
        XCTAssertTrue(row.label.contains("Dawn"))
    }
}
