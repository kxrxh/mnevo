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

    func configureHistoryLimit(_ limit: Int) {
        guard let storage else { return }
        storageQueue.async { [weak self] in
            let result = Result { try storage.restoreHistoryLimit(limit) }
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

    func applyHistoryLimit(_ limit: Int) {
        guard (0...1_000_000).contains(limit), beginStorageWork("Checking history limit…") else {
            return
        }
        storageQueue.async { [self] in
            let plan = Result { try storage.removalsForLimit(limit) }
            DispatchQueue.main.async { [self] in
                switch plan {
                case .failure(let error): finishStorageWork(error: error)
                case .success(let count):
                    guard confirmHistoryLimit(limit, removalCount: count) else {
                        finishStorageWork()
                        return
                    }
                    saveHistoryLimit(limit)
                }
            }
        }
    }

    private func confirmHistoryLimit(_ limit: Int, removalCount: Int64) -> Bool {
        guard removalCount > 0 else { return true }

        let alert = NSAlert()
        alert.messageText = "Limit history to \(limit) unpinned items?"
        alert.informativeText =
            "This will remove older unpinned items (currently \(removalCount) over the limit). Pinned items are kept and do not count toward this limit. Removed items cannot be restored."
        alert.addButton(withTitle: "Apply Limit")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func saveHistoryLimit(_ limit: Int) {
        settingsWindow?.setStorageBusy(true, message: "Applying history limit…")
        storageQueue.async { [self] in
            let result = Result { try storage.setHistoryLimit(limit) }
            DispatchQueue.main.async { [self] in
                switch result {
                case .failure(let error): finishStorageWork(error: error)
                case .success:
                    retentionIssue = nil
                    settings.historyLimit = limit
                    settingsStore?.save(settings)
                    settingsWindow?.update(settings)
                    images.removeAllObjects()
                    cursor = nil
                    reload()
                    finishStorageWork(message: "History limit saved.")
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
