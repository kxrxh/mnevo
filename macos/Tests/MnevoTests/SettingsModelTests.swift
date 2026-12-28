import AppKit
import XCTest

@testable import Mnevo

final class SettingsModelTests: AppKitTestCase {
    func testLegacyPreviewShortcutIsIgnoredWithoutChangingHoverPreferences() throws {
        let data = Data(
            #"{"previewShortcut":{"keyCode":49,"modifiers":0},"hoverPreview":false,"hoverDelay":4,"deleteShortcut":null}"#
                .utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertFalse(settings.hoverPreview)
        XCTAssertEqual(settings.hoverDelay, 4)
        XCTAssertNil(settings.deleteShortcut)
        let saved =
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any]
        XCTAssertNil(saved?["previewShortcut"])
    }

    func testSettingsRoundTripAndRecovery() throws {
        let suite = "mnevo.settings.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            throw TestFailure(message: "Cannot create isolated defaults")
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        var chosen = AppSettings()
        chosen.openShortcut = KeyboardShortcut(
            keyCode: 0, modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue)
        chosen.deleteShortcut = nil
        chosen.theme = .light
        chosen.surface = .frosted
        chosen.accentHex = "#ABCDEF"
        chosen.opacity = 0.8
        chosen.hoverDelay = 3
        chosen.showMenuBarIcon = false
        chosen.openHistoryOnLaunch = false
        chosen.pasteOnSelect = true
        chosen.historyLimits = HistoryLimits(items: 250, megabytes: 300, days: 45)
        let store = SettingsStore(defaults: defaults)
        store.save(chosen)
        let loaded = SettingsStore(defaults: defaults).value
        XCTAssertEqual(loaded, chosen)

        defaults.set(Data(#"{"historyLimit":5000}"#.utf8), forKey: SettingsStore.storageKey)
        XCTAssertEqual(
            SettingsStore(defaults: defaults).value.historyLimits, HistoryLimits(items: 5000))

        defaults.set(Data("not JSON".utf8), forKey: SettingsStore.storageKey)
        try require(
            SettingsStore(defaults: defaults).value == AppSettings(),
            "Corrupt settings must recover to defaults")
        defaults.set(
            Data("{\"theme\":\"light\",\"fontSize\":\"broken\",\"hoverDelay\":4}".utf8),
            forKey: SettingsStore.storageKey)
        let partial = SettingsStore(defaults: defaults).value
        XCTAssertFalse(partial.pasteOnSelect)
        try require(
            partial.theme == .light && partial.hoverDelay == 4 && partial.fontSize == 14,
            "One invalid or missing field must not discard other stored choices")
        try require(
            partial.showMenuBarIcon && partial.openHistoryOnLaunch,
            "Older settings must preserve visible-icon and open-on-launch behavior")
    }

    func testNormalizationClampsLimitsAndAppearance() throws {
        var limits = AppSettings()
        limits.historyLimits.items = -1
        XCTAssertEqual(limits.normalized().historyLimits.items, 0)
        limits.historyLimits.items = 1_000_001
        XCTAssertEqual(limits.normalized().historyLimits.items, 1_000_000)
        limits.opacity = -1
        limits.cornerRadius = 300
        limits.popupWidth = 10
        limits.fontSize = 90
        limits.hoverDelay = .infinity
        limits.backgroundHex = "bad"
        limits.accentHex = "#00ff99"
        let valid = limits.normalized()
        try require(
            valid.opacity == 0.65 && valid.cornerRadius == 24 && valid.popupWidth == 420
                && valid.fontSize == 18 && valid.hoverDelay == 2,
            "Settings must clamp unsafe appearance and delay values")
        try require(
            valid.backgroundHex == "#292929" && valid.accentHex == "#00FF99",
            "Color input must be validated and normalized")
    }

    func testShortcutValidationRejectsConflictsAndReservedKeys() throws {
        var shortcuts = AppSettings()
        shortcuts.deleteShortcut = shortcuts.openShortcut
        try require(
            shortcuts.validationError() != nil, "Duplicate shortcut actions must be rejected")
        shortcuts = AppSettings()
        shortcuts.openShortcut = KeyboardShortcut(keyCode: 0, modifiers: 0)
        try require(shortcuts.validationError() != nil, "Global typing keys require a modifier")
        shortcuts.openShortcut = KeyboardShortcut(
            keyCode: 0, modifiers: NSEvent.ModifierFlags.shift.rawValue)
        try require(
            shortcuts.validationError() != nil,
            "Shift-only global typing shortcuts must be rejected")
        shortcuts = AppSettings()
        shortcuts.deleteShortcut = KeyboardShortcut(keyCode: 53, modifiers: 0)
        try require(
            shortcuts.validationError() != nil, "Escape must stay available to dismiss windows")
        shortcuts.deleteShortcut = KeyboardShortcut(
            keyCode: 18, modifiers: NSEvent.ModifierFlags.command.rawValue)
        try require(
            shortcuts.validationError() != nil,
            "Command-number shortcuts must remain reserved for items")
        shortcuts.deleteShortcut = KeyboardShortcut(
            keyCode: 13, modifiers: NSEvent.ModifierFlags.command.rawValue)
        try require(
            shortcuts.validationError() != nil, "Command-W must stay available to close windows")
        try require(AppSettings().validationError() == nil, "Default shortcuts must be valid")
    }

    func testShortcutMatchingIgnoresOnlyCapsLock() throws {
        let modified = KeyboardShortcut(
            keyCode: 35, modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue)
        guard
            let match = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.control, .option, .capsLock],
                timestamp: 0, windowNumber: 0, context: nil, characters: "p",
                charactersIgnoringModifiers: "p", isARepeat: false, keyCode: 35),
            let extra = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.control, .option, .shift],
                timestamp: 0, windowNumber: 0, context: nil, characters: "P",
                charactersIgnoringModifiers: "p", isARepeat: false, keyCode: 35)
        else { throw TestFailure(message: "Cannot create key event fixture") }
        try require(
            modified.matches(match) && !modified.matches(extra),
            "Shortcut matching must ignore Caps Lock and require exact shortcut modifiers")
    }
}
