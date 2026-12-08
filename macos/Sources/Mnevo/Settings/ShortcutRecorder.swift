import AppKit

final class ShortcutRecorder: NSButton {
    var shortcut: KeyboardShortcut? {
        didSet { refreshTitle() }
    }

    var onShortcut: ((KeyboardShortcut) -> Void)?
    var onRecording: ((Bool) -> Void)?
    private(set) var recording = false
    override var acceptsFirstResponder: Bool { true }

    init(shortcut: KeyboardShortcut?, name: String) {
        self.shortcut = shortcut
        super.init(frame: .zero)
        bezelStyle = .rounded
        font = .systemFont(ofSize: 13, weight: .medium)
        target = self
        action = #selector(beginRecording)
        identifier = NSUserInterfaceItemIdentifier("shortcutRecorder.\(name)")
        setAccessibilityLabel("\(name) shortcut")
        toolTip = "Click, then press a shortcut. Escape cancels."
        refreshTitle()
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - Recording lifecycle

    @objc private func beginRecording() {
        guard !recording else { return }
        window?.makeFirstResponder(self)
        recording = true
        onRecording?(true)
        refreshTitle()
    }

    func stopRecording() {
        guard recording else { return }
        recording = false
        refreshTitle()
        onRecording?(false)
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    // MARK: - Keyboard events

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard recording else {
            super.keyDown(with: event)
            return
        }

        if event.keyCode == 53 {
            stopRecording()
            return
        }

        if event.keyCode == 48 {
            stopRecording()
            if event.modifierFlags.contains(.shift) {
                window?.selectPreviousKeyView(self)
            } else {
                window?.selectNextKeyView(self)
            }
            return
        }

        let captured = KeyboardShortcut(
            keyCode: event.keyCode,
            modifiers: event.modifierFlags.intersection(KeyboardShortcut.modifierMask).rawValue
        )
        // Apply while recording is suspended; the app restores global registration after the callback.
        onShortcut?(captured)
        stopRecording()
    }

    private func refreshTitle() {
        title = recording ? "Type shortcut…" : (shortcut?.displayName ?? "Record shortcut…")
        setAccessibilityValue(title)
    }
}
