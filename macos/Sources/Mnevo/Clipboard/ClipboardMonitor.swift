import AppKit

extension AppDelegate {
    // MARK: - Capture changed clipboard contents

    func poll() {
        guard recording, !capturePending, !restoring, !shuttingDown else { return }
        let board = clipboard
        let changeCount = board.changeCount
        guard changeCount != lastCount || captureRetryCount > 0 else { return }
        if changeCount != lastCount { captureRetryCount = 0 }
        lastCount = changeCount
        capturePending = true
        let generation = captureGeneration

        let name = board.name
        let source = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
        captureQueue.async { [weak self] in
            let result: Result<ClipboardCapture?, Error> = Result {
                return try autoreleasepool { try capture(named: name) }
            }
            DispatchQueue.main.async {
                self?.finishCapture(
                    result, source: source, generation: generation, changeCount: changeCount)
            }
        }
    }

    private func finishCapture(
        _ result: Result<ClipboardCapture?, Error>, source: String, generation: Int,
        changeCount: Int
    ) {
        guard recording, !shuttingDown, captureGeneration == generation,
            clipboard.changeCount == changeCount
        else {
            capturePending = false
            return
        }

        do {
            guard var snapshot = try result.get() else {
                captureRetryCount = 0
                capturePending = false
                return
            }
            snapshot.detail = source + (snapshot.detail.isEmpty ? "" : " · \(snapshot.detail)")
            let captured = snapshot
            let save = DispatchWorkItem { [self] in
                let result = Result { try autoreleasepool { try storage.save(captured) } }
                DispatchQueue.main.async { [self] in
                    guard captureGeneration == generation else { return }
                    pendingSave = nil
                    capturePending = false
                    switch result {
                    case .success:
                        captureRetryCount = 0
                        captureIssue = nil
                        retentionIssue = nil
                        if !panel.isVisible {
                            renderedQuery = nil
                        } else if snippetEditor != nil {
                            refreshAfterEditing = true
                        } else {
                            let selection =
                                rows.indices.contains(table.selectedRow)
                                ? rows[table.selectedRow].id : nil
                            reload(immediate: true, selecting: selection)
                        }
                    case .failure(let error):
                        captureFailed(error, changeCount: changeCount)
                    }
                }
            }
            pendingSave = save
            storageQueue.async(execute: save)
        } catch {
            capturePending = false
            captureFailed(error, changeCount: changeCount)
        }
    }

    func captureFailed(_ error: Error, changeCount: Int) {
        // The regular poll timer provides backoff. Never replay a superseded change.
        if (error as? MnevoError)?.retryable == true, captureRetryCount < 2,
            lastCount == changeCount, clipboard.changeCount == changeCount
        {
            captureRetryCount += 1
        } else {
            captureRetryCount = 0
        }
        captureIssue = error.localizedDescription
        updateHistoryStatus()
    }

    func invalidateCapture() {
        captureGeneration += 1
        captureRetryCount = 0
        lastCount = clipboard.changeCount
        if let pendingSave {
            pendingSave.cancel()
            self.pendingSave = nil
            capturePending = false
        }
    }

    // MARK: - Recording controls

    @objc func toggleRecording(_ sender: NSMenuItem) {
        guard !preview else { return }
        recording.toggle()
        invalidateCapture()
        sender.title = recording ? "Pause Recording" : "Resume Recording"
        updateRecordingPresentation()
        if knownEmptyHistory {
            emptyLabel.stringValue =
                recording ? "Copy text, an image or a file to start." : "Recording is paused."
        }
    }

    func updateRecordingPresentation() {
        let paused = !recording && !preview
        statusItem?.button?.image = NSImage(
            systemSymbolName: paused ? "pause.circle" : "clipboard",
            accessibilityDescription: paused
                ? "Mnevo — recording paused" : "Mnevo clipboard history")
        statusItem?.button?.toolTip =
            paused
            ? "Recording paused — right-click to resume"
            : "Mnevo — click for history, right-click for options"
        updateHistoryStatus()
    }
}
