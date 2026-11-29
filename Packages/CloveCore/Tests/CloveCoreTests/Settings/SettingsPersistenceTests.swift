import Foundation
import Testing

import CloveCore

@Test func emptyStorageLoadsEveryDefault() {
    let storage = InMemorySettingsStorage()
    #expect(SettingsPersistence(storage: storage).load() == AppSettings())
}

@Test func savingAndLoadingRoundTripsEveryField() throws {
    let storage = InMemorySettingsStorage()
    let settings = try nonDefaultSettings()
    SettingsPersistence(storage: storage).save(settings)

    // A second persistence instance proves the values came back through the store.
    let reloaded = SettingsPersistence(storage: storage).load()
    #expect(reloaded == settings)
    #expect(reloaded != AppSettings())
}

@Test func savingWritesExactlyTheLaunchKeySet() {
    let storage = InMemorySettingsStorage()
    SettingsPersistence(storage: storage).save(AppSettings())
    #expect(storage.storedKeys.sorted() == launchSettingKeys)
}

@Test func everyCorruptFieldFallsBackAlone() throws {
    let custom = try nonDefaultSettings()
    let defaults = AppSettings()
    let invalid = "not a stored value"
    let cases: [(key: String, corrupt: String, applyDefault: (inout AppSettings) -> Void)] = [
        ("gestures.enabled", invalid, { $0.gesturesEnabled = defaults.gesturesEnabled }),
        ("ratings.enabled", "1,x,5", { $0.enabledRatings = defaults.enabledRatings }),
        (
            "autoAdvance.destination", invalid,
            { $0.autoAdvance.destination = defaults.autoAdvance.destination }
        ),
        (
            "autoAdvance.trigger.rating", invalid,
            { $0.autoAdvance.triggers.rating = defaults.autoAdvance.triggers.rating }
        ),
        (
            "autoAdvance.trigger.reject", invalid,
            { $0.autoAdvance.triggers.reject = defaults.autoAdvance.triggers.reject }
        ),
        (
            "autoAdvance.trigger.colourLabel", invalid,
            { $0.autoAdvance.triggers.colourLabel = defaults.autoAdvance.triggers.colourLabel }
        ),
        ("detail.doubleTap", invalid, { $0.doubleTap = defaults.doubleTap }),
        (
            "detail.zoomedGestures", invalid,
            { $0.zoomedGestures = defaults.zoomedGestures }
        ),
        (
            "labels.extended", invalid,
            { $0.extendedColourLabelsEnabled = defaults.extendedColourLabelsEnabled }
        ),
        (
            "batch.confirmActions", invalid,
            { $0.confirmBatchActions = defaults.confirmBatchActions }
        ),
        (
            "rejects.folderName", ".hidden",
            { $0.rejectsFolderName = defaults.rejectsFolderName }
        ),
        ("rejects.moveEnabled", invalid, { $0.moveRejectsEnabled = defaults.moveRejectsEnabled }),
        (
            "groups.similarEnabled", invalid,
            { $0.similarGroupsEnabled = defaults.similarGroupsEnabled }
        ),
        (
            "groups.sharpnessHintsEnabled", invalid,
            { $0.groupSharpnessHintsEnabled = defaults.groupSharpnessHintsEnabled }
        ),
        (
            "groups.sensitivity", invalid,
            { $0.groupingSensitivity = defaults.groupingSensitivity }
        ),
        (
            "groups.timeWindow", invalid,
            { $0.groupingTimeWindow = defaults.groupingTimeWindow }
        ),
        (
            "appearance.mode", invalid,
            { $0.appearance.mode = defaults.appearance.mode }
        ),
        (
            "appearance.family", invalid,
            { $0.appearance.family = defaults.appearance.family }
        ),
        (
            "app.language", invalid,
            { $0.language = defaults.language }
        ),
        ("detail.photoDisplayMode", invalid, { $0.photoDisplayMode = nil }),
    ]
    // The table covers every persisted key, so a new key cannot skip the fallback rule.
    #expect(cases.map(\.key).sorted() == (launchSettingKeys + ["detail.photoDisplayMode"]).sorted())

    for (key, corrupt, applyDefault) in cases {
        let storage = InMemorySettingsStorage()
        let persistence = SettingsPersistence(storage: storage)
        persistence.save(custom)
        storage.setString(corrupt, forKey: key)

        var expected = custom
        applyDefault(&expected)
        #expect(persistence.load() == expected, "corrupt \(key)")
    }
}

@Test func malformedRatingListsFallBackToAllFive() throws {
    let custom = try nonDefaultSettings()
    let malformed = ["", "0", "1,", ",1", "1,6", "one", "1, 3", "1;3", "1,3,5,9"]
    for text in malformed {
        let storage = InMemorySettingsStorage()
        let persistence = SettingsPersistence(storage: storage)
        persistence.save(custom)
        storage.setString(text, forKey: "ratings.enabled")

        var expected = custom
        expected.enabledRatings = AppSettings().enabledRatings
        #expect(persistence.load() == expected, "ratings \(text)")
    }

    // Storage text from this version always loads back unchanged.
    let storage = InMemorySettingsStorage()
    let persistence = SettingsPersistence(storage: storage)
    persistence.save(custom)
    #expect(persistence.load().enabledRatings == custom.enabledRatings)
}

