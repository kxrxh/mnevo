import AppKit
import XCTest

@testable import Mnevo

final class AppSettingsTests: AppKitTestCase {
    func testLiveSettingsAndGlobalShortcutConflict() throws {
        let controller = AppDelegate()
        controller.setupWindow()
        defer {
            controller.panel.close()
            controller.releaseHotkeys()
        }
        var value = AppSettings()
        value.openShortcut = nil
        value.previewShortcut = KeyboardShortcut(
            keyCode: 49, modifiers: NSEvent.ModifierFlags.control.rawValue)
        value.deleteShortcut = KeyboardShortcut(
            keyCode: 51, modifiers: NSEvent.ModifierFlags.control.rawValue)
        value.theme = .light
        value.popupWidth = 640
        value.fontSize = 18
        value.showThumbnails = false
        guard controller.applySettings(value) == nil else {
            throw MnevoError(message: "Settings update unexpectedly rejected")
        }
        guard controller.settings == value, controller.panel.frame.width == 640,
            controller.panel.appearance?.name == .aqua
        else {
            throw MnevoError(message: "Settings did not apply to the live popup")
        }
        controller.rows = [
            HistoryEntry(
                id: 1, title: "Image", kind: "Image", rawBytes: 1, storedBytes: 1,
                hasThumbnail: true)
        ]
        try require(controller.tableView(controller.table, heightOfRow: 0) == 30)
        func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: controller.panel.windowNumber, context: nil,
                characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: code)!
        }
        controller.rows = []
        try require(controller.handleLocalShortcut(key(49, .control)))
        try require(!controller.handleLocalShortcut(key(49, [])))
        try require(controller.handleLocalShortcut(key(51, .control)))
        value.deleteShortcut = KeyboardShortcut(
            keyCode: 9, modifiers: NSEvent.ModifierFlags.command.rawValue)
        _ = controller.applySettings(value)
        controller.panel.makeFirstResponder(controller.search)
        controller.search.selectText(nil)
        guard (controller.panel.firstResponder as? NSTextView)?.isFieldEditor == true else {
            throw MnevoError(message: "Search field editor did not acquire focus")
        }
        guard !controller.handleLocalShortcut(key(9, .command)) else {
            throw MnevoError(message: "Delete shortcut consumed native Paste while editing search")
        }
        controller.emptyLabel.textColor = .magenta
        NSWorkspace.shared.notificationCenter.post(
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        guard
            controller.emptyLabel.textColor?.mnevoHexString
                == controller.settings.secondaryTextColor.mnevoHexString
        else {
            throw MnevoError(
                message: "Accessibility display changes did not refresh cached content colors")
        }

        let first = AppDelegate()
        let second = AppDelegate()
        defer {
            first.releaseHotkeys()
            second.releaseHotkeys()
        }
        var a = AppSettings()
        var b = AppSettings()
        let flags = NSEvent.ModifierFlags([.command, .control, .option, .shift]).rawValue
        a.openShortcut = KeyboardShortcut(keyCode: 80, modifiers: flags)
        b.openShortcut = KeyboardShortcut(keyCode: 90, modifiers: flags)
        guard first.applySettings(a) == nil, first.hotkey != nil else {
            throw MnevoError(message: "Could not register isolated F19 test shortcut")
        }
        guard second.applySettings(b) == nil, second.hotkey != nil else {
            throw MnevoError(message: "Could not register isolated F20 test shortcut")
        }
        let previous = first.hotkey
        guard first.applySettings(b) != nil, first.settings == a, first.hotkey == previous else {
            throw MnevoError(
                message: "Conflicting global shortcut did not retain the original binding")
        }
    }
}
