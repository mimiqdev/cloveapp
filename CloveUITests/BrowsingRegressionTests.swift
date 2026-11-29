import XCTest

/// Restores the original browsing safety net, adapted only to the designed controls and glyphs.
extension CloveFlowTests {
    /// The Appearance setting keeps independent mode and family choices across a relaunch and
    /// preserves each axis when the other changes.
    ///
    /// This launch uses the app's own settings storage rather than the sample library, because
    /// the check is that the next launch reads what this one stored. The teardown puts System +
    /// Default back on, so other tests see the default appearance.
    @MainActor @objc
    func testAppearanceChoicePersistsAcrossLaunches() {
        addTeardownBlock { @MainActor in
            Self.restoreAppearance()
        }

        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(
            element(in: app, "clove.root").waitForExistence(timeout: 30),
            "The Clove root view did not appear")
        openSettings(in: app)
        openSettingsCategory("clove.settings.category.appearance", in: app)
        _ = scrollToSettingsControl(
            "clove.settings.appearance.mode.system", in: app, scrollsUp: false)

        XCTAssertTrue(
            element(in: app, "clove.settings.section.appearance").exists,
            "Settings had no APPEARANCE section header")
        XCTAssertTrue(
            element(in: app, "clove.settings.section.theme").exists,
            "Settings had no THEME section header")

        let systemRow = element(in: app, "clove.settings.appearance.mode.system")
        XCTAssertTrue(systemRow.exists, "Settings had no System appearance mode row")
        XCTAssertTrue(systemRow.isSelected, "System mode did not start selected")
        XCTAssertTrue(
            app.buttons["clove.settings.appearance.family.default"].isSelected,
            "Default family did not start selected")

        // Choosing a non-default family preserves System mode.
        let catppuccin = scrollToSettingsControl(
            "clove.settings.appearance.family.catppuccin", in: app)
        XCTAssertTrue(catppuccin.exists, "The theme picker had no Catppuccin tile")
        catppuccin.tap()
        XCTAssertTrue(catppuccin.isSelected, "Catppuccin did not become selected")
        XCTAssertTrue(
            systemRow.isSelected,
            "Selecting a non-default family unexpectedly changed System mode")

        // Changing mode preserves the chosen family.
        setAppearanceMode(in: app, to: "Dark")
        XCTAssertTrue(
            catppuccin.isSelected,
            "Changing mode unexpectedly reset the selected family")

        app.terminate()
        app.launch()

        XCTAssertTrue(
            element(in: app, "clove.root").waitForExistence(timeout: 30),
            "The relaunched Clove did not appear")
        openSettings(in: app)
        let appearanceRow = element(in: app, "clove.settings.category.appearance")
        if appearanceRow.exists, let summary = appearanceRow.value as? String, !summary.isEmpty {
            XCTAssertEqual(summary, "Dark · Catppuccin")
        }
        openSettingsCategory("clove.settings.category.appearance", in: app)
        let relaunchedDark = element(in: app, "clove.settings.appearance.mode.dark")
        XCTAssertTrue(
            relaunchedDark.waitForExistence(timeout: 5) && relaunchedDark.isSelected,
            "The relaunch lost the Dark mode")
        XCTAssertTrue(
            app.buttons["clove.settings.appearance.family.catppuccin"].isSelected,
            "The relaunch lost the Catppuccin family")
    }

