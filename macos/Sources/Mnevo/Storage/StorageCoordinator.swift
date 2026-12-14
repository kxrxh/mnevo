import AppKit

extension AppDelegate {
    // MARK: - History maintenance

    @objc func clearHistory(_ sender: Any?) {
        guard !storageOperationPending else { return }
        let alert = NSAlert()
        alert.messageText = "Clear clipboard history?"
        alert.informativeText = "This removes unpinned items from Mnevo. Pinned items are kept."
        alert.addButton(withTitle: "Clear History")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        clearRecordedHistory()
    }

    func clearRecordedHistory() {
        guard beginStorageWork("Clearing history…") else { return }
        // A pre-clear acquisition must not save later or be retried from the current clipboard.
        invalidateCapture()
        storageQueue.async { [self] in
            do {
                _ = try storage.json("clear", as: [String: String].self)
                DispatchQueue.main.async {
                    self.retentionIssue = nil
                    self.images.removeAllObjects()
                    self.cursor = nil
                    self.reload()
                    self.finishStorageWork(message: "History cleared.")
                }
            } catch { DispatchQueue.main.async { self.finishStorageWork(error: error) } }
        }
    }

    // MARK: - Retention and usage

    func configureHistoryLimits(_ limit: HistoryLimits) {
        scheduleExpiry(limit.days)
        guard let storage else { return }
        storageQueue.async { [weak self] in
            let result = Result { try storage.restoreHistoryLimits(limit) }
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success: self.retentionIssue = nil
                case .failure(let error): self.retentionIssue = error.localizedDescription
                }
                self.updateHistoryStatus()
            }
        }
    }

    private func scheduleExpiry(_ days: Int) {
        expiryTimer?.invalidate()
        expiryTimer = nil
        guard days > 0 && !preview else { return }
        expiryTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            self?.expireHistory()
        }
        expiryTimer?.tolerance = 60
    }

    func expireHistory() {
        guard !shuttingDown, !storageOperationPending, !restoring, snippetEditor == nil,
            let storage
        else { return }
        storageQueue.async { [weak self] in
            let result = Result { try storage.expireHistory() }
            DispatchQueue.main.async {
                guard let self, !self.shuttingDown else { return }
                switch result {
                case .failure(let error):
                    self.retentionIssue = error.localizedDescription
                    self.updateHistoryStatus()
                case .success(let count):
                    guard count > 0 else { return }
                    self.images.removeAllObjects()
                    self.refreshStorageUsage()
                    if self.snippetEditor != nil {
                        self.refreshAfterEditing = true
                    } else if self.panel?.isVisible == true {
                        self.reload(immediate: true)
                    } else {
                        self.renderedQuery = nil
                    }
                }
            }
        }
    }

    func refreshStorageUsage() {
        guard settingsWindow?.isStorageTabSelected == true, let storage, !storageRefreshPending
        else { return }
        storageRefreshPending = true
        storageQueue.async { [weak self] in
            let result = Result { try storage.usage() }
            DispatchQueue.main.async {
                guard let self else { return }
                self.storageRefreshPending = false
                switch result {
                case .success(let usage): self.settingsWindow?.updateStorageUsage(usage)
                case .failure(let error):
                    self.settingsWindow?.setStorageBusy(
                        self.storageOperationPending, error: error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Operation state

    func beginStorageWork(_ message: String) -> Bool {
        guard storage != nil, !storageOperationPending else { return false }
        storageOperationPending = true
        closePreview()
        updateHistoryStatus()
        settingsWindow?.setStorageBusy(true, message: message)
        return true
    }

    func finishStorageWork(message: String = "", error: Error? = nil) {
        storageOperationPending = false
        updateHistoryStatus()
        if let error { self.message.stringValue = error.localizedDescription }
        settingsWindow?.setStorageBusy(false, message: message, error: error?.localizedDescription)
        refreshStorageUsage()
    }

    // MARK: - Applying a history limit

    func applyHistoryLimits(_ limit: HistoryLimits) {
        guard limit.isValid, beginStorageWork("Checking history limits…") else {
            return
        }
        storageQueue.async { [self] in
            let plan = Result { try storage.removalsForLimits(limit) }
            DispatchQueue.main.async { [self] in
                switch plan {
                case .failure(let error): finishStorageWork(error: error)
                case .success(let count):
                    guard confirmHistoryLimits(removalCount: count) else {
                        finishStorageWork()
                        return
                    }
                    saveHistoryLimits(limit)
                }
            }
        }
    }

    private func confirmHistoryLimits(removalCount: Int64) -> Bool {
        guard removalCount > 0 else { return true }

        let alert = NSAlert()
        alert.messageText =
            removalCount == 1 ? "Remove 1 history item?" : "Remove \(removalCount) history items?"
        alert.informativeText =
            "These items exceed the new limits. Pinned items are kept. Removed items cannot be restored."
        alert.addButton(withTitle: "Apply Limits")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func saveHistoryLimits(_ limit: HistoryLimits) {
        settingsWindow?.setStorageBusy(true, message: "Applying history limits…")
        storageQueue.async { [self] in
            let result = Result { try storage.setHistoryLimits(limit) }
            DispatchQueue.main.async { [self] in
                switch result {
                case .failure(let error): finishStorageWork(error: error)
                case .success:
                    retentionIssue = nil
                    settings.historyLimits = limit
                    scheduleExpiry(limit.days)
                    settingsStore?.save(settings)
                    settingsWindow?.update(settings)
                    images.removeAllObjects()
                    cursor = nil
                    reload()
                    finishStorageWork(message: "History limits saved.")
                }
            }
        }
    }

    // MARK: - Disk compaction

    func compactStorage() {
        guard beginStorageWork("Freeing unused space…") else { return }
        storageQueue.async { [self] in
            let result = Result { try storage.compact() }
            DispatchQueue.main.async { [self] in
                switch result {
                case .success: finishStorageWork(message: "Cleanup complete.")
                case .failure(let error): finishStorageWork(error: error)
                }
            }
        }
    }
}
