import XCTest

extension CloveFlowTests {
    @MainActor
    func testMetadataFilterUpdatesGridAndClearsFromEmptyDetail() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_METADATA_SAMPLES": "1"])
        defer { app.terminate() }
        app.openSampleFolder()
        let sidebar = app.clove("sidebar")
        if sidebar.exists {
            let camera = app.clove("sidebar.camera.ILCE-1M2")
            for _ in 0..<5 where !camera.isHittable { sidebar.swipeUp() }
            camera.tapWhenReady()
        } else {
            app.clove("grid.filter").tapWhenReady()
            app.filterOption("More filters").tapWhenReady()
            app.clove("grid.metadataFilter.camera.ILCE-1M2").tapWhenReady()
            app.clove("grid.metadataFilter.summary").expectLabel("Showing 18 of 36")
            app.clove("grid.metadataFilter.done").tapWhenReady()
        }
        app.clove("grid.metadataFilter.active.camera").expectVisible()
        app.clove("grid.photo.mmq02680").tapWhenReady()
        app.clove("detail.filter").tapWhenReady()
        app.filterOption("Rejected").tapWhenReady()
        app.clove("detail.empty.clearFilters").tapWhenReady()
        app.clove("detail.fileName").expectVisible()
        app.clove("nav.back").tapWhenReady()
        app.clove("grid.subtitle").expectLabel("36 photos")
    }
}