/// Storage written before the Appearance setting existed loads its launch defaults and keeps every
/// other stored value.
@Test func appearanceReadsItsDefaultsFromOlderStorage() {
    let storage = InMemorySettingsStorage()
    var older = AppSettings()
    older.gesturesEnabled = false
    older.extendedColourLabelsEnabled = true
    SettingsPersistence(storage: storage).save(older)
    // What the previous version wrote: every key it knew, and none of the Appearance keys.
    storage.setString(nil, forKey: "appearance.mode")
    storage.setString(nil, forKey: "appearance.family")

    var expected = older
    expected.appearance = AppearanceChoice()
    #expect(SettingsPersistence(storage: storage).load() == expected)
}

@Test func confirmBatchActionsDefaultsFalseWhenMissingAndRoundTripsAndResets() {
    let storage = InMemorySettingsStorage()
    var older = AppSettings()
    older.gesturesEnabled = false
    older.confirmBatchActions = true
    SettingsPersistence(storage: storage).save(older)
    storage.setString(nil, forKey: "batch.confirmActions")

    let loadedMissing = SettingsPersistence(storage: storage).load()
    #expect(!loadedMissing.confirmBatchActions)
    #expect(!loadedMissing.gesturesEnabled)

    let persistence = SettingsPersistence(storage: storage)
    var enabled = loadedMissing
    enabled.confirmBatchActions = true
    #expect(persistence.saveVerified(enabled))
    #expect(persistence.load().confirmBatchActions)

    #expect(persistence.saveVerified(AppSettings()))
    #expect(!persistence.load().confirmBatchActions)
}

@Test func groupSharpnessHintsDefaultsFalseWhenMissingAndRoundTripsAndResets() {
    let storage = InMemorySettingsStorage()
    var older = AppSettings()
    older.gesturesEnabled = false
    older.groupSharpnessHintsEnabled = true
    SettingsPersistence(storage: storage).save(older)
    storage.setString(nil, forKey: "groups.sharpnessHintsEnabled")

    let loadedMissing = SettingsPersistence(storage: storage).load()
    #expect(!loadedMissing.groupSharpnessHintsEnabled)
    #expect(!loadedMissing.gesturesEnabled)

    let persistence = SettingsPersistence(storage: storage)
    var enabled = loadedMissing
    enabled.groupSharpnessHintsEnabled = true
    #expect(persistence.saveVerified(enabled))
    #expect(persistence.load().groupSharpnessHintsEnabled)

    #expect(persistence.saveVerified(AppSettings()))
    #expect(!persistence.load().groupSharpnessHintsEnabled)
}

/// Legacy `appearance.matchSystem == "true"` (or absent/corrupt) resolves to System + Default, even
/// when an inactive old `appearance.theme` value is stored, without resetting unrelated settings.
@Test func legacySystemMatchingIgnoresInactiveStoredTheme() {
    for matchSystemValue in [Optional("true"), Optional("corrupt"), nil] {
        let storage = InMemorySettingsStorage()
        storage.setString("false", forKey: "gestures.enabled")
        storage.setString("true", forKey: "labels.extended")
        storage.setString(matchSystemValue, forKey: "appearance.matchSystem")
        storage.setString("nord", forKey: "appearance.theme")

        let loaded = SettingsPersistence(storage: storage).load()
        #expect(loaded.appearance == AppearanceChoice(mode: .system, family: .default))
        #expect(!loaded.gesturesEnabled)
        #expect(loaded.extendedColourLabelsEnabled)
    }
}

