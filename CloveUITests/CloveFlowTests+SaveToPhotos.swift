import XCTest

extension CloveFlowTests {
    @MainActor
    func testSaveMixedSelectionToPhotos() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_KEEP_TOAST": "1"])
        defer { app.terminate() }
        app.openSampleFolder()
        app.beginSelection()
        app.clove("grid.photo.mmq02678").tapWhenReady()
        app.clove("grid.photo.mmq02680").tapWhenReady()
        app.clove("grid.batch.actions").tapWhenReady()
        app.clove("grid.batch.saveToPhotos").tapWhenReady()
        let confirm = app.alerts["Save 1 photo to Photos?"].buttons["clove.photos.confirm.save"]
        confirm.tapWhenReady()
        app.clove("photos.toast").staticTexts["Saved 1 photo to Photos · 1 RAW skipped"]
            .expectVisible()
        app.clove("grid.batch.count").expectLabel("2 selected")
    }
}