    /// System mode + a non-default family stays on System + that family across live system
    /// appearance transitions without falling back to Default, while explicit Light/Dark modes
    /// ignore system appearance transitions, and Reset restores System · Default.
    @MainActor
    func testSystemModeWithNonDefaultFamilyTracksSystemAppearance() throws {
        let initialDeviceAppearance = XCUIDevice.shared.appearance
        addTeardownBlock { @MainActor in
            XCUIDevice.shared.appearance = initialDeviceAppearance
            Self.restoreAppearance()
        }

        XCUIDevice.shared.appearance = .light
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(
            element(in: app, "clove.root").waitForExistence(timeout: 30),
            "The Clove root view did not appear")
        openSettings(in: app)
        let appearanceRow = element(in: app, "clove.settings.category.appearance")
        if appearanceRow.exists, let summary = appearanceRow.value as? String, !summary.isEmpty {
            XCTAssertEqual(summary, "System · Default")
        }
        openSettingsCategory("clove.settings.category.appearance", in: app)

        let nord = scrollToSettingsControl("clove.settings.appearance.family.nord", in: app)
        XCTAssertTrue(nord.waitForExistence(timeout: 5), "Nord family tile missing")
        nord.tap()
        XCTAssertTrue(nord.isSelected)
        let systemRow = scrollToSettingsControl(
            "clove.settings.appearance.mode.system", in: app, scrollsUp: false)
        XCTAssertTrue(systemRow.isSelected)

        // Headless iOS 27.x simulators ignore runtime `XCUIDevice.shared.appearance = .dark`; live
        // System-mode transitions are covered by `SettingsAdaptiveTests.rootViewTracksSceneAppearanceChangesWithNordAndSystemMode`.
        let systemLightLuminance = try XCTUnwrap(
            Self.averageLuminance(of: systemRow.screenshot().image))
        XCTAssertGreaterThan(
            systemLightLuminance, 0.5,
            "System + Nord did not render light under Light device appearance")
        XCTAssertTrue(systemRow.isSelected)
        XCTAssertTrue(nord.isSelected)

        // Explicit Light and Dark modes render the chosen Nord palette and keep Nord selected.
        setAppearanceMode(in: app, to: "Light")
        XCTAssertTrue(
            wait(
                NSPredicate { _, _ in
                    (Self.averageLuminance(of: systemRow.screenshot().image) ?? 0.0) > 0.5
                },
                systemRow,
                timeout: 5),
            "Explicit Light + Nord did not render light")
        XCTAssertTrue(element(in: app, "clove.settings.appearance.mode.light").isSelected)
        XCTAssertTrue(nord.isSelected)

        setAppearanceMode(in: app, to: "Dark")
        XCTAssertTrue(
            wait(
                NSPredicate { _, _ in
                    (Self.averageLuminance(of: systemRow.screenshot().image) ?? 1.0) < 0.5
                },
                systemRow,
                timeout: 5),
            "Explicit Dark + Nord did not render dark")
        XCTAssertTrue(nord.isSelected)

        // Navigate back to compact Settings home if needed and Reset to defaults.
        let backToSettings = app.navigationBars.buttons["Settings"]
        if backToSettings.exists, !element(in: app, "clove.settings.reset").exists {
            backToSettings.tap()
        }
        let reset = scrollToSettingsControl("clove.settings.reset", in: app)
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        reset.tap()
        let confirm = app.alerts["Reset settings to defaults?"].buttons["Reset"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(
            wait(
                NSPredicate { _, _ in
                    let value =
                        self.element(in: app, "clove.settings.category.appearance").value
                        as? String
                    return value == "System · Default"
                        || self.element(in: app, "clove.settings.appearance.family.default")
                            .isSelected
                },
                app))
    }

    @MainActor
    private static func restoreAppearance() {
        let app = XCUIApplication()
        app.launch()
        guard app.descendants(matching: .any)["clove.root"].waitForExistence(timeout: 30) else {
            return
        }
        // The glass toolbar and Entry both expose this identifier.
        let settings = app.descendants(matching: .any).matching(identifier: "clove.nav.settings")
            .firstMatch
        guard settings.exists else { return }
        settings.tap()
        let appearanceCategory = app.descendants(matching: .any)
            .matching(identifier: "clove.settings.category.appearance").firstMatch
        if appearanceCategory.exists {
            appearanceCategory.tap()
        }
        let systemRow = app.descendants(matching: .any)["clove.settings.appearance.mode.system"]
        guard systemRow.waitForExistence(timeout: 5) else { return }
        if !systemRow.isSelected {
            systemRow.tap()
        }
        let defaultFamily = app.buttons["clove.settings.appearance.family.default"]
        if defaultFamily.exists, !defaultFamily.isSelected {
            defaultFamily.tap()
        }
    }

    /// Computes average relative sRGB luminance (`0.0` black to `1.0` white) for an element snapshot.
    @MainActor
    private static func averageLuminance(of image: UIImage) -> Double? {
        guard let cgImage = image.cgImage,
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let sampleSide = 16
        var pixels = [UInt8](repeating: 0, count: sampleSide * sampleSide * 4)
        guard
            let context = CGContext(
                data: &pixels,
                width: sampleSide,
                height: sampleSide,
                bitsPerComponent: 8,
                bytesPerRow: sampleSide * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleSide, height: sampleSide))
        var total = 0.0
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let red = Double(pixels[offset]) / 255.0
            let green = Double(pixels[offset + 1]) / 255.0
            let blue = Double(pixels[offset + 2]) / 255.0
            total += 0.2126 * red + 0.7152 * green + 0.0722 * blue
        }
        return total / Double(sampleSide * sampleSide)
    }

    /// Selects one of the appearance mode rows (`Light`, `Dark`, or `System`).
    @MainActor
    func setAppearanceMode(in app: XCUIApplication, to modeTitle: String) {
        let modeIdentifier =
            switch modeTitle {
            case "Light": "clove.settings.appearance.mode.light"
            case "Dark": "clove.settings.appearance.mode.dark"
            default: "clove.settings.appearance.mode.system"
            }
        let option = scrollToSettingsControl(modeIdentifier, in: app, scrollsUp: false)
        XCTAssertTrue(
            option.waitForExistence(timeout: 5), "Appearance list had no \(modeTitle) row")
        if !option.isSelected {
            option.tap()
        }
        XCTAssertTrue(option.isSelected, "Appearance mode did not switch to \(modeTitle)")
    }

    /// Selects a theme family and optional mode from a resolved palette or family identifier.
    @MainActor
    func chooseTheme(_ theme: String, _ app: XCUIApplication) {
        openSettingsCategory("clove.settings.category.appearance", in: app)
        let (modeTitle, familyID) = Self.modeAndFamily(for: theme)
        setAppearanceMode(in: app, to: modeTitle)
        let tile = scrollToSettingsControl("clove.settings.appearance.family.\(familyID)", in: app)
        XCTAssertTrue(tile.exists, "Theme family tile missing for \(familyID)")
        tile.tap()
        XCTAssertTrue(tile.isSelected, "Theme family \(familyID) did not become selected")
    }

    private static func modeAndFamily(for theme: String) -> (mode: String, family: String) {
        switch theme {
        case "light": ("Light", "default")
        case "dark": ("Dark", "default")
        case "catppuccin-latte": ("Light", "catppuccin")
        case "catppuccin-mocha": ("Dark", "catppuccin")
        case "darkroom-light": ("Light", "darkroom")
        case "darkroom": ("Dark", "darkroom")
        case "night-light": ("Light", "night")
        case "night": ("Dark", "night")
        case "nord-light": ("Light", "nord")
        case "nord": ("Dark", "nord")
        case "gruvbox-light": ("Light", "gruvbox")
        case "gruvbox": ("Dark", "gruvbox")
        default: ("Dark", theme)
        }
    }

    /// The browsing path through the real controls, from Entry to the grid, detail, and
    /// the settings that change the grid.
    ///
    /// Steps other tests or TLA+/unit suites cover are not repeated here:
    /// - double-tap zoom, culling swipes, and filmstrip navigation/group focus: dedicated gesture and
    ///   filmstrip tests (`testDetailInfoLabelsZoomAndMarking`,
    ///   `testFilmstripAnchorsVisibleGroupAndCentersOffscreenNavigation`,
    ///   `testZoomedRatingSwipeModesAndPinchSafety`);
    /// - the group's finishing actions and Undo: `testFinishingPillNeverResizesTheStage`,
    ///   `PhotoActionsTests`;
    /// - a batch rating with a failed write: `testFinishingPillAndSaveFailureToastStayUsable`,
    ///   `PhotoActionsTests`;
    /// - Move rejects and a failure: `testMoveRejectsConfirmsAndReportsFilesLeftInPlace`,
    ///   `RejectMoveCopyTests`.
    @MainActor @objc
    func testBrowsingFlowFromEntryToSettings() {
        let app = XCUIApplication()
        // The in-memory library, so the path needs no folder, fixture or permission.
        app.launchEnvironment["CLOVE_TEST_LIBRARY"] = "1"
        app.launch()

        XCTAssertTrue(
            element(in: app, "clove.root").waitForExistence(timeout: 30),
            "The Clove root view did not appear"
        )

        checkEntryAndSettings(in: app)
        openTestLibrary(in: app)
        checkGridOverlays(in: app)
        rerunGrouping(in: app)
        openFirstPhoto(in: app)
        returnToGrid(in: app)
        openSettings(in: app)
        checkSimplifiedGroupingSettings(in: app)
        hideAndShowSimilarGroups(in: app)
        rejectPhotosForMove(in: app)
        checkMoveRejectsSetting(in: app)
    }

    @MainActor
    private func back(in app: XCUIApplication) {
        let back = element(in: app, "clove.nav.back")
        // A just-pushed screen publishes its container before its header's back button, so this
        // waits on the observed state rather than one immediate snapshot (#212).
        XCTAssertTrue(
            back.waitForExistence(timeout: 10), "The screen had no back button")
        back.tap()
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func checkEntryAndSettings(in app: XCUIApplication) {
        XCTAssertTrue(element(in: app, "clove.entry.openFolder").exists)
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "96, Done")).firstMatch
                .exists)
        XCTAssertTrue(
            app.buttons.matching(
                NSPredicate(format: "label CONTAINS %@", "Drive not connected, Reconnect")
            ).firstMatch.exists)
        attachScreenshot(named: "entry-resume")
        element(in: app, "clove.nav.settings").tap()
        XCTAssertTrue(element(in: app, "clove.settings.section.workspace").exists)
        XCTAssertTrue(element(in: app, "clove.settings.section.workflow").exists)
        let appearance = element(in: app, "clove.settings.category.appearance")
        let language = element(in: app, "clove.settings.category.language")
        let browsing = element(in: app, "clove.settings.category.browsing")
        let photoDisplay = element(in: app, "clove.settings.category.photoDisplay")
        let culling = element(in: app, "clove.settings.category.culling")
        let moveRejects = element(in: app, "clove.settings.category.moveRejects")
        XCTAssertTrue(appearance.exists)
        XCTAssertTrue(language.exists)
        XCTAssertTrue(browsing.exists)
        XCTAssertTrue(photoDisplay.exists)
        XCTAssertTrue(culling.exists)
        XCTAssertTrue(moveRejects.exists)
        XCTAssertLessThan(appearance.frame.minY, language.frame.minY)
        XCTAssertLessThan(language.frame.minY, browsing.frame.minY)
        XCTAssertLessThan(browsing.frame.minY, photoDisplay.frame.minY)
        XCTAssertLessThan(photoDisplay.frame.minY, culling.frame.minY)
        XCTAssertLessThan(culling.frame.minY, moveRejects.frame.minY)
        let reset = scrollToSettingsControl("clove.settings.reset", in: app)
        XCTAssertTrue(reset.exists)
        attachScreenshot(named: "settings-sections")
        back(in: app)
    }

    @MainActor
    private func openTestLibrary(in app: XCUIApplication) {
        let open = element(in: app, "clove.entry.openFolder")
        XCTAssertTrue(open.exists, "Entry did not offer the test library")
        open.tap()
        // The hero resumes the folder at its last-viewed photo, so detail can be the first
        // screen this open shows. The pushed screen's chrome is deferred (its container reaches
        // the accessibility tree before the back button), so this boundary reads the observed
        // outcome instead of one immediate snapshot (#193, #210).
        if element(in: app, "clove.detail").waitForExistence(timeout: 2) { back(in: app) }
        XCTAssertTrue(
            element(in: app, "clove.grid").waitForExistence(timeout: 10),
            "The grid did not appear after opening the folder"
        )
    }

    @MainActor
    private func checkGridOverlays(in app: XCUIApplication) {
        XCTAssertFalse(element(in: app, "clove.grid.saveState").exists)
        let group = element(in: app, "clove.grid.group.burst-2678")
        XCTAssertTrue(group.waitForExistence(timeout: 10), "The grid did not show burst-2678 stack")
        let groupLabel = group.label
        XCTAssertTrue(
            groupLabel.contains("Similar group of 3 photos"),
            "The stack lost its group count: \(groupLabel)")
        XCTAssertFalse(
            element(in: app, "clove.grid.photo.mmq02679").exists,
            "Grouped mode should collapse group members on the grid")

        let companion = element(in: app, "clove.grid.photo.mmq02680")
        let companionLabel = companion.label
        XCTAssertTrue(
            companionLabel.contains("JPEG companion"),
            "The cell lost its companion badge: \(companionLabel)")
    }

    @MainActor
    private func rerunGrouping(in app: XCUIApplication) {
        selectMenuItem(in: app, "clove.grid.grouping", item: "clove.grid.grouping.runAgain")
        let group = element(in: app, "clove.grid.group.burst-2678")
        XCTAssertTrue(
            group.waitForExistence(timeout: 10), "Run again dropped the grid's similar group")
    }

    @MainActor
    private func selectMenuItem(
        in app: XCUIApplication, _ control: String, item: String
    ) {
        let menu = element(in: app, control == "clove.grid.grouping" ? "clove.grid.more" : control)
        XCTAssertTrue(menu.exists, "The grid did not show \(control)")
        menu.tap()
        let choice = app.buttons[item]
        XCTAssertTrue(
            choice.exists, "The menu did not offer \(item)")
        choice.tap()
    }

    @MainActor
    private func openFirstPhoto(in app: XCUIApplication) {
        let first = element(in: app, "clove.grid.group.burst-2678")
        XCTAssertTrue(first.waitForExistence(timeout: 10), "The grid did not show the first group")
        let started = Date()
        first.tap()

        let preview = element(in: app, "clove.detail.preview")
        XCTAssertTrue(
            wait(NSPredicate(format: "value == %@", "Loaded"), preview, timeout: 10),
            "The detail preview did not load")
        let milliseconds = Date().timeIntervalSince(started) * 1000
        print("DETAIL_FIRST_PREVIEW_MS=\(Int(milliseconds.rounded()))")
        XCTContext.runActivity(
            named: "Detail open to first preview: \(Int(milliseconds.rounded())) ms"
        ) { _ in }

        let fileName = element(in: app, "clove.detail.fileName")
        XCTAssertTrue(
            fileName.label == "MMQ02678.ARW",
            "The detail view did not open on the representative photo")
        XCTAssertTrue(
            element(in: app, "clove.detail.filmstrip.expandedGroup").waitForExistence(timeout: 5),
            "Opening a grid stack did not enter Group Focus")
        let capsule = element(in: app, "clove.detail.capsule")
        XCTAssertTrue(capsule.exists)
        XCTAssertEqual(capsule.frame.width, 168, accuracy: 1)
        XCTAssertEqual(capsule.frame.height, 48, accuracy: 1)
        XCTAssertTrue(element(in: app, "clove.detail.info").exists)
        XCTAssertFalse(element(in: app, "clove.detail.undo").exists)
        XCTAssertFalse(element(in: app, "clove.detail.undoToast").exists)

        let marks = detailMarksControl(in: app).value as? String
        XCTAssertTrue(
            marks?.contains("5 stars") == true,
            "The detail view did not show the saved rating: \(String(describing: marks))"
        )
    }

    @MainActor
    private func detailMarksControl(in app: XCUIApplication) -> XCUIElement {
        element(in: app, "clove.detail.capsule")
    }

    @MainActor
    private func returnToGrid(in app: XCUIApplication) {
        let back = element(in: app, "clove.nav.back")
        XCTAssertTrue(back.exists, "The detail view had no back button")
        back.tap()
        let group = element(in: app, "clove.grid.group.burst-2678")
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        XCTAssertTrue(
            group.label.contains("Similar group of 3 photos"),
            "The grid cover lost its group count: \(group.label)"
        )
    }

    @MainActor
    func openSettings(in app: XCUIApplication) {
        if element(in: app, "clove.grid").exists {
            openSettingsFromGrid(in: app)
            return
        }
        let settings = element(in: app, "clove.nav.settings")
        XCTAssertTrue(settings.exists, "The screen had no settings item")
        settings.tap()
        XCTAssertTrue(
            element(in: app, "clove.settings").exists,
            "Settings did not appear"
        )
    }

    @MainActor
    func openSettingsCategory(_ categoryIdentifier: String, in app: XCUIApplication) {
        let category = element(in: app, categoryIdentifier)
        if !category.exists {
            let backToHome = app.navigationBars.buttons["Settings"]
            if backToHome.exists { backToHome.tap() }
        }
        for _ in 0..<4 where !category.isHittable { app.swipeDown() }
        XCTAssertTrue(
            category.waitForExistence(timeout: 5),
            "Settings did not show category \(categoryIdentifier)"
        )
        category.tap()
    }

    @MainActor
    private func checkSimplifiedGroupingSettings(in app: XCUIApplication) {
        openSettingsCategory("clove.settings.category.browsing", in: app)
        XCTAssertFalse(
            element(in: app, "clove.settings.gridGroupDisplay").exists,
            "Redundant Grid display setting should be removed")
        backToGrid(in: app)
    }

    @MainActor
    private func hideAndShowSimilarGroups(in app: XCUIApplication) {
        openSettingsFromGrid(in: app)
        openSettingsCategory("clove.settings.category.browsing", in: app)
        setSimilarGroups(in: app, on: false)
        backToGrid(in: app)
        XCTAssertFalse(
            element(in: app, "clove.grid.group.burst-2678").exists,
            "Turning similar groups off left the grid's similar group")
        XCTAssertFalse(
            groupingActionIsVisible(in: app), "Turning similar groups off left Run again")
        let ratedLabel = element(in: app, "clove.grid.photo.mmq02678").label
        XCTAssertTrue(
            ratedLabel.contains("5 stars"),
            "The flat grid did not show the member's saved rating: \(ratedLabel)")
        let rejectedLabel = element(in: app, "clove.grid.photo.mmq02679").label
        XCTAssertTrue(
            rejectedLabel.contains("Rejected"),
            "The flat grid did not show the member's Reject: \(rejectedLabel)")
        XCTAssertFalse(
            rejectedLabel.contains("2 stars"), "A rejected photo kept its stars: \(rejectedLabel)")
        XCTAssertFalse(
            rejectedLabel.contains("-1"), "A rejected photo read its rating: \(rejectedLabel)")

        openSettingsFromGrid(in: app)
        openSettingsCategory("clove.settings.category.browsing", in: app)
        setSimilarGroups(in: app, on: true)
        backToGrid(in: app)
        element(in: app, "clove.grid").collectionViews.firstMatch.swipeDown()
        XCTAssertTrue(
            element(in: app, "clove.grid.group.burst-2678").waitForExistence(timeout: 10),
            "Turning similar groups back on did not restore the grid's similar group")
        XCTAssertTrue(
            groupingActionIsVisible(in: app),
            "Turning similar groups back on did not restore Run again")
    }

    @MainActor
    private func groupingActionIsVisible(in app: XCUIApplication) -> Bool {
        element(in: app, "clove.grid.more").tap()
        let present = element(in: app, "clove.grid.grouping.runAgain").exists
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.6)).tap()
        return present
    }

    @MainActor
    private func openSettingsFromGrid(in app: XCUIApplication) {
        let more = element(in: app, "clove.grid.more")
        let settingsButton = app.buttons["Settings"]
        let settingsScreen = element(in: app, "clove.settings")
        let hittable = NSPredicate(format: "exists == true && isHittable == true")

        for attempt in 0..<2 {
            if settingsScreen.exists { return }
            XCTAssertTrue(
                wait(hittable, more, timeout: 10),
                "Grid More button did not become hittable")
            more.tap()

            if wait(hittable, settingsButton, timeout: 10) {
                settingsButton.tap()
            } else {
                XCTAssertTrue(
                    settingsButton.waitForExistence(timeout: 5), "More menu had no Settings item")
                settingsButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }

            if settingsScreen.waitForExistence(timeout: 15) { return }
            if settingsButton.exists {
                settingsButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                if settingsScreen.waitForExistence(timeout: 15) { return }
            }
        }

        XCTFail("Settings did not appear")
    }

    @MainActor
    func setSimilarGroups(in app: XCUIApplication, on: Bool) {
        let toggle = element(in: app, "clove.settings.similarGroupsEnabled")
        let window = app.windows.firstMatch.frame
        for _ in 0..<8 {
            if toggle.isHittable, toggle.frame.maxY < window.maxY - 120 { break }
            app.swipeUp()
        }
        XCTAssertTrue(toggle.exists, "Settings had no similar-groups switch")
        setSettingsSwitch(toggle, to: on, description: "similar-groups")
    }

    @MainActor
    func setSettingsSwitch(
        _ toggle: XCUIElement,
        to on: Bool,
        description: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let expected = on ? "1" : "0"
        guard switchValue(toggle) != expected else { return }

        // SwiftUI Form switches can expose an outer full-width Switch wrapping a trailing UISwitch
        // child, and only tapping inside the pill flips the value. Try the inner switch center
        // first (or element center for bare switch controls), then fallback trailing offsets.
        let innerSwitch = toggle.switches.firstMatch
        let offsets: [CGFloat] = [0.90, 0.87, 0.93]
        for attempt in 0..<3 {
            if attempt == 0, innerSwitch.exists, innerSwitch.isHittable {
                innerSwitch.tap()
            } else if attempt == 0, toggle.frame.width <= 80 {
                toggle.tap()
            } else {
                let dx = offsets[attempt % offsets.count]
                toggle.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: 0.5)).tap()
            }
            if wait(NSPredicate(format: "value == %@", expected), toggle, timeout: 2)
                || switchValue(toggle) == expected
            {
                return
            }
        }
        XCTAssertEqual(
            switchValue(toggle), expected,
            "The \(description) switch did not turn \(on ? "on" : "off")",
            file: file,
            line: line)
    }

    @MainActor
    private func switchValue(_ toggle: XCUIElement) -> String? {
        toggle.value as? String
    }

    @MainActor
    private func backToGrid(in app: XCUIApplication) {
        let back = element(in: app, "clove.nav.back")
        back.tap()
        XCTAssertTrue(
            element(in: app, "clove.grid").exists,
            "Back did not return to the grid"
        )
    }

    @MainActor
    func scrollToSettingsControl(
        _ identifier: String, in app: XCUIApplication, swipes: Int = 6, scrollsUp: Bool = true
    ) -> XCUIElement {
        let control = element(in: app, identifier)
        for _ in 0..<swipes {
            if control.isHittable { return control }
            if scrollsUp { app.swipeUp() } else { app.swipeDown() }
        }
        return control
    }

    @MainActor
    private func element(in app: XCUIApplication, _ identifier: String) -> XCUIElement {
        element(app, identifier)
    }

    @MainActor
    private func rejectPhotosForMove(in app: XCUIApplication) {
        let first = element(in: app, "clove.grid.photo.mmq02682")
        XCTAssertTrue(first.waitForExistence(timeout: 10), "The grid did not show the first photo")
        first.press(forDuration: 1)
        let second = element(in: app, "clove.grid.photo.mmq02689")
        second.tap()

        let count = element(in: app, "clove.grid.batch.count")
        XCTAssertEqual(count.label, "2 selected")

        element(in: app, "clove.grid.batch.reject").tap()
        XCTAssertTrue(first.label.contains("Rejected"))
        XCTAssertTrue(
            second.label.contains("Rejected"), "The batch did not reject the second photo")

        element(in: app, "clove.grid.batch.done").tap()
        XCTAssertFalse(count.exists)
    }

    @MainActor
    private func checkMoveRejectsSetting(in app: XCUIApplication) {
        XCTAssertTrue(
            element(in: app, "clove.grid.moveRejects").exists,
            "The grid did not offer Move rejects with rejected photos in the folder")

        openSettingsFromGrid(in: app)
        openSettingsCategory("clove.settings.category.moveRejects", in: app)
        setMoveRejects(in: app, on: false)
        backToGrid(in: app)
        XCTAssertFalse(
            element(in: app, "clove.grid.moveRejects").exists,
            "Turning Move rejects off left its grid action")

        openSettingsFromGrid(in: app)
        openSettingsCategory("clove.settings.category.moveRejects", in: app)
        setMoveRejects(in: app, on: true)
        backToGrid(in: app)
        XCTAssertTrue(
            element(in: app, "clove.grid.moveRejects").exists,
            "Turning Move rejects back on did not restore its grid action")
    }

    @MainActor
    private func setMoveRejects(in app: XCUIApplication, on: Bool) {
        let toggle = scrollToSettingsControl("clove.settings.moveRejectsEnabled", in: app)
        XCTAssertTrue(toggle.exists, "Settings had no Move rejects switch")
        setSettingsSwitch(toggle, to: on, description: "Move rejects")
    }

    @MainActor @objc
    func testSettingsCategoriesSubpagesValidationAndResetConfirmation() {
        let app = launchSample()
        openSettings(in: app)

        // Nested Rating scale under Culling & marking enforces at least one level enabled.
        openSettingsCategory("clove.settings.category.culling", in: app)
        let ratingScaleLink = scrollToSettingsControl("clove.settings.ratingScale", in: app)
        XCTAssertTrue(ratingScaleLink.exists)
        ratingScaleLink.tap()
        XCTAssertTrue(
            element(in: app, "clove.settings.section.enabledLevels").waitForExistence(timeout: 5))

        for level in 1...4 {
            let toggle = app.switches["clove.settings.rating.\(level)"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            setSettingsSwitch(toggle, to: false, description: "rating \(level)")
        }
        let lastRating = app.switches["clove.settings.rating.5"]
        XCTAssertEqual(switchValue(lastRating), "1")
        XCTAssertFalse(lastRating.isEnabled, "The last remaining rating level stayed enabled")

        let backToCulling = app.navigationBars.buttons["Culling & marking"]
        if backToCulling.exists {
            backToCulling.tap()
        } else {
            app.navigationBars.buttons["Settings"].tap()
            openSettingsCategory("clove.settings.category.culling", in: app)
        }

        // Nested Auto-advance destination: Stay disables trigger toggles without clearing choices.
        let destinationLink = scrollToSettingsControl(
            "clove.settings.autoAdvanceDestination", in: app)
        XCTAssertTrue(destinationLink.waitForExistence(timeout: 5))
        destinationLink.tap()
        XCTAssertTrue(
            element(in: app, "clove.settings.section.afterMarking").waitForExistence(timeout: 5))
        let stayRow = element(in: app, "clove.settings.autoAdvance.stay")
        XCTAssertTrue(stayRow.waitForExistence(timeout: 5))
        stayRow.tap()
        XCTAssertTrue(stayRow.isSelected)

        if app.navigationBars.buttons["Culling & marking"].exists {
            app.navigationBars.buttons["Culling & marking"].tap()
        } else {
            app.navigationBars.buttons["Settings"].tap()
            openSettingsCategory("clove.settings.category.culling", in: app)
        }
        let ratingsAdvance = scrollToSettingsControl("clove.settings.autoAdvanceRating", in: app)
        XCTAssertFalse(ratingsAdvance.isEnabled)

        // Move rejects folder validation shows inline error on invalid folder name.
        openSettingsCategory("clove.settings.category.moveRejects", in: app)
        XCTAssertTrue(
            element(in: app, "clove.settings.section.moveRejects").waitForExistence(timeout: 5))
        let folderField = scrollToSettingsControl("clove.settings.rejectsFolderName", in: app)
        XCTAssertTrue(folderField.waitForExistence(timeout: 5))
        folderField.tap()
        folderField.typeText("/")
        XCTAssertTrue(
            element(in: app, "clove.settings.rejectsFolderNameProblem").waitForExistence(timeout: 5)
        )

        // Reset confirmation cancels cleanly and resets preferences only on Reset.
        let backHome = app.navigationBars.buttons["Settings"]
        if backHome.exists { backHome.tap() }
        let reset = scrollToSettingsControl("clove.settings.reset", in: app)
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        reset.tap()

        let alert = app.alerts["Reset settings to defaults?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Cancel"].tap()
        openSettingsCategory("clove.settings.category.culling", in: app)
        XCTAssertFalse(
            scrollToSettingsControl("clove.settings.autoAdvanceRating", in: app).isEnabled)

        if app.navigationBars.buttons["Settings"].exists {
            app.navigationBars.buttons["Settings"].tap()
        }
        scrollToSettingsControl("clove.settings.reset", in: app).tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Reset"].tap()

        openSettingsCategory("clove.settings.category.culling", in: app)
        XCTAssertTrue(
            scrollToSettingsControl("clove.settings.autoAdvanceRating", in: app).isEnabled)
        openSettingsCategory("clove.settings.category.moveRejects", in: app)
        XCTAssertFalse(element(in: app, "clove.settings.rejectsFolderNameProblem").exists)
    }

    /// Switching language in Settings updates Settings, Grid, Detail, and Info sheet live
    /// without restarting the process, and restores English when returned to Follow System.
    @MainActor @objc
    func testLiveLanguageSwitchingAcrossSettingsGridAndDetail() {
        let app = launchSample()

        // 1. Verify Language category sits immediately after Appearance and starts on Follow System.
        openSettings(in: app)
        let appearanceCategory = element(in: app, "clove.settings.category.appearance")
        let languageCategory = element(in: app, "clove.settings.category.language")
        XCTAssertTrue(appearanceCategory.waitForExistence(timeout: 5))
        XCTAssertTrue(languageCategory.waitForExistence(timeout: 5))
        XCTAssertLessThan(appearanceCategory.frame.minY, languageCategory.frame.minY)

        languageCategory.tap()
        let systemOption = element(in: app, "clove.settings.language.system")
        let hansOption = element(in: app, "clove.settings.language.simplifiedChinese")
        let hantOption = element(in: app, "clove.settings.language.traditionalChinese")
        XCTAssertTrue(systemOption.waitForExistence(timeout: 5))
        XCTAssertTrue(systemOption.isSelected)
        XCTAssertEqual(systemOption.label, "Follow System")

        // 2. Switch to Simplified Chinese live.
        hansOption.tap()
        XCTAssertTrue(hansOption.isSelected)
        XCTAssertEqual(systemOption.label, "跟随系统")

        returnFromSettingsCategoryToRoot(in: app)
        openLibrary(app)

        let filterButton = element(in: app, "clove.grid.filter")
        if filterButton.exists {
            XCTAssertEqual(filterButton.label, "筛选")
        } else {
            XCTAssertEqual(element(in: app, "clove.grid.title").label, "全部")
        }
        XCTAssertEqual(element(in: app, "clove.grid.moveRejects").label, "整理淘汰片")

        element(in: app, "clove.grid.photo.mmq02680").tap()
        XCTAssertTrue(element(in: app, "clove.detail").waitForExistence(timeout: 10))
        XCTAssertEqual(element(in: app, "clove.detail.info").label, "MMQ02680.ARW，信息")
        let capsuleReject = element(in: app, "clove.detail.capsule.reject")
        if capsuleReject.exists {
            XCTAssertEqual(capsuleReject.label, "淘汰")
        }
        element(in: app, "clove.detail.info").tap()
        XCTAssertTrue(element(in: app, "clove.detail.info.sheet").waitForExistence(timeout: 5))
        XCTAssertEqual(element(in: app, "clove.detail.info.done").label, "完成")
        XCTAssertTrue(app.staticTexts["文件"].waitForExistence(timeout: 5))
        element(in: app, "clove.detail.info.done").tap()

        element(in: app, "clove.nav.back").tap()
        XCTAssertTrue(element(in: app, "clove.grid").waitForExistence(timeout: 5))

        // 3. Switch to Traditional Chinese live from Grid -> Settings.
        element(in: app, "clove.grid.more").tap()
        app.buttons["设置"].tap()
        XCTAssertTrue(element(in: app, "clove.settings").waitForExistence(timeout: 5))
        openSettingsCategory("clove.settings.category.language", in: app)

        XCTAssertTrue(hantOption.waitForExistence(timeout: 5))
        hantOption.tap()
        XCTAssertTrue(hantOption.isSelected)
        XCTAssertEqual(systemOption.label, "跟隨系統")

        returnFromSettingsCategoryToGrid(in: app)
        if filterButton.exists {
            XCTAssertEqual(filterButton.label, "篩選")
        } else {
            XCTAssertEqual(element(in: app, "clove.grid.title").label, "全部")
        }
        XCTAssertEqual(element(in: app, "clove.grid.moveRejects").label, "整理淘汰片")

        element(in: app, "clove.grid.photo.mmq02680").tap()
        XCTAssertTrue(element(in: app, "clove.detail").waitForExistence(timeout: 10))
        XCTAssertEqual(element(in: app, "clove.detail.info").label, "MMQ02680.ARW，資訊")
        element(in: app, "clove.detail.info").tap()
        XCTAssertTrue(element(in: app, "clove.detail.info.sheet").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["檔案"].waitForExistence(timeout: 5))
        element(in: app, "clove.detail.info.done").tap()

        element(in: app, "clove.nav.back").tap()
        XCTAssertTrue(element(in: app, "clove.grid").waitForExistence(timeout: 5))

        // 4. Return to Follow System and verify English returns live.
        element(in: app, "clove.grid.more").tap()
        app.buttons["設定"].tap()
        XCTAssertTrue(element(in: app, "clove.settings").waitForExistence(timeout: 5))
        openSettingsCategory("clove.settings.category.language", in: app)

        XCTAssertTrue(systemOption.waitForExistence(timeout: 5))
        systemOption.tap()
        XCTAssertTrue(systemOption.isSelected)
        XCTAssertEqual(systemOption.label, "Follow System")

        returnFromSettingsCategoryToGrid(in: app)
        if filterButton.exists {
            XCTAssertEqual(filterButton.label, "Filter")
        } else {
            XCTAssertEqual(element(in: app, "clove.grid.title").label, "All")
        }
        XCTAssertEqual(element(in: app, "clove.grid.moveRejects").label, "Move rejects")
    }

    @MainActor
    private func returnFromSettingsCategoryToRoot(in app: XCUIApplication) {
        if !element(in: app, "clove.nav.back").exists {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        let back = element(in: app, "clove.nav.back")
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(element(in: app, "clove.entry.openFolder").waitForExistence(timeout: 5))
    }

    @MainActor
    private func returnFromSettingsCategoryToGrid(in app: XCUIApplication) {
        if !element(in: app, "clove.nav.back").exists {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        let back = element(in: app, "clove.nav.back")
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(element(in: app, "clove.grid").waitForExistence(timeout: 5))
    }

}
