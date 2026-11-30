import Testing

@testable import Clove

@MainActor
@Test func unitTestsRunInTheEmptyAppHost() {
    #expect(CloveApp.isUnitTestHost)
}
