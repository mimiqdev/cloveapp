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

    @Test func cullingSettingsIncludesBatchActionsConfirmationToggleAndPersists() async throws {
        let storage = SampleSettingsStorage()
        let persistence = SettingsPersistence(storage: storage)
        let store = SettingsStore(
            persistence: persistence,
            rememberedAdvanceStorage: storage,
            physicalMemory: 8 * 1024 * 1024 * 1024)
        #expect(!store.settings.confirmBatchActions)

        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let host = UIHostingController(
            rootView: List {
                CullingAndMarkingSettingsSections(showsCategoryTitle: false)
            }
            .listStyle(.insetGrouped)
            .environment(store)
            .environment(\.cloveTheme, .light))
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        try await waitForLayout("culling settings list did not settle") {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            guard
                let collection = self.findSubviews(ofType: UICollectionView.self, in: window).first
            else {
                return false
            }
            return collection.numberOfSections == 4
                && collection.numberOfItems(inSection: 3) == 1
        }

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

    @Test func resizingBrowseShellWhileOnSettingsPreservesWidthTransition() async throws {
        let model = BrowsingModel(library: TestLibrary.sample)
        model.openFolder()
        model.showSettings()
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let host = UIHostingController(
            rootView: BrowseShell(browsing: model).environment(SettingsStore.sample))
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 900, height: 1000)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }

        host.traitOverrides.horizontalSizeClass = .regular
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.state.route == .settings)

        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        host.traitOverrides.horizontalSizeClass = .compact
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.state.route == .settings)
    }

    @Test func systemAppearanceReaderTracksWindowSceneChangesAcrossWindowOverride() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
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
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 320, height: 480)
        // Simulate forced Light mode on the window while the scene changes underneath.
        window.overrideUserInterfaceStyle = .light
        let host = UIHostingController(
            rootView: SystemAppearanceReader { appearance in
                if reported.last != appearance { reported.append(appearance) }
            })
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        try await Task.sleep(for: .milliseconds(50))
        #expect(reported.last == .light)

        scene.traitOverrides.userInterfaceStyle = .dark
        try await Task.sleep(for: .milliseconds(50))
        #expect(reported.last == .dark)

        scene.traitOverrides.userInterfaceStyle = .light
        try await Task.sleep(for: .milliseconds(50))
        #expect(reported.last == .light)
    }

    @Test func rootViewTracksSceneAppearanceChangesWithNordAndSystemMode() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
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

        let store = SettingsStore(
            persistence: SettingsPersistence(storage: SampleSettingsStorage()),
            rememberedAdvanceStorage: SampleSettingsStorage(),
            physicalMemory: 8 * 1024 * 1024 * 1024)
        store.update {
            $0.appearance = AppearanceChoice(mode: .system, family: .nord)
        }

        let expectedLightCanvas = try renderedRGBA(CloveTheme.nordLight.tokens.canvas.color)
        let expectedDarkCanvas = try renderedRGBA(CloveTheme.nord.tokens.canvas.color)

        let host = UIHostingController(
            rootView: RootView(settings: store, library: TestLibrary()))
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        func rendersNordCanvas(_ expected: TileRGBA, expectLight: Bool) -> Bool {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            let pixels = windowPixels(from: window)
            let luminance = pixels.averageLuminance
            let matchesLuminance = expectLight ? luminance > 0.5 : luminance < 0.5
            let canvasPixel = pixels.pixel(x: 16, y: 120)
            return matchesLuminance && rgbaClose(canvasPixel, expected, tolerance: 16)
        }

        try await waitForLayout("RootView did not render Nord Light under Light scene traits") {
            rendersNordCanvas(expectedLightCanvas, expectLight: true)
        }

        scene.traitOverrides.userInterfaceStyle = .dark
        try await waitForLayout("RootView did not transition to Nord Dark under Dark scene traits")
        {
            rendersNordCanvas(expectedDarkCanvas, expectLight: false)
        }
        #expect(store.settings.appearance == AppearanceChoice(mode: .system, family: .nord))

        scene.traitOverrides.userInterfaceStyle = .light
        try await waitForLayout("RootView did not return to Nord Light under Light scene traits") {
            rendersNordCanvas(expectedLightCanvas, expectLight: true)
        }
        #expect(store.settings.appearance == AppearanceChoice(mode: .system, family: .nord))
    }

    @Test func wideSplitSeparatesSidebarAndDetailCardsFromDivider() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)

        for size in [
            CGSize(width: 1366, height: 1024),
            CGSize(width: 1024, height: 768),
            CGSize(width: 840, height: 680),
            CGSize(width: 680, height: 680),
        ] {
            let navigation = SettingsNavigationState()
            let framesBox = TestSettingsFramesBox()
            let host = UIHostingController(
                rootView: SettingsScreen(navigation: navigation, availableWidth: size.width)
                    .environment(SettingsStore.sample)
                    .environment(\.cloveTheme, .light)
                    .onPreferenceChange(HeaderControlFramesPreferenceKey.self) { frames in
                        framesBox.frames = frames
                    })
            host.traitOverrides.horizontalSizeClass = .regular
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: size)
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }

            try await waitForLayout("wide split layout did not stabilize at \(size)") {
                host.view.setNeedsLayout()
                host.view.layoutIfNeeded()
                let collections = self.findSubviews(ofType: UICollectionView.self, in: window)
                return framesBox.frames["clove.settings.wideDivider"] != nil
                    && framesBox.frames["clove.settings.sidebarTitle"] != nil
                    && framesBox.frames["clove.settings.detailTitle"] != nil
                    && framesBox.frames["clove.settings.done"] != nil
                    && SettingsCategory.allCases.allSatisfy {
                        framesBox.frames["\($0.identifier).title"] != nil
                    }
                    && collections.count == 2
                    && collections.allSatisfy { !$0.visibleCells.isEmpty }
            }

            let divider = try #require(framesBox.frames["clove.settings.wideDivider"])
            #expect(divider.width > 0 && divider.width <= 1)

            let sidebarTitle = try #require(framesBox.frames["clove.settings.sidebarTitle"])
            #expect(sidebarTitle.minX >= 20 - 0.5)
            #expect(divider.minX - sidebarTitle.maxX >= 20 - 0.5)

            let doneFrame = try #require(framesBox.frames["clove.settings.done"])
            #expect(doneFrame.minX > divider.maxX)
            #expect(size.width - doneFrame.maxX >= 20 - 0.5)

            let collections = findSubviews(ofType: UICollectionView.self, in: window)
                .sorted {
                    $0.convert($0.bounds, to: window).minX
                        < $1.convert($1.bounds, to: window).minX
                }
            let sidebarCollection = try #require(collections.first)
            let detailCollection = try #require(collections.last)
            let sidebarCollectionFrame = sidebarCollection.convert(
                sidebarCollection.bounds, to: window)
            let detailCollectionFrame = detailCollection.convert(
                detailCollection.bounds, to: window)

            // Both Lists span cleanly to the divider so gutters stay touchable and scroll
            // indicators are not clipped inward against the cards.
            #expect(abs(sidebarCollectionFrame.maxX - divider.minX) <= 1)
            #expect(abs(detailCollectionFrame.minX - divider.maxX) <= 1)
            #expect(sidebarCollection.contentSize.width <= sidebarCollection.bounds.width + 1)
            #expect(detailCollection.contentSize.width <= detailCollection.bounds.width + 1)

            let expectedSheet = try renderedRGBA(CloveTheme.light.tokens.sheet.color)
            let expectedCard = try renderedRGBA(CloveTheme.light.tokens.card.color)
            let windowSnapshot = windowPixels(from: window)

            let sidebarCells = sidebarCollection.visibleCells.sorted {
                $0.frame.minY < $1.frame.minY
            }
            #expect(sidebarCells.count == SettingsCategory.allCases.count + 1)
            for (index, cell) in sidebarCells.enumerated() {
                let cellFrame = cell.convert(cell.bounds, to: window)
                #expect(cellFrame.minX >= 14)
                #expect(divider.minX - cellFrame.maxX >= 19.5)
                #expect(cellFrame.height <= 56)

                // Only the selected category carries a card background; other sidebar rows and
                // Reset sit directly on `surface/sheet`.
                let sampleX = Int((cellFrame.maxX - 8).rounded())
                let sampleY = Int(cellFrame.midY.rounded())
                let pixel = windowSnapshot.pixel(x: sampleX, y: sampleY)
                if index == 0 {
                    assertRGBAClose(pixel, expectedCard, "selected sidebar row card background")
                } else {
                    assertRGBAClose(pixel, expectedSheet, "unselected sidebar row sits on sheet")
                }
            }

            let firstSidebarCell = try #require(sidebarCells.first)
                .convert(try #require(sidebarCells.first).bounds, to: window)
            try verifySidebarTitlesSingleLineAndUntruncated(
                frames: framesBox.frames,
                selected: navigation.selectedCategory,
                cardMaxX: firstSidebarCell.maxX)

            let appearanceTitle = try #require(framesBox.frames["clove.settings.detailTitle"])
            #expect(appearanceTitle.minX - divider.maxX >= 19.5)

            let appearanceDetailCells = detailCollection.visibleCells.sorted {
                $0.frame.minY < $1.frame.minY
            }
            #expect(!appearanceDetailCells.isEmpty)
            for cell in appearanceDetailCells {
                let cellFrame = cell.convert(cell.bounds, to: window)
                #expect(cellFrame.minX - divider.maxX >= 19.5)
                #expect(size.width - cellFrame.maxX >= 19.5)
                #expect(cellFrame.width <= 640.5)
            }
            let firstDetailCell = try #require(appearanceDetailCells.first)
                .convert(try #require(appearanceDetailCells.first).bounds, to: window)
            let sidebarGap = divider.minX - firstSidebarCell.maxX
            let detailGap = firstDetailCell.minX - divider.maxX
            #expect(abs(sidebarGap - detailGap) <= 1)

            // Switch to Culling & marking (long selected title + dual section header).
            navigation.selectCategory(.cullingAndMarking, wide: true)
            try await waitForLayout("culling detail did not update at \(size)") {
                host.view.setNeedsLayout()
                host.view.layoutIfNeeded()
                guard let currentTitle = framesBox.frames["clove.settings.detailTitle"] else {
                    return false
                }
                let updatedCollections = self.findSubviews(
                    ofType: UICollectionView.self, in: window
                ).sorted {
                    $0.convert($0.bounds, to: window).minX
                        < $1.convert($1.bounds, to: window).minX
                }
                return currentTitle.width > appearanceTitle.width + 10
                    && updatedCollections.count == 2
                    && !updatedCollections[1].visibleCells.isEmpty
            }

            try verifySidebarTitlesSingleLineAndUntruncated(
                frames: framesBox.frames,
                selected: .cullingAndMarking,
                cardMaxX: firstSidebarCell.maxX)

            let cullingTitle = try #require(framesBox.frames["clove.settings.detailTitle"])
            #expect(cullingTitle.minX - divider.maxX >= 19.5)

            let updatedDetailCollection = try #require(
                findSubviews(ofType: UICollectionView.self, in: window)
                    .sorted {
                        $0.convert($0.bounds, to: window).minX
                            < $1.convert($1.bounds, to: window).minX
                    }
                    .last)
            for cell in updatedDetailCollection.visibleCells {
                let cellFrame = cell.convert(cell.bounds, to: window)
                #expect(cellFrame.minX - divider.maxX >= 19.5)
                #expect(size.width - cellFrame.maxX >= 19.5)
                #expect(cellFrame.width <= 640.5)
            }
        }
    }

    @Test func wideSplitDetailCardsKeepRoundedRightCornersWithoutSeparatorBleed() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)

        struct Case {
            let size: CGSize
            let leadingSafeArea: CGFloat
            let trailingSafeArea: CGFloat
            let theme: CloveTheme
            let label: String

            init(
                size: CGSize,
                leadingSafeArea: CGFloat = 0,
                trailingSafeArea: CGFloat = 0,
                theme: CloveTheme,
                label: String
            ) {
                self.size = size
                self.leadingSafeArea = leadingSafeArea
                self.trailingSafeArea = trailingSafeArea
                self.theme = theme
                self.label = label
            }
        }

        let boundary680Label = "1036x768 (detailPane=680) trailingSafeArea=59 light"
        let boundary681Label = "1037x768 (detailPane=681) trailingSafeArea=59 light"

        let cases: [Case] = [
            Case(size: CGSize(width: 680, height: 680), theme: .light, label: "680x680 light"),
            Case(size: CGSize(width: 840, height: 680), theme: .light, label: "840x680 light"),
            Case(size: CGSize(width: 1024, height: 768), theme: .light, label: "1024x768 light"),
            Case(size: CGSize(width: 1366, height: 1024), theme: .light, label: "1366x1024 light"),
            Case(
                size: CGSize(width: 1024, height: 768), trailingSafeArea: 59, theme: .light,
                label: "1024x768 trailingSafeArea=59 light"),
            Case(
                size: CGSize(width: 932, height: 430), trailingSafeArea: 59, theme: .light,
                label: "932x430 trailingSafeArea=59 light"),
            Case(
                size: CGSize(width: 1036, height: 768), trailingSafeArea: 59, theme: .light,
                label: boundary680Label),
            Case(
                size: CGSize(width: 1037, height: 768), trailingSafeArea: 59, theme: .light,
                label: boundary681Label),
            Case(
                size: CGSize(width: 1366, height: 1024), trailingSafeArea: 59, theme: .dark,
                label: "1366x1024 trailingSafeArea=59 dark"),
            Case(
                size: CGSize(width: 932, height: 430), leadingSafeArea: 59, theme: .light,
                label: "932x430 leadingSafeArea=59 light"),
            Case(
                size: CGSize(width: 1024, height: 768), leadingSafeArea: 59, theme: .light,
                label: "1024x768 leadingSafeArea=59 light"),
        ]

        var recordedDetailCardWidths: [String: CGFloat] = [:]

        for testCase in cases {
            let navigation = SettingsNavigationState()
            let framesBox = TestSettingsFramesBox()
            let colorScheme: ColorScheme = testCase.theme.appearance == .dark ? .dark : .light
            let host = UIHostingController(
                rootView: SettingsScreen(
                    navigation: navigation, availableWidth: testCase.size.width
                )
                .environment(SettingsStore.sample)
                .environment(\.cloveTheme, testCase.theme)
                .environment(\.colorScheme, colorScheme)
                .onPreferenceChange(HeaderControlFramesPreferenceKey.self) { frames in
                    framesBox.frames = frames
                })
            host.traitOverrides.horizontalSizeClass = .regular
            host.overrideUserInterfaceStyle =
                testCase.theme.appearance == .dark ? .dark : .light
            if testCase.leadingSafeArea > 0 || testCase.trailingSafeArea > 0 {
                host.additionalSafeAreaInsets = UIEdgeInsets(
                    top: 0,
                    left: testCase.leadingSafeArea,
                    bottom: 0,
                    right: testCase.trailingSafeArea)
            }

            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: testCase.size)
            window.overrideUserInterfaceStyle =
                testCase.theme.appearance == .dark ? .dark : .light
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }

            try await waitForLayout(
                "wide split layout did not stabilize for \(testCase.label)"
            ) {
                host.view.setNeedsLayout()
                host.view.layoutIfNeeded()
                let collections = self.findSubviews(ofType: UICollectionView.self, in: window)
                guard collections.count == 2 else { return false }
                let sorted = collections.sorted {
                    $0.convert($0.bounds, to: window).minX
                        < $1.convert($1.bounds, to: window).minX
                }
                let sidebar = sorted[0]
                let detail = sorted[1]
                return framesBox.frames["clove.settings.wideDivider"] != nil
                    && framesBox.frames["clove.settings.sidebarTitle"] != nil
                    && framesBox.frames["clove.settings.done"] != nil
                    && sidebar.numberOfSections >= 1
                    && sidebar.cellForItem(at: IndexPath(item: 0, section: 0)) != nil
                    && detail.numberOfSections >= 1
                    && detail.numberOfItems(inSection: 0) == 3
                    && detail.cellForItem(at: IndexPath(item: 0, section: 0)) != nil
                    && detail.cellForItem(at: IndexPath(item: 1, section: 0)) != nil
                    && detail.cellForItem(at: IndexPath(item: 2, section: 0)) != nil
            }

            let divider = try #require(framesBox.frames["clove.settings.wideDivider"])
            let sidebarTitle = try #require(framesBox.frames["clove.settings.sidebarTitle"])
            let doneFrame = try #require(framesBox.frames["clove.settings.done"])
            let leadingSafeMinX = host.view.safeAreaInsets.left
            let trailingSafeMaxX = testCase.size.width - host.view.safeAreaInsets.right
            #expect(
                sidebarTitle.minX - leadingSafeMinX >= 19.5,
                "\(testCase.label): Settings sidebar title (\(sidebarTitle.minX)) encroaches on leading safe area (\(leadingSafeMinX))"
            )
            #expect(
                trailingSafeMaxX - doneFrame.maxX >= 19.5,
                "\(testCase.label): Done button encroaches on trailing safe area")

            let collections = findSubviews(ofType: UICollectionView.self, in: window)
                .sorted {
                    $0.convert($0.bounds, to: window).minX
                        < $1.convert($1.bounds, to: window).minX
                }
            let sidebarCollection = try #require(collections.first)
            let detailCollection = try #require(collections.last)

            let expectedSheet = try renderedRGBA(testCase.theme.tokens.sheet.color)
            let expectedCard = try renderedRGBA(testCase.theme.tokens.card.color)
            let snapshot = windowPixels(from: window)

            // Verify selected sidebar pill stays clear of any leading safe area and retains
            // rounded left corners + divider gap.
            let selectedSidebarCell = try #require(
                sidebarCollection.cellForItem(at: IndexPath(item: 0, section: 0)))
            let selectedSidebarFrame = selectedSidebarCell.convert(
                selectedSidebarCell.bounds, to: window)
            #expect(
                selectedSidebarFrame.minX - leadingSafeMinX >= 19.5,
                "\(testCase.label): sidebar cell minX (\(selectedSidebarFrame.minX)) encroaches on leading safe area (\(leadingSafeMinX))"
            )
            #expect(
                divider.minX - selectedSidebarFrame.maxX >= 19.5,
                "\(testCase.label): sidebar cell trailing gap < 19.5")
            let sidebarBodyX = Int(selectedSidebarFrame.minX.rounded()) + 4
            let sidebarBodyY = Int(selectedSidebarFrame.midY.rounded())
            assertRGBAClose(
                snapshot.pixel(x: sidebarBodyX, y: sidebarBodyY), expectedCard,
                "\(testCase.label): selected sidebar pill body near left edge")
            assertRGBAClose(
                snapshot.pixel(
                    x: Int(selectedSidebarFrame.minX.rounded()) + 1,
                    y: Int(selectedSidebarFrame.minY.rounded()) + 1),
                expectedSheet,
                "\(testCase.label): selected sidebar pill top-left corner should be rounded (sheet)"
            )
            assertRGBAClose(
                snapshot.pixel(
                    x: Int(selectedSidebarFrame.minX.rounded()) + 1,
                    y: Int(selectedSidebarFrame.maxY.rounded()) - 2),
                expectedSheet,
                "\(testCase.label): selected sidebar pill bottom-left corner should be rounded (sheet)"
            )

            for cell in detailCollection.visibleCells {
                let cellFrame = cell.convert(cell.bounds, to: window)
                #expect(
                    cellFrame.minX - divider.maxX >= 19.5,
                    "\(testCase.label): detail cell minX gap < 19.5")
                #expect(
                    trailingSafeMaxX - cellFrame.maxX >= 19.5,
                    "\(testCase.label): detail cell maxX (\(cellFrame.maxX)) inside trailing safe area (\(trailingSafeMaxX))"
                )
                #expect(
                    cellFrame.width <= 640.5,
                    "\(testCase.label): detail cell width (\(cellFrame.width)) > 640.5")
            }

            let firstCell = try #require(
                detailCollection.cellForItem(at: IndexPath(item: 0, section: 0)))
            let middleCell = try #require(
                detailCollection.cellForItem(at: IndexPath(item: 1, section: 0)))
            let lastCell = try #require(
                detailCollection.cellForItem(at: IndexPath(item: 2, section: 0)))
            let firstFrame = firstCell.convert(firstCell.bounds, to: window)
            let middleFrame = middleCell.convert(middleCell.bounds, to: window)
            let lastFrame = lastCell.convert(lastCell.bounds, to: window)
            recordedDetailCardWidths[testCase.label] = firstFrame.width

            // Verify card body near the right edge across multiple rows so right-edge curvature
            // is contrasted against filled card interior rather than empty sheet space.
            let bodyX = Int(firstFrame.maxX.rounded()) - 4
            assertRGBAClose(
                snapshot.pixel(x: bodyX, y: Int(firstFrame.midY.rounded())), expectedCard,
                "\(testCase.label): row 0 card body near right edge")
            assertRGBAClose(
                snapshot.pixel(x: bodyX, y: Int(middleFrame.midY.rounded())), expectedCard,
                "\(testCase.label): row 1 card body near right edge")

            // Top-right and bottom-right outer corner pixels must show `surface/sheet`
            // (rounded corners intact, not flat-clipped `card`).
            let rightEdge = Int(firstFrame.maxX.rounded())
            let topEdge = Int(firstFrame.minY.rounded())
            let bottomEdge = Int(lastFrame.maxY.rounded())
            assertRGBAClose(
                snapshot.pixel(x: rightEdge - 1, y: topEdge + 1), expectedSheet,
                "\(testCase.label): top-right outer corner (1,1) should be rounded (sheet)")
            assertRGBAClose(
                snapshot.pixel(x: rightEdge - 2, y: topEdge + 2), expectedSheet,
                "\(testCase.label): top-right corner arc (2,2) should be rounded (sheet)")
            assertRGBAClose(
                snapshot.pixel(x: rightEdge - 1, y: bottomEdge - 2), expectedSheet,
                "\(testCase.label): bottom-right outer corner (1,2) should be rounded (sheet)")
            assertRGBAClose(
                snapshot.pixel(x: rightEdge - 2, y: bottomEdge - 3), expectedSheet,
                "\(testCase.label): bottom-right corner arc (2,3) should be rounded (sheet)")

            // Scan every column from `maxX + 2` through `maxX + 24` across the section's vertical
            // span so even a short separator overflow cannot hide in the trailing gutter.
            let minY = max(0, topEdge)
            let maxY = min(Int(testCase.size.height) - 1, bottomEdge)
            let scanStartX = rightEdge + 2
            let scanEndX = min(rightEdge + 24, Int(testCase.size.width) - 1)
            if scanStartX <= scanEndX {
                var mismatch: (x: Int, y: Int, pixel: TileRGBA)?
                outer: for sampleX in scanStartX...scanEndX {
                    for y in minY...maxY {
                        let pixel = snapshot.pixel(x: sampleX, y: y)
                        if !rgbaClose(pixel, expectedSheet, tolerance: 6) {
                            mismatch = (sampleX, y, pixel)
                            break outer
                        }
                    }
                }
                #expect(
                    mismatch == nil,
                    "\(testCase.label): separator/card bleed at x=\(mismatch?.x ?? -1) (maxX+\((mismatch?.x ?? rightEdge) - rightEdge)), y=\(mismatch?.y ?? -1): actual \(String(describing: mismatch?.pixel)) != expected sheet \(expectedSheet)"
                )
            }
        }

        let width680 = try #require(recordedDetailCardWidths[boundary680Label])
        let width681 = try #require(recordedDetailCardWidths[boundary681Label])
        #expect(
            abs(width680 - width681) <= 1,
            "detail card width jumped across 680/681 threshold: \(width680) vs \(width681)")
    }

    private func verifySidebarTitlesSingleLineAndUntruncated(
        frames: [String: CGRect],
        selected: SettingsCategory,
        cardMaxX: CGFloat
    ) throws {
        let baseBodyFont = UIFont.preferredFont(forTextStyle: .body)
        for category in SettingsCategory.allCases {
            let titleFrame = try #require(frames["\(category.identifier).title"])
            let weight: UIFont.Weight = category == selected ? .medium : .regular
            let font = UIFont.systemFont(ofSize: baseBodyFont.pointSize, weight: weight)
            let expectedSize = (category.title as NSString).size(withAttributes: [.font: font])

            #expect(titleFrame.height <= ceil(font.lineHeight) + 4)
            #expect(titleFrame.width >= floor(expectedSize.width) - 2)
            #expect(titleFrame.maxX <= cardMaxX - 8)
        }
    }

    private func waitForLayout(
        _ message: String,
        timeout: Duration = .seconds(3),
        condition: @MainActor () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            if ContinuousClock.now >= deadline {
                Issue.record(Comment(rawValue: message))
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    private func findSubviews<T: UIView>(ofType type: T.Type, in root: UIView) -> [T] {
        var matches: [T] = []
        if let match = root as? T { matches.append(match) }
        for subview in root.subviews {
            matches.append(contentsOf: findSubviews(ofType: type, in: subview))
        }
        return matches
    }

    @Test func pairedThemeTileMatchesReferenceGeometryAndRendersLightDarkMiniCards() throws {
        #expect(ThemeTile.tileSize == CGSize(width: 108, height: 94))
        #expect(ThemeTile.previewSize == CGSize(width: 108, height: 68))
        #expect(ThemeTile.previewCornerRadius == 10)
        #expect(ThemeTile.previewPadding == 4)
        #expect(ThemeTile.cardGap == 4)
        #expect(ThemeTile.cardSize == CGSize(width: 48, height: 60))
        #expect(ThemeTile.cardCornerRadius == 6)
        #expect(ThemeTile.selectionBorderWidth == 1.5)

        let hosted = UIHostingController(
            rootView: ThemeTile(family: .catppuccin, isSelected: true)
                .environment(\.cloveTheme, .light))
        let fittedSize = hosted.sizeThatFits(in: CGSize(width: 400, height: 400))
        #expect(abs(fittedSize.width - 108) <= 0.5)
        #expect(abs(fittedSize.height - 94) <= 1.0)

        let lightSample = try renderTilePixels(
            ThemeTile(family: .catppuccin, isSelected: false),
            theme: .light)
        let darkSelectedSample = try renderTilePixels(
            ThemeTile(family: .catppuccin, isSelected: true),
            theme: .dark)
        let lightSelectedSample = try renderTilePixels(
            ThemeTile(family: .catppuccin, isSelected: true),
            theme: .light)

        // Left mini-card stage uses Catppuccin Latte (`stage` = #DCE0E8), right uses Mocha (#11111B).
        let expectedLatteStage = try renderedRGBA(
            ThemeFamily.catppuccin.lightTheme.tokens.stage.color)
        let expectedMochaStage = try renderedRGBA(
            ThemeFamily.catppuccin.darkTheme.tokens.stage.color)
        assertRGBAClose(lightSample.pixel(x: 20, y: 40), expectedLatteStage, "left mini-card stage")
        assertRGBAClose(
            lightSample.pixel(x: 196, y: 40), expectedMochaStage, "right mini-card stage")

        // Sample photo pixels stay identical across Light/Dark mini-cards and active themes.
        let leftPhotoPixel = lightSample.pixel(x: 56, y: 46)
        let rightPhotoPixel = lightSample.pixel(x: 160, y: 46)
        let darkThemeLeftPhotoPixel = darkSelectedSample.pixel(x: 56, y: 46)
        assertRGBAClose(leftPhotoPixel, rightPhotoPixel, "photo untinted between light/dark")
        assertRGBAClose(
            leftPhotoPixel, darkThemeLeftPhotoPixel, "photo untinted across active themes")

        // Selected tile renders the 1.5 pt accent selection border and bottom-right checkmark badge.
        let expectedLightAccent = try renderedRGBA(CloveTheme.light.tokens.accent.color)
        let expectedDarkAccent = try renderedRGBA(CloveTheme.dark.tokens.accent.color)
        assertRGBAClose(
            lightSelectedSample.pixel(x: 108, y: 1), expectedLightAccent,
            "selected light border top")
        assertRGBAClose(
            darkSelectedSample.pixel(x: 108, y: 1), expectedDarkAccent,
            "selected dark border top")

        // Badge area near bottom-right corner of 108 x 68 preview frame (scale 2 => 216 x 136):
        // unselected shows Mocha canvas (#1E1E2E), selected shows accent circle + white glyph.
        let unselectedCornerRegion = (182...202).flatMap { x in
            (102...122).map { y in lightSample.pixel(x: x, y: y) }
        }
        let selectedCornerRegion = (182...202).flatMap { x in
            (102...122).map { y in lightSelectedSample.pixel(x: x, y: y) }
        }
        #expect(!unselectedCornerRegion.contains { rgbaClose($0, expectedLightAccent) })
        #expect(selectedCornerRegion.contains { rgbaClose($0, expectedLightAccent) })
        #expect(
            selectedCornerRegion.contains {
                rgbaClose($0, TileRGBA(r: 255, g: 255, b: 255, a: 255), tolerance: 24)
            })
    }

    @Test func themePickerLayoutAdaptsAcrossWidthsWithoutHorizontalOverflow() {
        let narrow = ThemePickerLayout.resolve(availableWidth: 280)
        #expect(narrow.scale < 1)
        #expect(
            3 * narrow.tileWidth + 2 * narrow.columnSpacing <= 280.01)

        let compact375 = ThemePickerLayout.resolve(availableWidth: 335)
        #expect(compact375.scale < 1)
        #expect(
            3 * compact375.tileWidth + 2 * compact375.columnSpacing <= 335.01)

        let standard390 = ThemePickerLayout.resolve(availableWidth: 350)
        #expect(standard390.scale == 1)
        #expect(standard390.tileWidth == 108)
        #expect(abs(standard390.columnSpacing - 13) <= 0.01)
        #expect(
            3 * standard390.tileWidth + 2 * standard390.columnSpacing <= 350.01)

        let phone402 = ThemePickerLayout.resolve(availableWidth: 370)
        #expect(phone402.scale == 1)
        #expect(phone402.tileWidth == 108)
        #expect(abs(phone402.columnSpacing - 23) <= 0.01)
        #expect(3 * phone402.tileWidth + 2 * phone402.columnSpacing <= 370.01)

        let wideSplit = ThemePickerLayout.resolve(availableWidth: 364)
        #expect(wideSplit.scale == 1)
        #expect(wideSplit.tileWidth == 108)
        #expect(wideSplit.columnSpacing <= ThemePickerLayout.maxColumnSpacing)

        let ipad = ThemePickerLayout.resolve(availableWidth: 640)
        #expect(ipad.scale == 1)
        #expect(ipad.tileWidth == 108)
        #expect(ipad.columnSpacing == ThemePickerLayout.maxColumnSpacing)
    }

    @Test func appearanceSettingsUsesSeparateCheckmarkListAndInsetGroupedThemeCard() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let store = SettingsStore(
            persistence: SettingsPersistence(storage: SampleSettingsStorage()),
            rememberedAdvanceStorage: SampleSettingsStorage(),
            physicalMemory: 8 * 1024 * 1024 * 1024)

        for theme in [CloveTheme.light, .dark, .darkroom] {
            let expectedSheet = try renderedRGBA(theme.tokens.sheet.color)
            let expectedCard = try renderedRGBA(theme.tokens.card.color)
            let expectedAccent = try renderedRGBA(theme.tokens.accent.color)

            for width in [CGFloat(320), CGFloat(390), CGFloat(680), CGFloat(1024)] {
                let host = UIHostingController(
                    rootView: List {
                        AppearanceSettingsSections(showsCategoryTitle: width >= 680)
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                    .background(Color.clove.surface.sheet)
                    .environment(store)
                    .environment(\.cloveTheme, theme)
                    .environment(
                        \.colorScheme, theme.appearance == .dark ? .dark : .light))
                host.traitOverrides.horizontalSizeClass = width >= 680 ? .regular : .compact
                host.overrideUserInterfaceStyle = theme.appearance == .dark ? .dark : .light

                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(x: 0, y: 0, width: width, height: 844)
                window.overrideUserInterfaceStyle = theme.appearance == .dark ? .dark : .light
                window.rootViewController = host
                window.makeKeyAndVisible()
                defer {
                    window.isHidden = true
                    window.rootViewController = nil
                }

                try await waitForLayout(
                    "appearance settings list did not settle at width \(width) for \(theme.id)"
                ) {
                    host.view.setNeedsLayout()
                    host.view.layoutIfNeeded()
                    guard
                        let collection = self.findSubviews(
                            ofType: UICollectionView.self, in: window
                        ).first,
                        collection.numberOfSections == 2,
                        collection.numberOfItems(inSection: 0) == 3,
                        collection.numberOfItems(inSection: 1) == 1,
                        let themeCell = collection.cellForItem(
                            at: IndexPath(item: 0, section: 1))
                    else {
                        return false
                    }
                    let cellFrame = themeCell.convert(themeCell.bounds, to: window)
                    guard cellFrame.width > 0, cellFrame.height > 0 else { return false }
                    let snapshot = self.windowPixels(from: window)
                    let scanY = Int(cellFrame.minY.rounded()) + 24
                    let minX = Int(cellFrame.minX.rounded())
                    let maxX = Int(cellFrame.maxX.rounded())
                    return (minX + 2..<maxX - 2).contains { x in
                        !self.rgbaClose(
                            snapshot.pixel(x: x, y: scanY), expectedCard, tolerance: 8)
                    }
                }

                let collection = try #require(
                    findSubviews(ofType: UICollectionView.self, in: window).first)
                #expect(collection.numberOfSections == 2)
                #expect(collection.numberOfItems(inSection: 0) == 3)
                #expect(collection.numberOfItems(inSection: 1) == 1)
                #expect(collection.contentSize.width <= collection.bounds.width + 1)

                // Section 1 (THEME) row sits inside a standard native `.insetGrouped` card with
                // `theme.tokens.card.color` fill and 16 pt padding so tiles never clip on corners.
                let themeCell = try #require(
                    collection.cellForItem(at: IndexPath(item: 0, section: 1)))
                let cellFrame = themeCell.convert(themeCell.bounds, to: window)
                let snapshot = windowPixels(from: window)
                let minX = Int(cellFrame.minX.rounded())
                let maxX = Int(cellFrame.maxX.rounded())
                let minY = Int(cellFrame.minY.rounded())

                assertRGBAClose(
                    snapshot.pixel(x: minX + 1, y: minY + 1), expectedSheet,
                    "\(theme.id) width \(width): theme card top-left corner should show sheet")
                assertRGBAClose(
                    snapshot.pixel(x: minX + 10, y: minY + 10), expectedCard,
                    "\(theme.id) width \(width): theme card padding should keep tile clear of corner clip"
                )
                assertRGBAClose(
                    snapshot.pixel(x: maxX - 10, y: minY + 10), expectedCard,
                    "\(theme.id) width \(width): theme card top-right padding should be card")

                // Default tile is selected: verify no accent stroke touches the outer 12 pt card
                // margin and verify symmetric horizontal centering across the card.
                let scanY = minY + 24
                var leftTileX: Int?
                var rightTileX: Int?
                for x in (minX + 2)..<(maxX - 2) {
                    let px = snapshot.pixel(x: x, y: scanY)
                    if !rgbaClose(px, expectedCard, tolerance: 8) {
                        if leftTileX == nil { leftTileX = x }
                        rightTileX = x
                    }
                    if x < minX + 12 || x > maxX - 12 {
                        #expect(
                            !rgbaClose(px, expectedAccent, tolerance: 16),
                            "\(theme.id) width \(width): tile accent reached x=\(x) inside corner clip margin"
                        )
                    }
                }
                let firstContentX = try #require(leftTileX)
                let lastContentX = try #require(rightTileX)
                let leftMargin = firstContentX - minX
                let rightMargin = maxX - 1 - lastContentX
                #expect(
                    leftMargin >= 15,
                    "\(theme.id) width \(width): left tile margin \(leftMargin) < 15")
                #expect(
                    rightMargin >= 15,
                    "\(theme.id) width \(width): right tile margin \(rightMargin) < 15")
                #expect(
                    abs(leftMargin - rightMargin) <= 3,
                    "\(theme.id) width \(width): theme grid not centered (left \(leftMargin) vs right \(rightMargin))"
                )
            }
        }
    }

    @Test func compactHomeGroupsWorkspaceAndWorkflowWithSubtitlesAndNeutralReset() async throws {
        #expect(
            SettingsCategoryGroup.workspace.categories == [
                .appearance, .language, .browsingAndGroups, .photoDisplay,
            ])
        #expect(SettingsCategoryGroup.workflow.categories == [.cullingAndMarking, .moveRejects])
        #expect(
            SettingsCategory.allCases
                == SettingsCategoryGroup.workspace.categories
                + SettingsCategoryGroup.workflow.categories)
        for category in SettingsCategory.allCases {
            #expect(!category.subtitle(language: .english).isEmpty)
        }

        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let host = UIHostingController(
            rootView: NavigationStack {
                SettingsScreen(availableWidth: 390)
            }
            .environment(SettingsStore.sample)
            .environment(\.cloveTheme, .light))
        host.traitOverrides.horizontalSizeClass = .compact
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        try await waitForLayout("compact settings home did not settle") {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            guard
                let collection = self.findSubviews(ofType: UICollectionView.self, in: window).first
            else {
                return false
            }
            return collection.numberOfSections == 3
                && collection.numberOfItems(inSection: 0) == 4
                && collection.numberOfItems(inSection: 1) == 2
                && collection.numberOfItems(inSection: 2) == 1
        }

        let collection = try #require(
            findSubviews(ofType: UICollectionView.self, in: window).first)
        #expect(collection.numberOfSections == 3)
        #expect(collection.numberOfItems(inSection: 0) == 4)
        #expect(collection.numberOfItems(inSection: 1) == 2)
        #expect(collection.numberOfItems(inSection: 2) == 1)
    }

    @Test func compactSubpagesUseLargeNavigationBarTitleMode() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)

        for root in [
            AnyView(SettingsCategoryScreen(category: .photoDisplay)),
            AnyView(SettingsSubpageScreen(subpage: .ratingScale)),
            AnyView(SettingsSubpageScreen(subpage: .autoAdvanceDestination)),
        ] {
            let navController = UINavigationController(
                rootViewController: UIHostingController(
                    rootView: root.environment(SettingsStore.sample)))
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = navController
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }

            try await waitForLayout("compact subpage navigation did not settle") {
                navController.view.setNeedsLayout()
                navController.view.layoutIfNeeded()
                return navController.topViewController?.navigationItem.largeTitleDisplayMode
                    == .always
            }
        }
    }

    @Test func photoDisplayAndRatingScaleAndSubpageSectionsMatchFigma() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let store = SettingsStore(
            persistence: SettingsPersistence(storage: SampleSettingsStorage()),
            rememberedAdvanceStorage: SampleSettingsStorage(),
            physicalMemory: 8 * 1024 * 1024 * 1024)

        // Photo display: SHOW PHOTOS AS section with 2 checkmark rows (Camera preview, RAW).
        do {
            let host = UIHostingController(
                rootView: List {
                    PhotoDisplaySettingsSections(showsCategoryTitle: false)
                }
                .listStyle(.insetGrouped)
                .environment(store)
                .environment(\.cloveTheme, .light))
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }

            try await waitForLayout("photo display list did not settle") {
                host.view.setNeedsLayout()
                host.view.layoutIfNeeded()
                guard
                    let collection = self.findSubviews(ofType: UICollectionView.self, in: window)
                        .first
                else {
                    return false
                }
                return collection.numberOfSections == 1
                    && collection.numberOfItems(inSection: 0) == 2
            }
        }

        // Rating scale rows render 1...5 filled stars only (width grows monotonically from 1 to 5).
        var starRowWidths: [CGFloat] = []
        for count in 1...5 {
            let rowHost = UIHostingController(
                rootView: CumulativeRatingStarsRow(starCount: count, isEnabled: true)
                    .environment(\.cloveTheme, .light))
            let fitted = rowHost.sizeThatFits(in: CGSize(width: 400, height: 100))
            starRowWidths.append(fitted.width)
        }
        for index in 1..<starRowWidths.count {
            #expect(starRowWidths[index] > starRowWidths[index - 1] + 8)
        }
    }

    private func renderTilePixels<V: View>(_ view: V, theme: CloveTheme) throws -> TilePixelBuffer {
        let renderer = ImageRenderer(
            content:
                view
                .environment(\.cloveTheme, theme)
                .environment(\.appLanguage, .english))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        return try tilePixels(from: image)
    }

    private func renderedRGBA(_ color: Color) throws -> TileRGBA {
        let renderer = ImageRenderer(content: Rectangle().fill(color).frame(width: 4, height: 4))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        return try tilePixels(from: image).pixel(x: 2, y: 2)
    }

    private func tilePixels(from image: CGImage) throws -> TilePixelBuffer {
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let bitmapInfo =
            CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let context = try #require(
            CGContext(
                data: &bytes, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: colorSpace, bitmapInfo: bitmapInfo))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return TilePixelBuffer(width: width, height: height, bytes: bytes)
    }

    private func windowPixels(from window: UIWindow) -> TilePixelBuffer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        let image = renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        return (try? tilePixels(from: image.cgImage!))
            ?? TilePixelBuffer(width: 1, height: 1, bytes: [0, 0, 0, 0])
    }

    private func assertRGBAClose(
        _ actual: TileRGBA, _ expected: TileRGBA, _ label: String, tolerance: Int = 12,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(
            rgbaClose(actual, expected, tolerance: tolerance),
            "\(label): actual \(actual) != expected \(expected)",
            sourceLocation: sourceLocation)
    }

    private func rgbaClose(_ actual: TileRGBA, _ expected: TileRGBA, tolerance: Int = 12) -> Bool {
        abs(Int(actual.r) - Int(expected.r)) <= tolerance
            && abs(Int(actual.g) - Int(expected.g)) <= tolerance
            && abs(Int(actual.b) - Int(expected.b)) <= tolerance
            && abs(Int(actual.a) - Int(expected.a)) <= tolerance
    }
}

private struct TileRGBA: CustomStringConvertible {
    let r: UInt8
    let g: UInt8
    let b: UInt8
    let a: UInt8

    var description: String { "(\(r), \(g), \(b), \(a))" }
}

private struct TilePixelBuffer {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    func pixel(x: Int, y: Int) -> TileRGBA {
        let offset = (y * width + x) * 4
        return TileRGBA(
            r: bytes[offset], g: bytes[offset + 1], b: bytes[offset + 2], a: bytes[offset + 3])
    }

    var averageLuminance: Double {
        let pixelCount = width * height
        guard pixelCount > 0 else { return 0 }
        var total = 0.0
        for offset in stride(from: 0, to: pixelCount * 4, by: 4) {
            let red = Double(bytes[offset]) / 255.0
            let green = Double(bytes[offset + 1]) / 255.0
            let blue = Double(bytes[offset + 2]) / 255.0
            total += 0.2126 * red + 0.7152 * green + 0.0722 * blue
        }
        return total / Double(pixelCount)
    }
}

@MainActor
@Observable
private final class TestSettingsFramesBox {
    var frames: [String: CGRect] = [:]
}
