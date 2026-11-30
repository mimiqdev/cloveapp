import CloveCore
import SwiftUI
import Testing
import UIKit

@testable import Clove

@Suite(.serialized)
@MainActor
struct SettingsAdaptiveTests {
    @Test func wideLayoutRequiresRegularSizeClassAndSufficientWidth() {
        #expect(SettingsLayoutMode.isWide(horizontalSizeClass: .regular, availableWidth: 768))
        #expect(SettingsLayoutMode.isWide(horizontalSizeClass: .regular, availableWidth: 680))
        #expect(!SettingsLayoutMode.isWide(horizontalSizeClass: .regular, availableWidth: 679))
        #expect(!SettingsLayoutMode.isWide(horizontalSizeClass: .compact, availableWidth: 900))
        #expect(!SettingsLayoutMode.isWide(horizontalSizeClass: .compact, availableWidth: 390))
        #expect(!SettingsLayoutMode.isWide(horizontalSizeClass: nil, availableWidth: 1024))
    }

    @Test func categorySelectionPersistsAcrossCompactAndWideTransitions() {
        let navigation = SettingsNavigationState()
        #expect(navigation.selectedCategory == .appearance)
        #expect(!navigation.showsCompactDetail)

        navigation.openCompactCategory(.browsingAndGroups)
        #expect(navigation.selectedCategory == .browsingAndGroups)
        #expect(navigation.showsCompactDetail)

        // Widening keeps the selected category and prepares compact fallback on later shrink.
        navigation.layoutChanged(isWide: true)
        #expect(navigation.selectedCategory == .browsingAndGroups)

        // Shrinking back keeps the selected category active in compact detail.
        navigation.layoutChanged(isWide: false)
        #expect(navigation.selectedCategory == .browsingAndGroups)
        #expect(navigation.showsCompactDetail)

        // Selecting in wide mode and shrinking keeps the newly selected category.
        navigation.layoutChanged(isWide: true)
        navigation.selectCategory(.moveRejects, wide: true)
        navigation.layoutChanged(isWide: false)
        #expect(navigation.selectedCategory == .moveRejects)
        #expect(navigation.showsCompactDetail)
    }

    @Test func subpagePreservesCullingParentCategoryAcrossResizes() {
        let navigation = SettingsNavigationState()
        navigation.openSubpage(.ratingScale)
        #expect(navigation.selectedCategory == .cullingAndMarking)
        #expect(navigation.activeSubpage == .ratingScale)

        navigation.layoutChanged(isWide: true)
        #expect(navigation.selectedCategory == .cullingAndMarking)
        #expect(navigation.activeSubpage == .ratingScale)

        navigation.layoutChanged(isWide: false)
        #expect(navigation.selectedCategory == .cullingAndMarking)
        #expect(navigation.activeSubpage == .ratingScale)
        #expect(navigation.showsCompactDetail)

        navigation.resetOnExit()
        #expect(navigation.activeSubpage == nil)
        #expect(!navigation.showsCompactDetail)
    }

    @Test func stayDisablesAutoAdvanceWhilePreservingTriggers() {
        let storage = SampleSettingsStorage()
        let store = SettingsStore(
            persistence: SettingsPersistence(storage: storage),
            rememberedAdvanceStorage: storage,
            physicalMemory: 8 * 1024 * 1024 * 1024)

        store.update {
            $0.autoAdvance.triggers.rating = false
            $0.autoAdvance.triggers.colourLabel = true
            $0.autoAdvance.destination = .stay
        }

        #expect(!store.settings.autoAdvance.shouldAdvance(after: .rating))
        #expect(!store.settings.autoAdvance.shouldAdvance(after: .reject))
        #expect(!store.settings.autoAdvance.shouldAdvance(after: .colourLabel))
        #expect(!store.settings.autoAdvance.triggers.rating)
        #expect(store.settings.autoAdvance.triggers.reject)
        #expect(store.settings.autoAdvance.triggers.colourLabel)

        store.update { $0.autoAdvance.destination = .nextUnmarkedPhoto }
        #expect(!store.settings.autoAdvance.shouldAdvance(after: .rating))
        #expect(store.settings.autoAdvance.shouldAdvance(after: .reject))
        #expect(store.settings.autoAdvance.shouldAdvance(after: .colourLabel))
    }

    @Test func resetRestoresPreferencesWithoutClearingInjectedDefaultMode() {
        let storage = SampleSettingsStorage()
        let store = SettingsStore(
            persistence: SettingsPersistence(storage: storage),
            rememberedAdvanceStorage: storage,
            physicalMemory: 4 * 1024 * 1024 * 1024)

        store.update {
            $0.moveRejectsEnabled = false
            $0.confirmBatchActions = true
            $0.rejectsFolderName =
                (try? RejectsFolderName.validated("_Trash")) ?? .defaultFolderName
            $0.photoDisplayMode = .rawFirst
            $0.zoomedGestures = .pan
            $0.doubleTap = .zoomToTapPoint
            $0.appearance = AppearanceChoice(mode: .dark, family: .nord)
            $0.similarGroupsEnabled = false
            $0.groupSharpnessHintsEnabled = true
            $0.groupingSensitivity = .timeOnly
            $0.groupingTimeWindow = .tenSeconds
        }
        #expect(store.photoDisplayMode == .rawFirst)
        #expect(store.settings.groupingSensitivity == .timeOnly)
        #expect(store.settings.groupingTimeWindow == .tenSeconds)

        store.resetToDefaults()
        #expect(store.settings == AppSettings())
        #expect(store.settings.appearance == AppearanceChoice(mode: .system, family: .default))
        #expect(store.settings.similarGroupsEnabled)
        #expect(!store.settings.groupSharpnessHintsEnabled)
        #expect(store.settings.groupingSensitivity == .standard)
        #expect(store.settings.groupingTimeWindow == .twoSeconds)
        #expect(!store.settings.confirmBatchActions)
        #expect(store.photoDisplayMode == .cameraPreviewFirst)
    }

