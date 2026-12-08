import AppKit
import XCTest

@testable import Mnevo

final class ShortcutRecorderTests: AppKitTestCase {
    func testShortcutCommitCancelAndWindowClose() throws {
        _ = NSApplication.shared
        var changes: [AppSettings] = []
        var recording: [Bool] = []
        let controller = SettingsWindowController(settings: AppSettings()) { candidate in
            changes.append(candidate)
            return nil
        }
        controller.onRecordingChanged = { recording.append($0) }
        func find(_ view: NSView) -> NSButton? {
            if view.identifier?.rawValue == "shortcutRecorder.Open history",
                let button = view as? NSButton
            {
                return button
            }
            return view.subviews.lazy.compactMap(find).first
        }
        guard let content = controller.window?.contentView, let recorder = find(content) else {
            throw TestFailure(message: "Missing shortcut recorder")
        }
        func event(_ key: UInt16, flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
            guard
                let value = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                    windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                    isARepeat: false, keyCode: key)
            else { throw TestFailure(message: "Cannot create recorder event") }
            return value
        }
        recorder.performClick(nil)
        try require(recording == [true], "Recording must suspend the app hotkey exactly once")
        recorder.keyDown(with: try event(46, flags: [.command, .option]))
        try require(
            changes.last?.openShortcut
                == KeyboardShortcut(
                    keyCode: 46, modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue),
            "Recorder must apply the pressed key and modifiers")
        try require(recording == [true, false], "Committing a shortcut must finish recording")
        recorder.performClick(nil)
        recorder.keyDown(with: try event(53))
        try require(
            changes.count == 1 && recording.last == false,
            "Escape must cancel without changing the shortcut")
        recorder.performClick(nil)
        recorder.keyDown(with: try event(48))
        try require(
            changes.count == 1 && recording.last == false,
            "Tab must leave the recorder without changing the shortcut")
        recorder.performClick(nil)
        controller.window?.close()
        try require(
            recording.last == false, "Closing Settings must resume normal shortcut handling")
    }
}
