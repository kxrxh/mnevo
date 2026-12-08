import AppKit
import Carbon
import ServiceManagement

extension AppDelegate {
    func applySettings(_ candidate: AppSettings) -> String? {
        let value = candidate.normalized()
        if let error = value.validationError() { return error }
        if !preview && (value.openShortcut != settings.openShortcut || openShortcutIssue != nil) {
            if let error = replaceOpenShortcut(value.openShortcut) { return error }
            openShortcutIssue = nil
        }
        let limitChanged = value.historyLimit != settings.historyLimit
        settings = value
        settingsStore?.save(value)
        if limitChanged { configureHistoryLimit(value.historyLimit) }
        statusItem?.isVisible = value.showMenuBarIcon
        applyAppearance()
        closePreview()
        settingsWindow?.update(value)
        settingsWindow?.updateOpenShortcutIssue(openShortcutIssue)
        updateHistoryStatus()
        return nil
    }

    @objc func openSettings(_ sender: Any?) {
        guard !focusModalWindow() else { return }
        helpWindow?.close()
        closePreview()
        panel?.orderOut(nil)
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(settings: settings) { [weak self] candidate in
                self?.applySettings(candidate)
            }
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
            settingsWindow?.onWindowBecameKey = { [weak self] in
                self?.refreshLoginItemSettings()
                self?.refreshStorageUsage()
            }
            settingsWindow?.onRefreshStorage = { [weak self] in self?.refreshStorageUsage() }
            settingsWindow?.onApplyHistoryLimit = { [weak self] in self?.applyHistoryLimit($0) }
            settingsWindow?.onCompactStorage = { [weak self] in self?.compactStorage() }
            settingsWindow?.onClearStorage = { [weak self] in self?.clearHistory(nil) }
            settingsWindow?.onRevealStorage = { [weak self] in
                guard let path = self?.storage?.path, path != ":memory:" else { return }
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
            if storageOperationPending {
                settingsWindow?.setStorageBusy(true, message: "Updating storage…")
            }
        }
        settingsWindow?.update(settings)
        settingsWindow?.updateOpenShortcutIssue(openShortcutIssue)
        refreshLoginItemSettings()
        refreshStorageUsage()
        NSApplication.shared.activate(ignoringOtherApps: true)
        settingsWindow?.showWindow(nil)
        settingsWindow?.window?.makeKeyAndOrderFront(nil)
    }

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
