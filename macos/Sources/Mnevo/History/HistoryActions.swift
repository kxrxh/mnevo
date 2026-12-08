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

    @objc func copySelected(_ sender: Any?) {
        guard !restoring, !storageOperationPending, snippetEditor == nil, panel.attachedSheet == nil
        else { return }
        if historyLoadFailed {
            retryHistory(nil)
            return
        }
        guard resultsReady && renderedQuery == search.stringValue && renderedCursor == cursor else {
            copyAfterSearch = true
            reload(immediate: true)
            return
        }
        guard rows.indices.contains(table.selectedRow) else { return }
        let entryID = rows[table.selectedRow].id
        let changeCount = clipboard.changeCount

        restoring = true
        refreshHistoryControls()
        message.stringValue = "Copying…"

        storageQueue.async { [self] in
            let result = Result { try storage.load(entryID) }
            DispatchQueue.main.async { [self] in
                defer {
                    restoring = false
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
                    lastCount = clipboard.changeCount
                    captureIssue = nil
                    panel.orderOut(nil)
                    previousApp?.activate(options: [])
                } catch {
                    message.stringValue = "Couldn’t copy — try again"
                    message.toolTip = error.localizedDescription
                }
            }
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
