import AppKit

extension AppDelegate: NSSearchFieldDelegate {
    func reload(immediate: Bool = false) {
        closePreview()
        pendingSearch?.cancel()
        generation += 1
        let version = generation
        let query = search.stringValue
        let before = cursor
        requestedQuery = query
        historyLoadFailed = false
        retryButton.isHidden = true
        resultsReady = false
        rows = []
        table.reloadData()
        emptyLabel.isHidden = false
        emptyLabel.stringValue = "Searching…"
        updateHistoryStatus()
        if query.utf8.count > 1024 {
            showHistoryLoadError(
                MnevoError(message: "Search is limited to 1024 bytes. Try a few words instead."))
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            do {
                let result = try self.storage.json(
                    "list-page", id: before, query: query, as: HistoryPage.self)
                DispatchQueue.main.async { [self] in
                    guard self.generation == version else { return }
                    self.rows = result.entries
                    self.hasMore = result.hasMore
                    self.renderedQuery = query
                    self.renderedCursor = before
                    self.resultsReady = true
                    self.resizeHistoryToContents()
                    self.table.reloadData()
                    self.emptyLabel.isHidden = !self.rows.isEmpty
                    self.emptyLabel.stringValue =
                        before > 0
                        ? "No older items."
                        : query.isEmpty
                            ? (!self.recording && !self.preview
                                ? "Recording is paused."
                                : "Copy text, an image or a file to start.")
                            : "No matching items."
                    if !self.rows.isEmpty {
                        self.table.selectRowIndexes(
                            IndexSet(integer: 0), byExtendingSelection: false)
                    }
                    self.updateHistoryStatus()
                    if self.copyAfterSearch {
                        self.copyAfterSearch = false
                        self.copySelected(nil)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.generation == version else { return }
                    self.showHistoryLoadError(error)
                }
            }
        }
        pendingSearch = work
        storageQueue.asyncAfter(deadline: .now() + (immediate ? 0 : 0.12), execute: work)
    }

    func showHistoryLoadError(_ error: Error) {
        rows = []
        resultsReady = false
        copyAfterSearch = false
        hasMore = false
        historyLoadFailed = true
        resizeHistoryToContents()
        table.reloadData()
        emptyLabel.isHidden = false
        let longSearch = search.stringValue.utf8.count > 1024
        emptyLabel.stringValue = longSearch ? "Search is too long." : "Couldn’t load history."
        retryButton.title = longSearch ? "Clear Search" : "Try Again"
        retryButton.isHidden = false
        message.toolTip = error.localizedDescription
        updateHistoryStatus()
    }

    @objc func retryHistory(_ sender: Any?) {
        if search.stringValue.utf8.count > 1024 {
            search.stringValue = ""
            cursor = 0
        }
        copyAfterSearch = false
        reload(immediate: true)
    }

    @objc func searchChanged(_ sender: Any?) {
        guard search.stringValue != requestedQuery else { return }
        copyAfterSearch = false
        cursor = 0
        reload()
    }

    func controlTextDidChange(_ notification: Notification) { searchChanged(notification.object) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector)
        -> Bool
    {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            copySelected(nil)
            return true
        }
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            panel.makeFirstResponder(table)
            if !rows.isEmpty {
                table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            }
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            panel.orderOut(nil)
            return true
        }
        return false
    }
}
