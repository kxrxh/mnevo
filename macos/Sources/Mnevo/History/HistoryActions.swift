import AppKit

extension AppDelegate {
    @objc func newestPage(_ sender: Any?) {
        guard resultsReady, !storageOperationPending else { return }
        cursor = 0
        reload()
    }

    @objc func olderPage(_ sender: Any?) {
        guard resultsReady, hasMore, !storageOperationPending, let last = rows.last else { return }
        cursor = last.id
        reload()
    }

    @objc func copySelected(_ sender: Any?) {
        guard !restoring, !storageOperationPending else { return }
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
        let id = rows[table.selectedRow].id
        restoring = true
        refreshHistoryControls()
        message.stringValue = "Copying…"
        storageQueue.async { [self] in
            let result = Result { try storage.load(id) }
            DispatchQueue.main.async { [self] in
                defer {
                    restoring = false
                    refreshHistoryControls()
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

    @objc func deleteSelected(_ sender: Any?) {
        guard canUseSelection else { return }
        let id = rows[table.selectedRow].id
        storageQueue.async { [self] in
            do {
                _ = try storage.json("delete", id: id, as: [String: String].self)
                DispatchQueue.main.async { self.reload() }
            } catch {
                DispatchQueue.main.async { self.message.stringValue = error.localizedDescription }
            }
        }
    }
}
