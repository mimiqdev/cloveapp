import XCTest

extension CloveFlowTests {
    @MainActor
    func testBatchRenameReordersAndOpensRenamedPhoto() {
        let app = launchSample(["CLOVE_TEST_LIBRARY_KEEP_TOAST": "1"])
        defer { app.terminate() }
        app.openSampleFolder()
        app.clove("grid.group.burst-2678").press(forDuration: 0.7)
        app.clove("grid.batch.count").expectLabel("1 selected")
        for stem in ["mmq02679", "mmq02680"] {
            app.clove("grid.photo.\(stem)").tapWhenReady()
        }
        app.clove("grid.batch.actions").tapWhenReady()
        app.clove("grid.batch.rename").tapWhenReady()
        let third = app.clove("rename.tile.mmq02680")
        let first = app.clove("rename.tile.mmq02678")
        third.expectVisible()
        third.press(forDuration: 0.7, thenDragTo: first)
        expectUI("The dragged photo leads the rename order") {
            third.value as? String == "Position 1 of 3"
        }
        third.tapWhenReady()
        app.clove("rename.viewer.name").expectLabel("MMQ02680.ARW")
        let preview = app.clove("rename.viewer.preview")
        preview.doubleTap()
        expectUI("Rename viewer reaches native zoom") { preview.value as? String == "Zoomed" }
        preview.doubleTap()
        expectUI("Rename viewer returns to fit") { preview.value as? String == "Fit" }
        preview.swipeLeft()
        app.clove("rename.viewer.name").expectLabel("MMQ02678.ARW")
        app.clove("nav.back").tapWhenReady()
        app.clove("rename.next").tapWhenReady()
        let prefix = app.textFields["clove.rename.prefix"]
        prefix.tapWhenReady()
        prefix.typeText("Test_")
        app.staticTexts["Rename 3 photos"].tapWhenReady()
        app.clove("rename.confirm").tapWhenReady()
        app.staticTexts["Renamed 3 photos"].expectVisible()
        let renamed = app.clove("grid.photo.test_001")
        if !renamed.isHittable { app.clove("grid").collectionViews.firstMatch.swipeDown() }
        renamed.tapWhenReady()
        app.clove("detail.fileName").expectLabel("Test_001.ARW")
    }
}