/// Legacy `appearance.matchSystem == "false"` maps every old manual theme to its family and
/// explicit Light/Dark mode without resetting unrelated settings.
@Test func legacyManualThemesMapToFamilyAndExplicitMode() {
    let legacyCases: [(theme: String, expected: AppearanceChoice)] = [
        ("light", AppearanceChoice(mode: .light, family: .default)),
        ("dark", AppearanceChoice(mode: .dark, family: .default)),
        ("catppuccin-latte", AppearanceChoice(mode: .light, family: .catppuccin)),
        ("catppuccin-mocha", AppearanceChoice(mode: .dark, family: .catppuccin)),
        ("darkroom", AppearanceChoice(mode: .dark, family: .darkroom)),
        ("night", AppearanceChoice(mode: .dark, family: .night)),
        ("nord", AppearanceChoice(mode: .dark, family: .nord)),
        ("gruvbox", AppearanceChoice(mode: .dark, family: .gruvbox)),
    ]

    for (legacyTheme, expectedChoice) in legacyCases {
        let storage = InMemorySettingsStorage()
        storage.setString("false", forKey: "gestures.enabled")
        storage.setString("false", forKey: "appearance.matchSystem")
        storage.setString(legacyTheme, forKey: "appearance.theme")

        let loaded = SettingsPersistence(storage: storage).load()
        #expect(loaded.appearance == expectedChoice, "legacy \(legacyTheme)")
        #expect(!loaded.gesturesEnabled)
    }

    // Unknown or missing legacy theme while matchSystem == "false" falls back to Light + Default.
    let invalidStorage = InMemorySettingsStorage()
    invalidStorage.setString("false", forKey: "appearance.matchSystem")
    invalidStorage.setString("unknown-theme", forKey: "appearance.theme")
    #expect(
        SettingsPersistence(storage: invalidStorage).load().appearance
            == AppearanceChoice(mode: .light, family: .default))

    // Once either new key is persisted, legacy keys no longer apply.
    let migratedStorage = InMemorySettingsStorage()
    migratedStorage.setString("false", forKey: "appearance.matchSystem")
    migratedStorage.setString("nord", forKey: "appearance.theme")
    migratedStorage.setString("system", forKey: "appearance.mode")
    migratedStorage.setString("catppuccin", forKey: "appearance.family")
    #expect(
        SettingsPersistence(storage: migratedStorage).load().appearance
            == AppearanceChoice(mode: .system, family: .catppuccin))
}

@Test func aNewSettingReadsItsDefaultWithoutMigration() {
    let storage = InMemorySettingsStorage()
    storage.setString("false", forKey: "gestures.enabled")
    storage.setString("from-a-later-version", forKey: "future.editorSetting")

    let loaded = SettingsPersistence(storage: storage).load()
    var expected = AppSettings()
    expected.gesturesEnabled = false
    #expect(loaded == expected)
    // Keys this version does not own are left for the version that does.
    #expect(storage.string(forKey: "future.editorSetting") == "from-a-later-version")
}

/// Values stored before the zoomed gestures and double-tap choices changed no longer name a case
/// of the new types, so each field loads its own default: the upgrade adopts `Rate & switch` and
/// `Zoom to focus` instead of carrying the old two-finger rating mode forward.
@Test func legacyZoomChoicesLoadTheirDefaults() {
    let storage = InMemorySettingsStorage()
    storage.setString("false", forKey: "gestures.enabled")
    storage.setString("zoom", forKey: "detail.doubleTap")
    storage.setString("twoFinger", forKey: "detail.zoomedRatingSwipe")
    storage.setString("true", forKey: "zoom.keepInDetail")

    let loaded = SettingsPersistence(storage: storage).load()
    #expect(loaded.doubleTap == .zoomToFocus)
    #expect(loaded.zoomedGestures == .rateAndSwitch)
    #expect(!loaded.gesturesEnabled)
}

@Test func saveVerificationConfirmsEveryStoredSetting() throws {
    let settings = try nonDefaultSettings()
    let storage = InMemorySettingsStorage()
    #expect(SettingsPersistence(storage: storage).saveVerified(settings))
    // The check is a real read-back, not the write's own success: another instance sees it.
    #expect(SettingsPersistence(storage: storage).load() == settings)
}

@Test func saveVerificationReportsStorageThatDropsTheWrite() throws {
    let settings = try nonDefaultSettings()
    let persistence = SettingsPersistence(storage: DroppingSettingsStorage())
    #expect(!persistence.saveVerified(settings))
    // Nothing reached storage, so the next launch sees the defaults rather than the change.
    #expect(persistence.load() == AppSettings())
}

@Test func savingTheDefaultsResetsEveryStoredSetting() throws {
    let storage = InMemorySettingsStorage()
    let persistence = SettingsPersistence(storage: storage)
    persistence.save(try nonDefaultSettings())
    #expect(persistence.load() != AppSettings())

    // The settings screen's Reset to defaults is this call: every key goes back to its launch
    // value, and the change is confirmed the same way as any other.
    #expect(persistence.saveVerified(AppSettings()))
    #expect(SettingsPersistence(storage: storage).load() == AppSettings())
    #expect(storage.storedKeys.sorted() == launchSettingKeys)
}

@Test func userDefaultsStorageRoundTripsUnderOneVersionedNamespace() throws {
    let suiteName = "clove.tests.settings.\(UUID().uuidString)"
    let suite = try #require(UserDefaults(suiteName: suiteName))
    defer { suite.removePersistentDomain(forName: suiteName) }

    let settings = try nonDefaultSettings()
    SettingsPersistence(storage: UserDefaultsSettingsStorage(suiteName: suiteName)).save(settings)
    #expect(
        SettingsPersistence(storage: UserDefaultsSettingsStorage(suiteName: suiteName)).load()
            == settings)

    let prefix = UserDefaultsSettingsStorage.keyPrefix
    let storedKeys = suite.dictionaryRepresentation().keys
        .filter { $0.hasPrefix(prefix) }
        .map { String($0.dropFirst(prefix.count)) }
        .sorted()
    #expect(storedKeys == (launchSettingKeys + ["detail.photoDisplayMode"]).sorted())
}
