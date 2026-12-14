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

    func testPersistenceRecoveryBoundsAndShortcutValidation() throws {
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
        let store = SettingsStore(defaults: defaults)
        store.save(chosen)
        let loaded = SettingsStore(defaults: defaults).value
        try require(
            loaded == chosen,
            "Settings should survive reopening the store, including disabled shortcuts")

        defaults.set(
            Data("{\"showMenuBarIcon\":false,\"openHistoryOnLaunch\":false}".utf8),
            forKey: SettingsStore.storageKey)
        let startup = SettingsStore(defaults: defaults).value
        store.save(startup)
        let encodedStartup =
            try JSONSerialization.jsonObject(
                with: JSONEncoder().encode(SettingsStore(defaults: defaults).value))
            as? [String: Any]
        try require(
            encodedStartup?["showMenuBarIcon"] as? Bool == false
                && encodedStartup?["openHistoryOnLaunch"] as? Bool == false,
            "Hidden menu-bar and quiet-launch choices must survive reopening the settings store")

        defaults.set(Data("{\"historyLimit\":5000}".utf8), forKey: SettingsStore.storageKey)
        store.save(SettingsStore(defaults: defaults).value)
        let encodedHistory =
            try JSONSerialization.jsonObject(
                with: JSONEncoder().encode(SettingsStore(defaults: defaults).value))
            as? [String: Any]
        try require(
            encodedHistory?["historyLimit"] as? Int == 5000,
            "The history item limit must survive reopening the settings store")
        var upgraded = SettingsStore(defaults: defaults).value
        XCTAssertEqual(upgraded.historyLimits, HistoryLimits(items: 5000))
        upgraded.historyLimits = HistoryLimits(items: 250, megabytes: 300, days: 45)
        store.save(upgraded)
        XCTAssertEqual(
            SettingsStore(defaults: defaults).value.historyLimits, upgraded.historyLimits)
        var historyBounds = AppSettings()
        historyBounds.historyLimits.items = -1
        try require(
            historyBounds.normalized().historyLimits.items == 0,
            "Negative history limits must normalize to Unlimited")
        historyBounds.historyLimits.items = 1_000_001
        try require(
            historyBounds.normalized().historyLimits.items == 1_000_000,
            "History limits must stay within the supported bound")

        defaults.set(Data("not JSON".utf8), forKey: SettingsStore.storageKey)
        try require(
            SettingsStore(defaults: defaults).value == AppSettings(),
            "Corrupt settings must recover to defaults")
        defaults.set(
            Data("{\"theme\":\"light\",\"fontSize\":\"broken\",\"hoverDelay\":4}".utf8),
            forKey: SettingsStore.storageKey)
        let partial = SettingsStore(defaults: defaults).value
        try require(
            partial.theme == .light && partial.hoverDelay == 4 && partial.fontSize == 14,
            "One invalid or missing field must not discard other stored choices")
        try require(
            partial.showMenuBarIcon && partial.openHistoryOnLaunch,
            "Older settings must preserve visible-icon and open-on-launch behavior")

        var limits = AppSettings()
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
