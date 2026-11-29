import XCTest

final class CloveSmokeTests: XCTestCase {
    @MainActor
    func testMainScreensOpen() {
        continueAfterFailure = false
        let app = launchSample()
        defer { app.terminate() }
        app.openSampleFolder()
        app.clove("grid.photo.mmq02680").tapWhenReady()
        app.clove("detail.fileName").expectLabel("MMQ02680.ARW")
        app.clove("nav.back").tapWhenReady()
        app.clove("grid.more").tapWhenReady()
        app.buttons["Settings"].firstMatch.tapWhenReady()
        app.clove("settings").expectVisible()
        app.clove("nav.back").tapWhenReady()
        app.clove("grid.photo.mmq02680").expectVisible()
    }
}
