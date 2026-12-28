import Carbon.HIToolbox
import Defaults
import SwiftUI

struct SpaceSwitcherKeybindSection: View {
    @Default(.spaceSwitcherMoveWindowKeyCode) var spaceSwitcherMoveWindowKeyCode
    @Default(.switcherBackwardKeyCode) var switcherBackwardKeyCode
    @Default(.windowSwitcherSelectionKeyCode) var selectionKeyCode
    @Default(.enableVimMotions) var enableVimMotions

    @State private var moveWindowKeyError: String?

    @StateObject private var keybindModel = KeybindModel(
        targetKey: .spaceSwitcherKeybind,
        validate: KeybindConflicts.validateSpaceSwitcherKeybind
    )

    private static let defaultKeybind = UserKeyBind(keyCode: 48, modifierFlags: Defaults[.Int64maskAlternate])

    var body: some View {
        SettingsSection(
            "Space Switcher Shortcuts",
            footer: "The Backward Key, Selection Key, Vim Motions and the Fullscreen App Blacklist are shared with the Window Switcher."
        ) {
            SwitcherShortcutRows(model: keybindModel, defaultKeybind: Self.defaultKeybind)
                .settingsSearchTarget("spaceSwitcher.keybind")
                .settingsAnnotation("A modifier key is required — hold it to keep the switcher open, release it to switch to the selected Space.")

            LabeledContent("Move Window Key") {
                HStack(spacing: 8) {
                    KeyCaptureButton(keyCode: $spaceSwitcherMoveWindowKeyCode, validate: KeybindConflicts.validateSpaceMoveWindowKey, error: $moveWindowKeyError)
                    SettingsResetButton(isModified: spaceSwitcherMoveWindowKeyCode != UInt16(kVK_ANSI_M)) {
                        spaceSwitcherMoveWindowKeyCode = UInt16(kVK_ANSI_M)
                    }
                }
            }
            .settingsSearchTarget("spaceSwitcher.moveWindowKey")
            .settingsAnnotation("While the switcher is open, press this key to move the active window to the selected Space.")

            if let moveWindowKeyError {
                SettingsWarningCallout(verbatim: moveWindowKeyError, style: .error)
            }

            LabeledContent("Shared Keys") {
                HStack(spacing: 12) {
                    sharedKey("Backward", value: KeyboardLabel.localizedKey(for: switcherBackwardKeyCode))
                    sharedKey("Select", value: KeyboardLabel.localizedKey(for: selectionKeyCode))
                    sharedKey("Vim Motions", value: enableVimMotions ? String(localized: "On") : String(localized: "Off"))
                }
            }
            .settingsSearchTarget("gestures.spaceSwitcherKeybind")
        }
    }

    private func sharedKey(_ label: LocalizedStringKey, value: String) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            KeyCapView(text: value, symbol: nil)
        }
    }
}
