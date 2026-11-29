import XCTest

@MainActor
extension XCUIApplication {
    func clove(_ id: String) -> XCUIElement {
        descendants(matching: .any).matching(identifier: "clove.\(id)").firstMatch
    }

    func filterOption(_ title: String) -> XCUIElement {
        collectionViews.buttons.matching(
            NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, "\(title), ")
        ).firstMatch
    }

    func openSampleFolder() {
        clove("entry.openFolder").tapWhenReady()
        // Entry may resume Detail. Wait for either destination before inspecting its chrome.
        let detail = clove("detail")
        let grid = clove("grid")
        expectUI("Open folder reaches Grid or Detail") { grid.exists || detail.exists }
        if detail.exists { clove("nav.back").tapWhenReady() }
        clove("grid.more").expectVisible()
    }

    func beginSelection() {
        clove("grid.more").tapWhenReady()
        buttons["Select"].firstMatch.tapWhenReady()
        clove("grid.batch").expectVisible()
    }
}

@MainActor
func launchSample(_ environment: [String: String] = [:]) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment = ["CLOVE_TEST_LIBRARY": "1"].merging(environment) { _, new in new }
    app.launch()
    return app
}

/// Read immediately and again after each run-loop interval, including after a slow AX snapshot.
@MainActor
func expectUI(
    _ description: @autoclosure () -> String, file: StaticString = #filePath, line: UInt = #line,
    _ condition: () -> Bool
) {
    let deadline = ContinuousClock.now + .seconds(20)
    while !condition() {
        guard ContinuousClock.now < deadline else {
            XCTFail(description(), file: file, line: line)
            return
        }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    }
}

@MainActor
extension XCUIElement {
    func tapWhenReady(file: StaticString = #filePath, line: UInt = #line) {
        expectUI("Expected a tappable \(self)", file: file, line: line) {
            self.isHittable && self.isEnabled
        }
        tap()
    }

    func expectVisible(file: StaticString = #filePath, line: UInt = #line) {
        expectUI("Expected \(self) to appear", file: file, line: line) { self.exists }
    }

    func expectLabel(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        expectUI("Expected label ‘\(expected)’", file: file, line: line) {
            self.exists && self.label == expected
        }
    }
}
