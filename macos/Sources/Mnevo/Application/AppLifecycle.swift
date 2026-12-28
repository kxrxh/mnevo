import AppKit

extension AppDelegate: NSApplicationDelegate {
    // MARK: - Startup

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            try openStorage()

            setupWindow()
            setupMenu()
            installMainMenu()
            images.countLimit = 32
            images.totalCostLimit = 4 * 1024 * 1024
            installHistoryKeyMonitor()

            try startClipboardMonitoring()
            configureHistoryLimits(settings.historyLimits)
            updateRecordingPresentation()
            if !recoverPasteAfterUpdate(), preview || settings.openHistoryOnLaunch {
                showHistory(nil)
            }
        } catch { showFatal(error) }
    }

    private func openStorage() throws {
        let path = try mnevoStoragePath(preview: preview)
        if path != ":memory:" {
            let base = URL(fileURLWithPath: path).deletingLastPathComponent().path
            try FileManager.default.createDirectory(
                atPath: base, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o700], ofItemAtPath: base)
        }
        storage = try Storage(path: path)
        if path != ":memory:" {
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: path)
        }
    }

    private func installHistoryKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow, self.panel.attachedSheet == nil,
                self.snippetEditor == nil
            else { return event }
            if self.handleLocalShortcut(event) { return nil }
            guard self.resultsReady,
                event.modifierFlags.intersection([.command, .shift, .control, .option])
                    == .command,
                let value = event.charactersIgnoringModifiers, let number = Int(value),
                (1...9).contains(number), self.rows.count >= number
            else { return event }
            self.table.selectRowIndexes(
                IndexSet(integer: number - 1), byExtendingSelection: false)
            self.copySelected(nil)
            return nil
        }
    }

    private func startClipboardMonitoring() throws {
        if preview {
            recording = false
            try PreviewSamples.save(to: storage)
        } else {
            lastCount = clipboard.changeCount
            setupHotkey()
            timer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) {
                [weak self] _ in self?.poll()
            }
            timer?.tolerance = 0.1
        }
    }

    // MARK: - Application and window activity

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool)
        -> Bool
    {
        if settings.showMenuBarIcon { showHistory(nil) } else { openSettings(nil) }
        return false
    }

    func applicationDidResignActive(_ notification: Notification) {
        cancelCopy()
        closePreview()
        releaseThumbnails()
    }

    // MARK: - Shutdown

    func applicationWillTerminate(_ notification: Notification) {
        shuttingDown = true
        cancelCopy()
        timer?.invalidate()
        expiryTimer?.invalidate()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        pendingSearch?.cancel()
        releaseHotkeys()
        storageQueue.sync { _ = try? storage?.json("checkpoint", as: [String: String].self) }
        if preview { clipboard.releaseGlobally() }
    }

    // MARK: - Startup failure

    func showFatal(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Mnevo could not start"
        alert.informativeText = error.localizedDescription
        alert.runModal()
        NSApplication.shared.terminate(nil)
    }
}
