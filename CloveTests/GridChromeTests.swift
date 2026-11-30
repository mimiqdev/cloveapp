import CloveCore
import Testing

@testable import Clove

struct GridChromeTests {
    @MainActor
    @Test func floatingMoveRejectsAppearsOnlyOnAnEligibleGridWithHorizontalPhoneToolbar() {
        func showsButton(
            on route: BrowserRoute, isRegular: Bool = false, verticalDock: Bool = false,
            eligible: Bool = true
        ) -> Bool {
            GridScreen.showsFloatingMoveRejectsControl(
                isRegular: isRegular, usesVerticalGridDock: verticalDock, route: route,
                showsMoveRejects: eligible)
        }

        #expect(showsButton(on: .grid))
        #expect(!showsButton(on: .detail))
        #expect(!showsButton(on: .grid, isRegular: true))
        #expect(!showsButton(on: .grid, verticalDock: true))
        #expect(!showsButton(on: .grid, eligible: false))
    }
}