    @Test func batchActionConfirmationPersists() {
        let storage = SampleSettingsStorage()
        let persistence = SettingsPersistence(storage: storage)
        let store = SettingsStore(
            persistence: persistence,
            rememberedAdvanceStorage: storage,
            physicalMemory: 8 * 1024 * 1024 * 1024)
        #expect(!store.settings.confirmBatchActions)

        store.update { $0.confirmBatchActions = true }
        #expect(persistence.load().confirmBatchActions)
    }

    @Test func disablingSimilarGroupsPreservesTimeWindowAndSensitivity() {
        let storage = SampleSettingsStorage()
        let persistence = SettingsPersistence(storage: storage)
        let store = SettingsStore(
            persistence: persistence,
            rememberedAdvanceStorage: storage,
            physicalMemory: 8 * 1024 * 1024 * 1024)

        store.update {
            $0.groupingTimeWindow = .fiveSeconds
            $0.groupingSensitivity = .loose
        }
        store.update { $0.similarGroupsEnabled = false }

        #expect(!store.settings.similarGroupsEnabled)
        #expect(store.settings.groupingTimeWindow == .fiveSeconds)
        #expect(store.settings.groupingSensitivity == .loose)
        #expect(persistence.load().groupingTimeWindow == .fiveSeconds)
        #expect(persistence.load().groupingSensitivity == .loose)

        store.update { $0.similarGroupsEnabled = true }
        #expect(store.settings.groupingTimeWindow == .fiveSeconds)
        #expect(store.settings.groupingSensitivity == .loose)
    }

    @Test func groupSharpnessHintsDefaultsFalsePersistsAndResets() {
        let storage = SampleSettingsStorage()
        let persistence = SettingsPersistence(storage: storage)
        let store = SettingsStore(
            persistence: persistence,
            rememberedAdvanceStorage: storage,
            physicalMemory: 8 * 1024 * 1024 * 1024)

        #expect(!store.settings.groupSharpnessHintsEnabled)

        store.update { $0.groupSharpnessHintsEnabled = true }
        #expect(store.settings.groupSharpnessHintsEnabled)
        #expect(persistence.load().groupSharpnessHintsEnabled)

        store.resetToDefaults()
        #expect(!store.settings.groupSharpnessHintsEnabled)
        #expect(!persistence.load().groupSharpnessHintsEnabled)
    }

    @Test func independentAppearanceModeAndFamilyUpdatesPersistAndReset() {
        let storage = SampleSettingsStorage()
        let persistence = SettingsPersistence(storage: storage)
        let store = SettingsStore(
            persistence: persistence,
            rememberedAdvanceStorage: storage,
            physicalMemory: 8 * 1024 * 1024 * 1024)

        #expect(store.settings.appearance == AppearanceChoice(mode: .system, family: .default))

        store.update { $0.appearance.family = .catppuccin }
        #expect(store.settings.appearance == AppearanceChoice(mode: .system, family: .catppuccin))
        #expect(
            persistence.load().appearance == AppearanceChoice(mode: .system, family: .catppuccin))

        store.update { $0.appearance.mode = .light }
        #expect(store.settings.appearance == AppearanceChoice(mode: .light, family: .catppuccin))
        #expect(
            persistence.load().appearance == AppearanceChoice(mode: .light, family: .catppuccin))

        store.update { $0.appearance.family = .gruvbox }
        #expect(store.settings.appearance == AppearanceChoice(mode: .light, family: .gruvbox))
        #expect(persistence.load().appearance == AppearanceChoice(mode: .light, family: .gruvbox))

        store.update { $0.appearance.mode = .system }
        #expect(store.settings.appearance == AppearanceChoice(mode: .system, family: .gruvbox))
        #expect(persistence.load().appearance == AppearanceChoice(mode: .system, family: .gruvbox))

        store.resetToDefaults()
        #expect(store.settings.appearance == AppearanceChoice(mode: .system, family: .default))
        #expect(persistence.load().appearance == AppearanceChoice(mode: .system, family: .default))
    }
}

extension HostedPresentationTests {

    @Test func systemAppearanceReaderTracksWindowSceneChangesAcrossWindowOverride() async throws {
        try await withWindow { window in
            let scene = try #require(window.windowScene)
            let previousSceneStyle: UIUserInterfaceStyle? =
                scene.traitOverrides.contains(UITraitUserInterfaceStyle.self)
                ? scene.traitOverrides.userInterfaceStyle
                : nil
            scene.traitOverrides.userInterfaceStyle = .light
            defer {
                if let previousSceneStyle {
                    scene.traitOverrides.userInterfaceStyle = previousSceneStyle
                } else {
                    scene.traitOverrides.remove(UITraitUserInterfaceStyle.self)
                }
            }

            var reported: [ThemeAppearance] = []
            window.frame = CGRect(x: 0, y: 0, width: 320, height: 480)
            // Simulate forced Light mode on the window while the scene changes underneath.
            window.overrideUserInterfaceStyle = .light
            let host = UIHostingController(
                rootView: SystemAppearanceReader { appearance in
                    if reported.last != appearance { reported.append(appearance) }
                })
            window.rootViewController = host
            window.makeKeyAndVisible()

            try await waitFor { reported.last == .light }

            scene.traitOverrides.userInterfaceStyle = .dark
            try await waitFor { reported.last == .dark }

            scene.traitOverrides.userInterfaceStyle = .light
            try await waitFor { reported.last == .light }
        }
    }
}
