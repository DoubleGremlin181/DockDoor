import AppKit
import Defaults
import SwiftUI

struct SpaceSwitcherSettingsView: View {
    @Default(.enableSpaceSwitcher) var enableSpaceSwitcher
    @Default(.spaceSwitcherStayOpenOnRelease) var spaceSwitcherStayOpenOnRelease
    @Default(.spaceSwitcherStartOnSecondSpace) var spaceSwitcherStartOnSecondSpace
    @Default(.spaceSwitcherWarpCursor) var spaceSwitcherWarpCursor
    @Default(.spaceSwitcherPreviewDelay) var previewDelay
    @Default(.spaceSwitcherPlacementStrategy) var placementStrategy
    @Default(.spaceSwitcherPinnedScreenIdentifier) var pinnedScreenIdentifier
    @Default(.spaceSwitcherDisplayOrder) var displayOrder
    @Default(.spaceSwitcherPreviewStyle) var spaceSwitcherPreviewStyle
    @Default(.spaceSwitcherShowSpaceLabels) var spaceSwitcherShowSpaceLabels
    @Default(.spaceSwitcherShowDisplayNames) var spaceSwitcherShowDisplayNames
    @Default(.spaceSwitcherCardWidth) var spaceSwitcherCardWidth
    @Default(.spaceSwitcherRememberDisplayLayouts) var rememberDisplayLayouts
    @Default(.spaceSwitcherKeepUnpluggedDesktopsSeparate) var keepUnpluggedDesktopsSeparate
    @Default(.debugMode) var debugMode

    /// Set when enabling the feature had to move its shortcut off one the
    /// Window Switcher owns; shown until the view reappears.
    @State private var reassignedKeybind: UserKeyBind?

    var body: some View {
        SettingsFormView {
            headerSection

            if enableSpaceSwitcher {
                behaviorSection
                placementSection
                appearanceSection
                displayMemorySection
            }
        }
        .onAppear { reassignedKeybind = nil }
    }

    // MARK: - Header

    private var headerSection: some View {
        SettingsSection("Space Switcher") {
            Toggle(isOn: $enableSpaceSwitcher) {
                Text("Enable Space Switcher")
            }
            .settingsSearchTarget("spaceSwitcher.enable")
            .settingsAnnotation("Shows every Space on every display with a preview of its windows, and lets you jump between Spaces with a keyboard shortcut — hold the modifier and tap the trigger key to cycle, release to switch.")
            .onChange(of: enableSpaceSwitcher) { enabled in
                if enabled {
                    reassignedKeybind = KeybindConflicts.resolveSpaceKeybindOnEnable()
                }
                applySettings()
            }

            if let reassignedKeybind {
                SettingsWarningCallout(verbatim: String(localized: "Shortcut changed to \(KeybindConflicts.describe(reassignedKeybind)) because the previous one is used by the Window Switcher.", comment: "Shown after enabling the Space Switcher moved its shortcut"))
            }

            if enableSpaceSwitcher {
                SettingsNote(icon: "keyboard", text: "Shortcuts are configured in Keybinds → Space Switcher Shortcuts.")
            }
        }
    }

    // MARK: - Behavior

    private var behaviorSection: some View {
        SettingsSection("Behavior") {
            Toggle(isOn: Binding(
                get: { !spaceSwitcherStayOpenOnRelease },
                set: { spaceSwitcherStayOpenOnRelease = !$0 }
            )) { Text("Release initializer key to switch Space") }
                .settingsSearchTarget("spaceSwitcher.stayOpen")
                .settingsAnnotation("When off, the switcher stays open after releasing the shortcut: navigate with arrow keys and confirm with the selection key or a click; Escape or clicking outside dismisses. Windows can be dragged between Spaces while the switcher is open.")

            Toggle(isOn: $spaceSwitcherStartOnSecondSpace) { Text("Start on second Space") }
                .settingsSearchTarget("spaceSwitcher.startOnSecond")
                .settingsAnnotation("Highlight the next Space instead of the current one when opening.")

            SettingsSliderRow(
                title: "Preview delay",
                value: $previewDelay,
                range: 0 ... 0.5,
                defaultValue: 0.1,
                step: 0.05,
                valueText: { String(format: "%.0f ms", $0 * 1000) }
            )
            .settingsSearchTarget("spaceSwitcher.previewDelay")
            .settingsAnnotation("How long opening waits for previews still loading. Previews start loading when the shortcut’s modifier is pressed and are kept for a minute.")

            Toggle(isOn: $spaceSwitcherWarpCursor) {
                Text("Move cursor to the selected display")
            }
            .settingsSearchTarget("spaceSwitcher.warpCursor")
            .settingsAnnotation("After switching, the cursor jumps to the center of the display that owns the selected Space.")
        }
    }

    // MARK: - Placement

