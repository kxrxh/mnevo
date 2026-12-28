import AppKit
import Carbon
import ServiceManagement

extension AppDelegate {
    // MARK: - Applying preferences

    func applySettings(_ candidate: AppSettings) -> String? {
        let normalized = candidate.normalized()
        if let error = normalized.validationError() { return error }
        if !preview
            && (normalized.openShortcut != settings.openShortcut || openShortcutIssue != nil)
        {
            if let error = replaceOpenShortcut(normalized.openShortcut) { return error }
            openShortcutIssue = nil
        }
        let pasteChanged = normalized.pasteOnSelect != settings.pasteOnSelect
        let limitChanged = normalized.historyLimits != settings.historyLimits
        settings = normalized
        settingsStore?.save(normalized)
        if pasteChanged && !preview { updatePastePermission() }
        if limitChanged { configureHistoryLimits(normalized.historyLimits) }
        statusItem?.isVisible = normalized.showMenuBarIcon
        applyAppearance()
        closePreview()
        settingsWindow?.update(normalized)
        refreshPasteAccess()
        settingsWindow?.updateOpenShortcutIssue(openShortcutIssue)
        updateHistoryStatus()
        return nil
    }

    // MARK: - Settings window and actions

    @objc func openSettings(_ sender: Any?) {
        guard !focusModalWindow() else { return }
        helpWindow?.close()
        closePreview()
        panel?.orderOut(nil)
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(settings: settings) { [weak self] candidate in
                self?.applySettings(candidate)
            }
            connectSettingsActions()
            if storageOperationPending {
                settingsWindow?.setStorageBusy(true, message: "Updating storage…")
            }
        }
        settingsWindow?.update(settings)
        refreshPasteAccess()
        settingsWindow?.updateOpenShortcutIssue(openShortcutIssue)
        refreshLoginItemSettings()
        refreshStorageUsage()
        NSApplication.shared.activate(ignoringOtherApps: true)
        settingsWindow?.showWindow(nil)
        settingsWindow?.window?.makeKeyAndOrderFront(nil)
    }

    private func connectSettingsActions() {
        settingsWindow?.onClose = { [weak self] in self?.settingsWindow = nil }
        settingsWindow?.onRecordingChanged = { [weak self] recording in
            guard let self, !self.preview else { return }
            if recording {
                if let hotkey = self.hotkey { UnregisterEventHotKey(hotkey) }
                self.hotkey = nil
                self.registeredShortcut = nil
            } else {
                self.openShortcutIssue = self.replaceOpenShortcut(self.settings.openShortcut)
                self.settingsWindow?.updateOpenShortcutIssue(self.openShortcutIssue)
                self.updateHistoryStatus()
            }
        }
        settingsWindow?.onLaunchAtLoginChange = { [weak self] enabled in
            self?.setLaunchAtLogin(enabled)
        }
        settingsWindow?.onOpenLoginItemsSettings = {
            SMAppService.openSystemSettingsLoginItems()
        }
        settingsWindow?.onOpenAccessibility = { [weak self] in
            guard let self, !self.preview, self.settings.pasteOnSelect else { return }
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
            NSWorkspace.shared.open(
                URL(
                    string:
                        "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
                )!)
            self.updatePastePermission(request: false)
            self.refreshPasteAccess()
        }
        settingsWindow?.onRestartForPaste = { [weak self] in
            guard let self, !self.preview, self.settings.pasteOnSelect else { return }
            try self.restartApp()
        }
        settingsWindow?.onWindowBecameKey = { [weak self] in
            self?.refreshPasteAccess()
            self?.refreshLoginItemSettings()
            self?.refreshStorageUsage()
        }
        settingsWindow?.onRefreshStorage = { [weak self] in self?.refreshStorageUsage() }
        settingsWindow?.onApplyHistoryLimits = { [weak self] in self?.applyHistoryLimits($0) }
        settingsWindow?.onCompactStorage = { [weak self] in self?.compactStorage() }
        settingsWindow?.onClearStorage = { [weak self] in self?.clearHistory(nil) }
        settingsWindow?.onRevealStorage = { [weak self] in
            guard let path = self?.storage?.path, path != ":memory:" else { return }
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }
    }

    // MARK: - Automatic paste

    func recoverPasteAfterUpdate() -> Bool {
        guard !preview, let settingsStore, settingsStore.firstLaunch(of: runningVersion),
            settings.pasteOnSelect, !pasteShortcut.hasAccess()
        else { return false }
        openSettings(nil)
        return true
    }

    private func updatePastePermission(request: Bool = true) {
        pasteRestartTimer?.invalidate()
        pasteRestartTimer = nil
        guard settings.pasteOnSelect else { return }
        if request && !pasteShortcut.hasAccess() { _ = pasteShortcut.requestAccess() }

        // Core Graphics can retain its original denial until relaunch. Check the live
        // Accessibility grant too, and avoid restarting unexpectedly much later.
        let deadline = DispatchTime.now() + 120
        pasteRestartTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) {
            [weak self] timer in
            guard let self, !self.shuttingDown else {
                timer.invalidate()
                return
            }
            let expired = DispatchTime.now() >= deadline
            guard expired || self.pasteShortcut.isTrusted() || self.pasteShortcut.hasAccess()
            else { return }
            timer.invalidate()
            self.pasteRestartTimer = nil
            self.refreshPasteAccess()
            guard !expired else { return }
            do {
                try self.restartApp()
            } catch {
                self.settingsWindow?.showPageError(error.localizedDescription, on: "general")
            }
        }
    }

    private func refreshPasteAccess() {
        settingsWindow?.updatePasteAccess(
            preview || !settings.pasteOnSelect || pasteShortcut.hasAccess(),
            waiting: pasteRestartTimer != nil)
    }

    // MARK: - Launch at login

    func refreshLoginItemSettings() {
        guard !preview, Bundle.main.bundleURL.pathExtension == "app" else {
            settingsWindow?.updateLaunchAtLogin(
                enabled: false, note: "Launch at login is available in the regular Mnevo app.",
                canChange: false)
            return
        }
        switch SMAppService.mainApp.status {
        case .enabled:
            settingsWindow?.updateLaunchAtLogin(
                enabled: true, note: "Mnevo will start when you sign in.")
        case .requiresApproval:
            settingsWindow?.updateLaunchAtLogin(
                enabled: true, note: "Allow Mnevo in Login Items Settings to finish enabling it.",
                needsApproval: true)
        case .notRegistered, .notFound:
            // A new app may have no login-item record until its first registration.
            settingsWindow?.updateLaunchAtLogin(
                enabled: false, note: "Start Mnevo automatically when you sign in.")
        @unknown default:
            settingsWindow?.updateLaunchAtLogin(
                enabled: false, note: "The login item status is unavailable.", canChange: false)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) -> String? {
        guard !preview, Bundle.main.bundleURL.pathExtension == "app" else {
            return "Open Mnevo.app to change launch at login."
        }
        let service = SMAppService.mainApp
        do {
            if enabled {
                if service.status != .enabled && service.status != .requiresApproval {
                    try service.register()
                }
            } else if service.status != .notRegistered {
                try service.unregister()
            }
            refreshLoginItemSettings()
            return nil
        } catch {
            refreshLoginItemSettings()
            if enabled && service.status == .requiresApproval { return nil }
            return "Could not change launch at login: \(error.localizedDescription)"
        }
    }

    @objc func storageInfo(_ sender: Any?) {
        openSettings(nil)
        settingsWindow?.selectStorageTab()
    }
}
