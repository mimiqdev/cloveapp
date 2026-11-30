import CloveCore
import SwiftUI
import UIKit

/// The scene's root: it owns this scene's browsing model and stores that model's state
/// (PRD P0-14), and it puts the theme in effect into the environment.
///
/// The state itself lives in ``BrowsingModel``, never in a view's `@State`, so changing the layout
/// never resets it (G1 fold-state row). It is stored per scene through `@SceneStorage`, and
/// `project.yml` already generates `UIApplicationSupportsMultipleScenes = YES`, so two iPad
/// windows keep their own state. A launch reads the stored form back through CloveCore's
/// validation, which falls back to entry when it cannot use it (PRD P0-14), and a stored folder is
/// reopened through C11 before that validation, so a location that is gone lands on entry with the
/// reason on its Recents item (PRD P0-02).
///
/// The theme in effect comes from the Appearance setting's three-way mode (`Light`, `Dark`, or
/// `System`) and paired theme family, resolved centrally against the actual system appearance.
/// Explicit Light and Dark modes apply their color scheme; System follows the device's appearance
/// within the selected family without fallback to Default (`tokens.md`). The system appearance is
/// read from the window scene through ``SystemAppearanceReader``, never from this tree's
/// `\.colorScheme`, which the window override would otherwise report back.
struct RootView: View {
    /// This scene's stored browsing state; the key is per scene, so scenes never share it.
    @SceneStorage("clove.browsing.state") private var storedState: Data?

    /// The system's light or dark appearance, kept current by ``SystemAppearanceReader``.
    @State private var systemAppearance: ThemeAppearance

    /// The app-wide settings this scene reads and the environment carries (PRD Gesture-related
    /// settings). The store belongs to the app, not to the scene.
    private let settings: SettingsStore

    /// Whether this launch shows the design gallery instead of the app; read once per scene.
    private let showsDesignGallery = DesignGalleryLaunch.isEnabled()

    @State private var browsing: BrowsingModel

    /// Creates the scene over the app's settings and the library this launch browses
    /// (PRD P0-01, P0-13).
    ///
    /// The library is created once per scene, so two windows never share one folder's scan or
    /// write queue. It reads the rejects folder name from the settings store when a folder opens,
    /// so a renamed folder applies to the next open. A preview passes its own library.
    init(settings: SettingsStore, library: (any FolderLibrary)? = nil) {
        self.settings = settings
        _systemAppearance = State(initialValue: Self.windowSceneAppearance)
        _browsing = State(
            initialValue: BrowsingModel(
                library: library ?? FolderLibraryLaunch.make(settings: settings),
                similarGroupsEnabled: settings.settings.similarGroupsEnabled))
    }

    var body: some View {
        let resolvedLanguage = settings.resolvedLanguage
        content
            .environment(\.cloveTheme, themeInEffect)
            .environment(\.appLanguage, resolvedLanguage)
            .environment(\.locale, resolvedLanguage.locale)
            // Native controls (buttons, toggles, menus, selection) follow the Clove accent, so
            // no generic control keeps a system-blue tint (owner decision, 2026-11-13, #227).
            .tint(themeInEffect.tokens.accent.color)
            .preferredColorScheme(preferredColourScheme)
            .background {
                SystemAppearanceReader { appearance in
                    guard appearance != systemAppearance else { return }
                    systemAppearance = appearance
                }
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
            }
    }

    /// The app's browsing shell, or the design gallery on the launch that asks for it.
    @ViewBuilder
    private var content: some View {
        if showsDesignGallery {
            DesignGalleryScreen()
        } else {
            BrowseShell(browsing: browsing)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("clove.root")
                .task { await browsing.restore(from: storedState) }
                .onChange(of: browsing.state) { _, state in
                    storedState = state.encoded()
                }
                .onChange(of: settings.settings.similarGroupsEnabled) { _, enabled in
                    // The store owns the choice; the open folder applies it now, and the library
                    // reads the store again when the next folder opens (PRD P0-11, PRD Similar
                    // groups). It lives here rather than on the grid because a compact layout
                    // shows Settings instead of the grid while the toggle changes.
                    Task { await browsing.setSimilarGroupsEnabled(enabled) }
                }
                .onChange(of: settings.settings.groupingThresholds) { _, thresholds in
                    Task { await browsing.setGroupingThresholds(thresholds) }
                }
                .onChange(of: settings.settings.groupSharpnessHintsEnabled) { _, enabled in
                    Task { await browsing.setGroupSharpnessHintsEnabled(enabled) }
                }
                .onChange(of: scenePhase) { _, phase in
                    // G1 folder access watches with presenters plus a 500 ms foreground poll, so
                    // a scene that comes back asks at once instead of waiting one interval to
                    // learn the drive is gone (PRD P0-02).
                    if phase == .active {
                        Task { await browsing.checkFolderLocation() }
                    } else if phase == .background {
                        Task { await browsing.recordEntryProgress() }
                    }
                }
                .environment(settings)
                .modifier(DuoLayout())
        }
    }

    /// Whether the scene is in front, which is when the open folder's location is checked again
    /// (PRD P0-02, G1 folder access).
    @Environment(\.scenePhase) private var scenePhase

    /// The theme in effect resolved centrally from mode, family, and actual system appearance
    /// (tokens.md).
    private var themeInEffect: CloveTheme {
        settings.settings.appearance.resolvedTheme(inSystemAppearance: systemAppearance)
    }

    /// The window's color scheme: nil in System mode so the device's appearance keeps driving, or
    /// the forced Light / Dark scheme otherwise (tokens.md).
    private var preferredColourScheme: ColorScheme? {
        switch settings.settings.appearance.mode {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    /// The device's style at launch, so a dark system does not flash Light first.
    private static var windowSceneAppearance: ThemeAppearance {
        let style = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.traitCollection.userInterfaceStyle
        return ThemeAppearance(sceneStyle: style)
    }
}

#Preview {
    RootView(settings: .sample, library: TestLibrary.sample)
}
