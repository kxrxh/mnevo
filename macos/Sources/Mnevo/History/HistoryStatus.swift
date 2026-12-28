import AppKit

extension AppDelegate {
    var knownEmptyHistory: Bool {
        resultsReady && renderedQuery == "" && renderedCursor == nil && rows.isEmpty
    }

    var canUseSelection: Bool {
        resultsReady && !restoring && !storageOperationPending
            && snippetEditor == nil && panel?.attachedSheet == nil
            && rows.indices.contains(table.selectedRow)
    }

    // MARK: - Enabled controls

    func refreshHistoryControls() {
        let paging = hasMore || cursor != nil
        newest.isHidden = !paging
        older.isHidden = !paging
        newest.isEnabled = resultsReady && cursor != nil && !storageOperationPending && !restoring
        older.isEnabled = resultsReady && hasMore && !storageOperationPending && !restoring
        clearButton?.isEnabled = !storageOperationPending && !restoring && !knownEmptyHistory
        // The empty list still receives navigation and search keys while a page loads.
        table.isEnabled = !storageOperationPending && !restoring && snippetEditor == nil
    }

    // MARK: - Status message priority

    private var selectionHint: String {
        guard settings.pasteOnSelect, previousApp != nil else {
            return "Return to copy · ⌘V to paste"
        }
        return pasteShortcut.hasAccess()
            ? "Return to paste" : "Copy only · Allow Accessibility to paste"
    }

    func updateHistoryStatus() {
        refreshHistoryControls()
        if storageOperationPending {
            message.stringValue = "Updating history…"
        } else if restoring {
            message.stringValue = "Copying…"
        } else if historyLoadFailed {
            message.stringValue =
                search.stringValue.utf8.count > 1024
                ? "Use a shorter search" : "Couldn’t load history"
        } else if !resultsReady {
            message.stringValue = "Searching…"
        } else if preview {
            message.stringValue = "Preview · recording off"
        } else if openShortcutIssue != nil {
            message.stringValue = "Open shortcut unavailable · ⌘, for settings"
        } else if !recording {
            message.stringValue =
                rows.isEmpty ? "Paused · use More to resume" : "Paused · \(selectionHint)"
        } else if retentionIssue != nil {
            message.stringValue = "History cleanup failed"
        } else if captureIssue != nil {
            message.stringValue = "Last copy wasn’t saved"
        } else if knownEmptyHistory {
            message.stringValue =
                settings.openShortcut.map { "Open with \($0.displayName)" } ?? "Settings: ⌘,"
        } else if rows.isEmpty {
            message.stringValue = cursor != nil ? "Use Newest to go back" : "Try another search"
        } else {
            message.stringValue = selectionHint
        }
        if !historyLoadFailed {
            message.toolTip =
                openShortcutIssue ?? retentionIssue ?? (recording && !preview ? captureIssue : nil)
                ?? message.stringValue
        }
    }
}
