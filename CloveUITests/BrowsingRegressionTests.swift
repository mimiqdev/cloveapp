import XCTest

extension CloveFlowTests {
    @MainActor
    func testSystemAppearanceTracksDeviceWhileGalleryForcesLight() {
        let app = launchSample(["CLOVE_DESIGN_GALLERY": "1"])
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        defer {
            settings.terminate()
            app.terminate()
        }
        let system = app.clove("design.gallery.mode.system")
        system.expectVisible()
        let original = system.value as? String == "Dark" ? "Dark" : "Light"
        let alternate = original == "Light" ? "Dark" : "Light"

        // XCUIDevice.appearance can leave the application's scene unchanged on headless iOS.
        settings.launch()
        let display = settings.descendants(matching: .any).matching(
            NSPredicate(format: "label IN %@", ["Appearance", "Display & Brightness"])
        ).firstMatch
        for _ in 0..<4 where !display.isHittable { settings.swipeUp() }
        display.tapWhenReady()
        for style in [alternate, original] {
            settings.activate()
            settings.descendants(matching: .any).matching(NSPredicate(format: "label == %@", style))
                .firstMatch.tapWhenReady()
            app.activate()
            expectUI("Gallery's System button reports \(style) under the Light override") {
                system.value as? String == style
            }
        }
    }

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
