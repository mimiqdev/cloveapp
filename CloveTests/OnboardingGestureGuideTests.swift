import CloveCore
import Testing

@testable import Clove

@Suite(.serialized)
@MainActor
struct OnboardingGestureGuideTests {
    @Test func settingsStorePersistsGestureGuideSeenStateAndLeavesSampleUnseen() {
        let storage = SampleSettingsStorage()
        let store = SettingsStore(
            persistence: SettingsPersistence(storage: storage),
            rememberedAdvanceStorage: storage,
            physicalMemory: 8 * 1024 * 1024 * 1024)

        #expect(!store.hasSeenGestureGuide)
        #expect(!SettingsStore.sample.hasSeenGestureGuide)

        store.markGestureGuideSeen()
        #expect(store.hasSeenGestureGuide)
        #expect(storage.string(forKey: "onboarding.gestureGuideSeen") == "true")

        // Marking again is idempotent and survives a relaunch on the same storage.
        store.markGestureGuideSeen()
        let relaunched = SettingsStore(
            persistence: SettingsPersistence(storage: storage),
            rememberedAdvanceStorage: storage,
            physicalMemory: 8 * 1024 * 1024 * 1024)
        #expect(relaunched.hasSeenGestureGuide)

        // Resetting settings preferences does not clobber the persisted onboarding flag.
        relaunched.resetToDefaults()
        #expect(relaunched.hasSeenGestureGuide)
    }

    @Test func launchSeedsGestureGuideSeenForTestLibraryUnlessExplicitlyRequested() {
        let defaultTestLaunch = SettingsStore.launch(environment: [TestLibrary.launchVariable: "1"])
        #expect(defaultTestLaunch.hasSeenGestureGuide)

        let explicitOnboardingLaunch = SettingsStore.launch(environment: [
            TestLibrary.launchVariable: "1",
            "CLOVE_SHOW_GESTURE_GUIDE": "1",
        ])
        #expect(!explicitOnboardingLaunch.hasSeenGestureGuide)
    }
}
