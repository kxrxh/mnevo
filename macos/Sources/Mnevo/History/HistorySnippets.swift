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
        updateSnippet(entry.id) { try $0.setPinned(entry.id, pinned: !entry.pinned) }
    }

    @objc func renameSelected(_ sender: Any?) {
        guard let entry = entryForAction(sender) else { return }
        closePreview()
        copyAfterSearch = false
        let editor = SnippetNameSheet(name: entry.customTitle ?? "")
        snippetEditor = editor
        refreshHistoryControls()
        editor.present(on: panel) { [weak self] name in
            guard let self else { return }
            self.snippetEditor = nil
            self.refreshHistoryControls()
            self.panel.makeFirstResponder(self.table)
            guard let name else { return }
            self.updateSnippet(entry.id) { try $0.rename(entry.id, name: name) }
        }
    }

    private func updateSnippet(_ id: Int64, change: @escaping (Storage) throws -> Void) {
        guard beginStorageWork("Saving snippet…") else { return }
        copyAfterSearch = false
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

    // MARK: - Row context menu

    func selectionMenu() -> NSMenu {
        let menu = NSMenu()
        guard let entry = entryForAction(nil) else { return menu }
        addSnippetActions(to: menu, entry: entry)
        menu.addItem(.separator())
        for (title, action) in [
            ("Preview", #selector(previewSelected(_:))),
            ("Delete", #selector(deleteSelected(_:))),
        ] {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = entry
        }
        return menu
    }

    func addSnippetActions(to menu: NSMenu, entry: HistoryEntry? = nil) {
        let pin = menu.addItem(
            withTitle: "Pin to Top", action: #selector(togglePinSelected(_:)), keyEquivalent: "")
        pin.target = self
        pin.representedObject = entry
        pin.image = NSImage(systemSymbolName: "pin", accessibilityDescription: nil)
        let rename = menu.addItem(
            withTitle: "Name Snippet…", action: #selector(renameSelected(_:)), keyEquivalent: "")
        rename.target = self
        rename.representedObject = entry
        rename.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
    }
}
