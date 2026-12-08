import AppKit

extension AppDelegate {
    // MARK: - Capture changed clipboard contents

    func poll() {
        guard recording, !capturePending, !restoring else { return }
        let board = clipboard
        guard board.changeCount != lastCount else { return }
        lastCount = board.changeCount

        do {
            let snapshot = try autoreleasepool { try capture(board) }
            guard var snapshot else { return }
            let source = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
            snapshot.detail = source + (snapshot.detail.isEmpty ? "" : " · \(snapshot.detail)")

            capturePending = true
            storageQueue.async { [self] in
                let result = Result { try autoreleasepool { try storage.save(snapshot) } }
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
