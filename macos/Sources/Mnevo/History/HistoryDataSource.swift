import AppKit

extension AppDelegate: NSTableViewDataSource, NSTableViewDelegate {
    // MARK: - History rows

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        rows[row].hasThumbnail && settings.showThumbnails ? 64 : 30
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = SelectionRow()
        view.selectionColor = settings.accentColor
        return view
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
        -> NSView?
    {
        let entry = rows[row]
        let identifier = NSUserInterfaceItemIdentifier("clip")
        let cell =
            table.makeView(withIdentifier: identifier, owner: self) as? ClipCell ?? ClipCell()
        cell.identifier = identifier

        let cached = images.object(forKey: NSNumber(value: entry.id))
        cell.configure(entry, shortcut: row + 1, image: cached, settings: settings)
        if panel.isVisible && entry.hasThumbnail && settings.showThumbnails && cached == nil
            && pendingImages[entry.id] == nil
        {
            loadThumbnail(for: entry, row: row)
        }
        return cell
    }

    // MARK: - Bounded thumbnail loading

    private func loadThumbnail(for entry: HistoryEntry, row: Int) {
        let thumbnailGeneration = imageGeneration
        pendingImages[entry.id] = thumbnailGeneration
        let historyGeneration = generation
        storageQueue.async { [self] in
            let bytes = try? storage.data(entry.id, item: 0, kind: "local.clipkeep.thumbnail")
            DispatchQueue.main.async { [self] in
                guard pendingImages[entry.id] == thumbnailGeneration else { return }
                pendingImages[entry.id] = nil
                guard imageGeneration == thumbnailGeneration, panel.isVisible,
                    settings.showThumbnails
                else { return }
                if let bytes, let image = NSImage(data: bytes) {
                    images.setObject(
                        image, forKey: NSNumber(value: entry.id),
                        cost: Int(image.size.width * image.size.height) * 4)
                    if generation == historyGeneration && rows.indices.contains(row)
                        && rows[row].id == entry.id,
                        let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false)
                            as? ClipCell
                    {
                        cell.thumbnailView.image = image
                    }
                }
            }
        }
    }

    func releaseThumbnails() {
        imageGeneration += 1
        pendingImages.removeAll()
        images.removeAllObjects()
        table.enumerateAvailableRowViews { rowView, _ in
            for column in 0..<rowView.numberOfColumns {
                (rowView.view(atColumn: column) as? ClipCell)?.thumbnailView.image = nil
            }
        }
    }
}
