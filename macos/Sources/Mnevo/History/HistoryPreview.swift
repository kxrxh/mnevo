import AppKit

extension AppDelegate: NSWindowDelegate {
    func windowDidResignKey(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if NSApplication.shared.keyWindow !== self.panel
                && NSApplication.shared.keyWindow !== self.previewPane
            {
                self.closePreview()
            }
        }
    }

    // MARK: - Preview lifetime

    func closePreview() {
        pendingPreview?.cancel()
        previewGeneration += 1
        hoveredID = nil
        shownPreviewID = nil

        previewPane?.dismiss()
        previewPane = nil
    }

    // MARK: - Dwell and keyboard preview requests

    func hoverRow(_ row: Int?, delay: TimeInterval? = nil, focus: Bool = false) {
        guard snippetEditor == nil, !storageOperationPending, let row, rows.indices.contains(row)
        else {
            pendingPreview?.cancel()
            hoveredID = nil
            return
        }

        let entry = rows[row]
        if shownPreviewID == entry.id {
            if focus, let pane = previewPane {
                pane.makeKeyAndOrderFront(nil)
                pane.makeFirstResponder(pane.text)
            }
            return
        }
        previewPane?.dismiss()
        previewPane = nil
        shownPreviewID = nil
        hoveredID = entry.id
        if table.selectedRow != row {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        pendingPreview?.cancel()
        previewGeneration += 1
        let requestGeneration = previewGeneration

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.storageQueue.async {
                let info = try? self.storage.json(
                    "preview-info", id: entry.id, as: PreviewInfo.self)
                let bytes =
                    info == nil
                    ? nil
                    : try? self.storage.data(entry.id, item: 0, kind: "local.clipkeep.preview")
                DispatchQueue.main.async {
                    guard self.previewGeneration == requestGeneration, self.panel.isVisible,
                        self.hoveredID == entry.id
                    else { return }
                    self.shownPreviewID = entry.id
                    let pane = self.previewPane ?? PreviewPane()
                    self.previewPane = pane
                    pane.onEscape = { [weak owner = self] in owner?.closePreview() }
                    pane.applyAppearance(self.settings)
                    pane.show(entry: entry, info: info, bytes: bytes, beside: self.panel)
                    if focus {
                        pane.makeKeyAndOrderFront(nil)
                        pane.makeFirstResponder(pane.text)
                    }
                }
            }
        }

        pendingPreview = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + (delay ?? settings.hoverDelay), execute: work)
    }

    @objc func previewSelected(_ sender: Any?) {
        guard let entry = entryForAction(sender),
            let row = rows.firstIndex(where: { $0.id == entry.id })
        else { return }
        hoverRow(row, delay: 0, focus: true)
    }
}
