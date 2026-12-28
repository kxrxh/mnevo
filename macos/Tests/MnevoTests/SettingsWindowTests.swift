import AppKit
import XCTest

@testable import Mnevo

final class SettingsWindowTests: AppKitTestCase {
    func testAutomaticPasteIsOptInAndResetsWithSettings() throws {
        var saved = AppSettings()
        let controller = SettingsWindowController(settings: saved) {
            saved = $0
            return nil
        }
        defer { controller.close() }
        let checkbox = try XCTUnwrap(controller.checkboxes["pasteOnSelect"])
        XCTAssertEqual(checkbox.state, .off)
        checkbox.performClick(nil)
        XCTAssertTrue(saved.pasteOnSelect)
        XCTAssertEqual(checkbox.state, .on)
        controller.onConfirmReset = { true }
        controller.resetDefaults()
        XCTAssertFalse(saved.pasteOnSelect)
        XCTAssertEqual(checkbox.state, .off)
    }

    func testRejectedChangesAndLoginStateFeedback() throws {
        var attempted: AppSettings?
        let controller = SettingsWindowController(settings: AppSettings()) { candidate in
            attempted = candidate
            return "Cannot register this shortcut."
        }
        guard let content = controller.window?.contentView,
            let hover = findView("hoverPreview", in: content) as? NSButton
        else { throw TestFailure(message: "Settings window must expose a hover preview control") }
        XCTAssertNil(findView("shortcutRecorder.Preview", in: content))
        guard let icon = findView("showMenuBarIcon", in: content) as? NSButton,
            let startup = findView("openHistoryOnLaunch", in: content) as? NSButton
        else {
            throw TestFailure(message: "Settings window must expose menu-bar and startup controls")
        }
        icon.performClick(nil)
        try require(
            attempted?.showMenuBarIcon == false && icon.state == .on,
            "A rejected menu-bar change must send the candidate and restore its saved checkbox state"
        )
        startup.performClick(nil)
        try require(
            attempted?.openHistoryOnLaunch == false && startup.state == .on,
            "A rejected startup change must send the candidate and restore its saved checkbox state"
        )
        hover.performClick(nil)
        try require(
            attempted?.hoverPreview == false,
            "Changing a settings control must send the actual candidate")
        try require(hover.state == .on, "A rejected change must restore the previously saved value")
        guard let error = findView("settingsError", in: content) as? NSTextField else {
            throw TestFailure(message: "Settings must display rejected changes")
        }
        try require(
            !error.isHidden && !error.stringValue.isEmpty,
            "A rejected change must show a visible error")
        guard let tabs = controller.window?.contentViewController as? NSTabViewController,
            let appearance = tabs.tabViewItems.first(where: { $0.label == "Appearance" })?
                .viewController?.view,
            let appearanceError = findView("settingsError", in: appearance) as? NSTextField
        else {
            throw TestFailure(message: "Settings must expose independent page feedback")
        }
        try require(appearanceError.isHidden, "A General error must not appear on Appearance")
        tabs.selectedTabViewItemIndex = 2
        guard let thumbnails = findView("showThumbnails", in: appearance) as? NSButton else {
            throw TestFailure(message: "Missing appearance control")
        }
        thumbnails.performClick(nil)
        try require(
            !appearanceError.isHidden && error.isHidden,
            "Rejected Appearance changes must show feedback only on Appearance")
        tabs.selectedTabViewItemIndex = 0
        try require(
            !error.isHidden && appearanceError.isHidden,
            "Returning to General must restore only its own feedback")
        guard let login = findView("launchAtLogin", in: content) as? NSButton,
            let loginSettings = findView("loginItemsSettings", in: content) as? NSButton,
            let status = findView("loginItemStatus", in: content) as? NSTextField
        else {
            throw TestFailure(message: "Settings must expose system-managed login controls")
        }
        try require(
            !login.isEnabled && !loginSettings.isEnabled,
            "Login controls must wait for actual system state")
        var loginAttempt: Bool?
        var loginChanges = 0
        controller.onLaunchAtLoginChange = { enabled in
            loginAttempt = enabled
            loginChanges += 1
            return "System rejected this login item."
        }
        controller.updateLaunchAtLogin(enabled: false, note: "Not registered")
        login.performClick(nil)
        try require(
            loginAttempt == true && login.state == .off,
            "A failed login registration must restore actual system state; requested=\(String(describing: loginAttempt)), state=\(login.state.rawValue)"
        )
        try require(
            error.stringValue == "System rejected this login item.",
            "Login registration errors must be shown inline")
        controller.onLaunchAtLoginChange = { [weak controller] _ in
            loginChanges += 1
            controller?.updateLaunchAtLogin(
                enabled: true, note: "Approval required", needsApproval: true)
            return nil
        }
        login.performClick(nil)
        try require(
            login.state == .mixed && status.stringValue == "Approval required" && !status.isHidden,
            "A successful callback must preserve a synchronous pending-approval state")
        try require(error.isHidden, "A successful login update must clear the previous error")
        var loginSettingsOpened = false
        controller.onOpenLoginItemsSettings = { loginSettingsOpened = true }
        controller.updateLaunchAtLogin(
            enabled: true, note: "Approval required", needsApproval: true)
        loginSettings.performClick(nil)
        try require(loginSettingsOpened, "Login Items Settings must invoke its supplied action")
        var becameKey = false
        controller.onWindowBecameKey = { becameKey = true }
        controller.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        try require(becameKey, "Returning to Settings must request fresh system state")
        let reset = try XCTUnwrap(findView("resetAllSettings", in: content) as? NSButton)
        let changesBeforeReset = loginChanges
        controller.onConfirmReset = { true }
        reset.performClick(nil)
        try require(
            loginChanges == changesBeforeReset && login.state == .mixed,
            "Reset All Settings must not alter the macOS login item")
        controller.window?.close()
    }
}
