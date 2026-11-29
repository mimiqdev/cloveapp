import XCTest

extension CloveFlowTests {
    @MainActor
    func testLanguageChangeReachesGridAndPhotoInfo() {
        let app = launchSample()
        defer { app.terminate() }
        app.clove("nav.settings").tapWhenReady()
        app.clove("settings.category.language").tapWhenReady()
        app.clove("settings.language.simplifiedChinese").tapWhenReady()
        app.clove("settings.language.system").expectLabel("跟随系统")
        if !app.clove("nav.back").exists {
            app.navigationBars.buttons.firstMatch.tapWhenReady()
        }
        app.clove("nav.back").tapWhenReady()
        app.openSampleFolder()
        app.clove("grid.moveRejects").expectLabel("整理淘汰片")
        app.clove("grid.photo.mmq02680").tapWhenReady()
        app.clove("detail.info").tapWhenReady()
        app.clove("detail.info.done").expectLabel("完成")
        app.staticTexts["文件"].expectVisible()
    }
}
