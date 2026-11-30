import SwiftUI

@main
struct CloveApp: App {
    // XCTest injects its framework into the unit-test host. XCUIApplication launches Clove in
    // its own process, separate from the UI test runner.
    static let isUnitTestHost = NSClassFromString("XCTestCase") != nil

    @State private var settings = isUnitTestHost ? nil : SettingsStore.launch()

    var body: some Scene {
        WindowGroup {
            if let settings {
                RootView(settings: settings)
            } else {
                Color.clear
            }
        }
    }
}
