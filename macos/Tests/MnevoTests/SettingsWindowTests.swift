import AppKit
import XCTest

@testable import Mnevo

final class SettingsWindowTests: AppKitTestCase {
    func testUpdateRecoveryOpensOnlyOnceForMissingAccess() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = SettingsStore(defaults: defaults)
        let app = AppDelegate(clipboard: .withUniqueName(), settingsStore: store)
        app.storage = try Storage(path: ":memory:")
        app.setupWindow()
        defer {
            defaults.removePersistentDomain(forName: suite)
            app.settingsWindow?.close()
            app.panel.close()
            app.clipboard.releaseGlobally()
        }
        app.pasteShortcut.requestAccess = {
            XCTFail("No automatic prompt")
            return false
        }
        app.pasteShortcut.hasAccess = { false }
        app.settings.pasteOnSelect = true
        XCTAssertTrue(app.recoverPasteAfterUpdate())
        XCTAssertNotNil(app.settingsWindow)
        XCTAssertNil(app.pasteRestartTimer)
        XCTAssertFalse(app.recoverPasteAfterUpdate())
        XCTAssertFalse(SettingsStore(defaults: defaults).firstLaunch(of: app.runningVersion))
        XCTAssertTrue(store.firstLaunch(of: UpdateVersion(number: "1.2.3", build: 9999)))
        app.pasteShortcut.hasAccess = { true }
        XCTAssertFalse(app.recoverPasteAfterUpdate())
        XCTAssertNil(app.pasteRestartTimer)
    }

    func testAutoPasteRestartsOnceAfterGrantAndCancelsIfDisabled() throws {
        let app = AppDelegate(clipboard: .withUniqueName())
        defer { app.clipboard.releaseGlobally() }
        var trusted = false
        var restarts = 0
        app.pasteShortcut.hasAccess = { false }
        app.pasteShortcut.isTrusted = { trusted }
        app.pasteShortcut.requestAccess = { false }
        app.restartApp = { restarts += 1 }

        var settings = app.settings
        settings.pasteOnSelect = true
        XCTAssertNil(app.applySettings(settings))
        let waiting = try XCTUnwrap(app.pasteRestartTimer)
        waiting.fire()
        XCTAssertEqual(restarts, 0)
        trusted = true
        waiting.fire()
        waiting.fire()
        XCTAssertEqual(restarts, 1)
        XCTAssertFalse(waiting.isValid)

        settings.hoverPreview.toggle()
        XCTAssertNil(app.applySettings(settings))
        XCTAssertNil(app.pasteRestartTimer)
        settings.pasteOnSelect = false
        XCTAssertNil(app.applySettings(settings))
        trusted = false
        settings.pasteOnSelect = true
        XCTAssertNil(app.applySettings(settings))
        let cancelled = try XCTUnwrap(app.pasteRestartTimer)
        settings.pasteOnSelect = false
        XCTAssertNil(app.applySettings(settings))
        trusted = true
        cancelled.fire()
        XCTAssertFalse(cancelled.isValid)
        XCTAssertEqual(restarts, 1)

        app.pasteShortcut.hasAccess = { true }
        app.pasteShortcut.requestAccess = {
            XCTFail("Already granted access must not prompt again")
            return false
        }
        settings.pasteOnSelect = true
        XCTAssertNil(app.applySettings(settings))
        try XCTUnwrap(app.pasteRestartTimer).fire()
        XCTAssertEqual(restarts, 2)
        XCTAssertNil(app.pasteRestartTimer)
    }

    func testPasteRecoveryAppearsWhileEventAccessIsUnavailable() throws {
        let app = AppDelegate(clipboard: .withUniqueName())
        app.storage = try Storage(path: ":memory:")
        app.settings.pasteOnSelect = true
        var canPost = false
        app.pasteShortcut.hasAccess = { canPost }
        app.setupWindow()
        defer {
            app.settingsWindow?.close()
            app.panel.close()
            app.clipboard.releaseGlobally()
        }
        app.openSettings(nil)
        let settings = try XCTUnwrap(app.settingsWindow)
        let content = try XCTUnwrap(settings.window?.contentView)
        let restart = try XCTUnwrap(findView("restartForPaste", in: content) as? NSButton)
        let access = try XCTUnwrap(findView("openAccessibility", in: content) as? NSButton)
        XCTAssertFalse(access.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(settings.pasteNote.stringValue.contains("remove"))
        XCTAssertFalse(restart.isHiddenOrHasHiddenAncestor)
        XCTAssertEqual(settings.checkboxes["pasteOnSelect"]?.state, .on)

        canPost = true
        settings.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        XCTAssertTrue(access.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(restart.isHiddenOrHasHiddenAncestor)
        canPost = false
        settings.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        XCTAssertFalse(restart.isHiddenOrHasHiddenAncestor)
        settings.checkboxes["pasteOnSelect"]?.performClick(nil)
        XCTAssertTrue(restart.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(access.isHiddenOrHasHiddenAncestor)
    }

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
