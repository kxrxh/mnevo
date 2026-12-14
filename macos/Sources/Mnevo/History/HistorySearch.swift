import AppKit

extension AppDelegate: NSSearchFieldDelegate {
    // MARK: - Asynchronous history loading

    func reload(immediate: Bool = false, selecting selectionID: Int64? = nil) {
        closePreview()
        pendingSearch?.cancel()
        generation += 1
        let requestGeneration = generation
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
                let result = try self.storage.page(query: query, before: before)
                DispatchQueue.main.async { [self] in
                    guard self.generation == requestGeneration else { return }
                    self.presentHistoryPage(
                        result, query: query, before: before, selecting: selectionID)
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.generation == requestGeneration else { return }
                    self.showHistoryLoadError(error)
                }
            }
        }

        pendingSearch = work
        storageQueue.asyncAfter(deadline: .now() + (immediate ? 0 : 0.12), execute: work)
    }

    private func presentHistoryPage(
        _ page: HistoryPage, query: String, before: HistoryCursor?, selecting selectionID: Int64?
    ) {
        rows = page.entries
        hasMore = page.hasMore
        nextCursor = page.nextCursor
        renderedQuery = query
        renderedCursor = before
        resultsReady = true
        resizeHistoryToContents()
        table.reloadData()
        emptyLabel.isHidden = !rows.isEmpty
        emptyLabel.stringValue =
            before != nil
            ? "No older items."
            : query.isEmpty
                ? (!recording && !preview
                    ? "Recording is paused."
                    : "Copy text, an image or a file to start.")
                : "No matching items."
        if !rows.isEmpty {
            table.selectRowIndexes(
                IndexSet(integer: rows.firstIndex { $0.id == selectionID } ?? 0),
                byExtendingSelection: false)
        }
        updateHistoryStatus()
        if let originalCount = copyAfterSearch {
            copyAfterSearch = nil
            guard originalCount == clipboard.changeCount else {
                message.stringValue = "Clipboard changed — copy cancelled"
                message.toolTip = message.stringValue
                return
            }
            copySelection(changeCount: originalCount)
        }
    }

    // MARK: - Error recovery

    func showHistoryLoadError(_ error: Error) {
        rows = []
        resultsReady = false
        copyAfterSearch = nil
        hasMore = false
        nextCursor = nil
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
            cursor = nil
        }
        copyAfterSearch = nil
        reload(immediate: true)
    }

    // MARK: - Search-field events

    @objc func searchChanged(_ sender: Any?) {
        guard search.stringValue != requestedQuery else { return }
        copyAfterSearch = nil
        cursor = nil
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
