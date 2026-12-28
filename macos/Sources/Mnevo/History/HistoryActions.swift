import AppKit

extension AppDelegate {
    // MARK: - Pagination

    @objc func newestPage(_ sender: Any?) {
        guard resultsReady, !storageOperationPending else { return }
        cursor = nil
        reload()
    }

    @objc func olderPage(_ sender: Any?) {
        guard resultsReady, hasMore, !storageOperationPending, let nextCursor else { return }
        cursor = nextCursor
        reload()
    }

    // MARK: - Restore the selection to the clipboard

    func cancelCopy() {
        copyAfterSearch = nil
        guard restoring else { return }
        restoreID = nil
        updateHistoryStatus()
    }

    @objc func copySelected(_ sender: Any?) {
        if sender is HistoryTable && !resultsReady { return }
        copySelection(changeCount: clipboard.changeCount)
    }

    func copySelection(changeCount: Int) {
        guard !restoring, !storageOperationPending, snippetEditor == nil, panel.attachedSheet == nil
        else { return }
        if historyLoadFailed {
            retryHistory(nil)
            return
        }
        guard resultsReady && renderedQuery == search.stringValue && renderedCursor == cursor else {
            copyAfterSearch = changeCount
            reload(immediate: true)
            return
        }
        guard rows.indices.contains(table.selectedRow) else { return }
        let entryID = rows[table.selectedRow].id

        let requestID = UUID()
        restoreID = requestID
        refreshHistoryControls()
        message.stringValue = "Copying…"

        storageQueue.async { [self] in
            let result = Result { try storage.load(entryID) }
            DispatchQueue.main.async { [self] in
                guard restoreID == requestID else { return }
                defer {
                    restoreID = nil
                    refreshHistoryControls()
                }
                guard clipboard.changeCount == changeCount else {
                    message.stringValue = "Clipboard changed — copy cancelled"
                    message.toolTip = message.stringValue
                    return
                }

                do {
                    let formats = try result.get()
                    try restore(formats, to: clipboard)
                    captureRetryCount = 0
                    lastCount = clipboard.changeCount
                    captureIssue = nil
                    panel.orderOut(nil)
                    returnToPreviousApp()
                } catch {
                    message.stringValue = "Couldn’t copy — try again"
                    message.toolTip = error.localizedDescription
                }
            }
        }
    }

    private func returnToPreviousApp() {
        guard let target = previousApp, target.activate(options: []) else { return }
        guard settings.pasteOnSelect, !preview else { return }
        let restoredCount = lastCount
        let historyGeneration = generation
        pasteShortcut.send(to: target) { [weak self] in
            guard let self else { return false }
            return !self.shuttingDown && !self.panel.isVisible && self.settings.pasteOnSelect
                && self.generation == historyGeneration
                && self.clipboard.changeCount == restoredCount
        }
    }

    // MARK: - Delete the selection

    @objc func deleteSelected(_ sender: Any?) {
        guard let entry = entryForAction(sender) else { return }
        let entryID = entry.id
        storageQueue.async { [self] in
            do {
                _ = try storage.json("delete", id: entryID, as: [String: String].self)
                DispatchQueue.main.async { self.reload() }
            } catch {
                DispatchQueue.main.async { self.message.stringValue = error.localizedDescription }
            }
        }
    }
}