    private var placementSection: some View {
        SettingsSection("Placement") {
            Picker("Screen", selection: $placementStrategy) {
                ForEach(WindowSwitcherPlacementStrategy.allCases, id: \.self) {
                    Text($0.localizedName).tag($0)
                }
            }
            .settingsSearchTarget("spaceSwitcher.placement")
            .onChange(of: placementStrategy) { newStrategy in
                if newStrategy == .pinnedToScreen, pinnedScreenIdentifier.isEmpty {
                    pinnedScreenIdentifier = NSScreen.main?.uniqueIdentifier() ?? ""
                }
            }

            if placementStrategy == .pinnedToScreen {
                Picker("Pin to", selection: $pinnedScreenIdentifier) {
                    Text("System Main Display").tag(NSScreen.systemMainDisplayIdentifier)
                    ForEach(NSScreen.screens, id: \.self) { screen in
                        Text(screen.displayName).tag(screen.uniqueIdentifier())
                    }
                    if isPinnedScreenDisconnected {
                        Text("Disconnected Display").tag(pinnedScreenIdentifier)
                    }
                }
                .onAppear { NSScreen.migrateScreenIdentifier(.spaceSwitcherPinnedScreenIdentifier) }

                if isPinnedScreenDisconnected {
                    SettingsCallout(message: Text("This display is currently disconnected."))
                }
            }

            Picker(String(localized: "Display row order", comment: "Space Switcher display row order picker label"), selection: $displayOrder) {
                ForEach(SpaceSwitcherDisplayOrder.allCases) { order in
                    Text(order.localizedName).tag(order)
                }
            }
            .settingsSearchTarget("spaceSwitcher.displayOrder")
            .disabled(NSScreen.screens.count < 2)
            .settingsAnnotation(verbatim: NSScreen.screens.count < 2
                ? String(localized: "Connect a second display to choose how its row is ordered.", comment: "Space Switcher display row order caption with one display")
                : displayOrder.localizedDescription)
        }
    }

    private var isPinnedScreenDisconnected: Bool {
        !pinnedScreenIdentifier.isEmpty && NSScreen.findScreen(byIdentifier: pinnedScreenIdentifier) == nil
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        SettingsSection("Appearance") {
            Picker(String(localized: "Preview style", comment: "Space Switcher preview style picker label"), selection: $spaceSwitcherPreviewStyle) {
                ForEach(SpaceSwitcherPreviewStyle.allCases) { style in
                    Text(style.localizedName).tag(style)
                }
            }
            .settingsSearchTarget("spaceSwitcher.previewStyle")
            .settingsAnnotation(verbatim: spaceSwitcherPreviewStyle.localizedDescription)

            Toggle(isOn: $spaceSwitcherShowSpaceLabels) {
                Text("Show Space labels")
            }
            .settingsSearchTarget("spaceSwitcher.showLabels")

            Toggle(isOn: $spaceSwitcherShowDisplayNames) {
                Text("Show display names")
            }
            .settingsSearchTarget("spaceSwitcher.showDisplayNames")
            .settingsAnnotation("Label each row with its display name when more than one display has Spaces.")

            SettingsSliderRow(
                title: "Space card width",
                value: $spaceSwitcherCardWidth,
                range: 120 ... 800,
                defaultValue: 220,
                unit: " pt",
                step: 10
            )
            .settingsSearchTarget("spaceSwitcher.cardWidth")
        }
    }

    // MARK: - Display memory

    private var displayMemorySection: some View {
        SettingsSection("Display memory") {
            Toggle(isOn: $rememberDisplayLayouts) {
                Text("Remember desktop layouts per display")
            }
            .settingsSearchTarget("spaceSwitcher.rememberDisplayLayouts")
            .settingsAnnotation("When a display is unplugged, the windows from its desktops are kept apart on the remaining display and moved back when it returns. Only windows the Space Switcher has seen are remembered; desktops are never created or removed.")

            if rememberDisplayLayouts, !NSScreen.screensHaveSeparateSpaces {
                SettingsWarningCallout(verbatim: String(localized: "Requires “Displays have separate Spaces” in System Settings → Desktop & Dock.", comment: "Display memory requirement callout"))
            }

            if rememberDisplayLayouts {
                Toggle(isOn: $keepUnpluggedDesktopsSeparate) {
                    Text("Use empty desktops to keep unplugged desktops apart")
                }
                .settingsSearchTarget("spaceSwitcher.keepUnpluggedDesktopsSeparate")
                .settingsAnnotation("If macOS folds two of the unplugged display’s desktops together, the second group of windows is moved onto an empty desktop of the remaining display when one is free.")

                SettingsNote(icon: "rectangle.on.rectangle.slash", text: "Full-screen apps and windows shown on every desktop are left where macOS puts them. Identical monitors are told apart by their position in the arrangement.")

                HStack {
                    Button {
                        DisplayLayoutMemory.shared.forgetAll()
                    } label: {
                        Text("Forget remembered layouts")
                    }
                    .buttonStyle(.settings)
                    .settingsSearchTarget("spaceSwitcher.forgetDisplayLayouts")

                    if debugMode {
                        Button {
                            Task { await DisplayLayoutMemory.shared.restoreNow() }
                        } label: {
                            Text("Run restore now")
                        }
                        .buttonStyle(.settings)
                    }
                }

                if debugMode {
                    rememberedDisplaysList
                }
            }
        }
    }

    private var rememberedDisplaysList: some View {
        VStack(alignment: .leading, spacing: 4) {
            let summaries = DisplayLayoutMemory.shared.summaries
            if summaries.isEmpty {
                Text("No layouts remembered yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(summaries) { summary in
                Text(verbatim: "\(summary.name): \(summary.desktopCount) desktops, \(summary.updatedAt.formatted(date: .abbreviated, time: .shortened))\(summary.isPending ? " (absent)" : "")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
