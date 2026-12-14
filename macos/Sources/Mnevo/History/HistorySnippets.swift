import AppKit

extension AppDelegate {
    // MARK: - Selected item actions

    func entryForAction(_ sender: Any?) -> HistoryEntry? {
        guard !restoring, !storageOperationPending, snippetEditor == nil,
            panel?.attachedSheet == nil
        else { return nil }
        // A clipboard refresh can change selection while an item menu is tracking.
        if let represented = (sender as? NSMenuItem)?.representedObject {
            return represented as? HistoryEntry
        }
        guard canUseSelection else { return nil }
        return rows[table.selectedRow]
    }

    @objc func togglePinSelected(_ sender: Any?) {
        guard let entry = entryForAction(sender) else { return }
        if entry.pinned && settings.historyLimits != HistoryLimits() {
            let alert = NSAlert()
            alert.messageText = "Unpin this item?"
            alert.informativeText =
                "Your history limits will apply immediately. This item or other unpinned items may be deleted."
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Unpin")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        updateSnippet(entry.id) { try $0.setPinned(entry.id, pinned: !entry.pinned) }
    }

    @objc func renameSelected(_ sender: Any?) {
        guard let entry = entryForAction(sender) else { return }
        closePreview()
        copyAfterSearch = nil
        let editor = SnippetNameSheet(name: entry.customTitle ?? "")
        snippetEditor = editor
        refreshHistoryControls()
        editor.present(on: panel) { [weak self] name in
            guard let self else { return }
            self.snippetEditor = nil
            self.refreshHistoryControls()
            self.panel.makeFirstResponder(self.table)
            if self.refreshAfterEditing {
                self.refreshAfterEditing = false
                self.reload(immediate: true, selecting: entry.id)
            }
            guard let name else { return }
            self.updateSnippet(entry.id) { try $0.rename(entry.id, name: name) }
        }
    }

    private func updateSnippet(_ id: Int64, change: @escaping (Storage) throws -> Void) {
        guard beginStorageWork("Saving snippet…") else { return }
        copyAfterSearch = nil
        storageQueue.async { [self] in
            let result = Result { try change(storage) }
            DispatchQueue.main.async { [self] in
                switch result {
                case .success:
                    cursor = nil
                    reload(immediate: true, selecting: id)
                    finishStorageWork()
                case .failure(let error): finishStorageWork(error: error)
                }
            }
        }
    }
}
