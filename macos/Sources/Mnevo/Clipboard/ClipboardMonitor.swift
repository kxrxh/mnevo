import AppKit

extension AppDelegate {
    // MARK: - Capture changed clipboard contents

    func poll() {
        guard recording, !capturePending, !restoring, !shuttingDown else { return }
        let board = clipboard
        let changeCount = board.changeCount
        guard changeCount != lastCount else { return }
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
        guard !shuttingDown, captureGeneration == generation, clipboard.changeCount == changeCount
        else {
            capturePending = false
            return
        }

        do {
            guard var snapshot = try result.get() else {
                capturePending = false
                return
            }
            snapshot.detail = source + (snapshot.detail.isEmpty ? "" : " · \(snapshot.detail)")
            let captured = snapshot
            storageQueue.async { [self] in
                let result = Result { try autoreleasepool { try storage.save(captured) } }
                DispatchQueue.main.async { [self] in
                    capturePending = false
                    switch result {
                    case .success:
                        captureIssue = nil
                        if panel.isVisible && cursor == nil && snippetEditor == nil { reload() }
                        if settingsWindow?.window?.isVisible == true
                            && settingsWindow?.isStorageTabSelected == true
                        {
                            refreshStorageUsage()
                        }
                    case .failure(let error):
                        captureIssue = error.localizedDescription
                        updateHistoryStatus()
                    }
                }
            }
        } catch {
            capturePending = false
            captureIssue = error.localizedDescription
            updateHistoryStatus()
        }
    }

    // MARK: - Recording controls

    @objc func toggleRecording(_ sender: NSMenuItem) {
        guard !preview else { return }
        recording.toggle()
        lastCount = clipboard.changeCount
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
