import AppKit

final class SnippetNameSheet: NSWindowController, NSTextFieldDelegate {
    let nameField = NSTextField(string: "")
    let saveButton = NSButton(title: "Save", target: nil, action: nil)
    let issue = NSTextField(wrappingLabelWithString: "")
    private var savedName: String?

    init(name: String) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 190),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Name Snippet"
        window.isReleasedWhenClosed = false
        super.init(window: window)

        nameField.stringValue = name
        nameField.placeholderString = "Snippet name"
        nameField.setAccessibilityLabel("Snippet name")
        nameField.delegate = self

        let explanation = NSTextField(
            wrappingLabelWithString:
                "Saving a name pins this item. Leave blank to restore the original title.")
        explanation.font = .systemFont(ofSize: 12)
        explanation.textColor = .secondaryLabelColor
        issue.font = .systemFont(ofSize: 12)
        issue.textColor = .systemRed
        issue.isHidden = true

        saveButton.target = self
        saveButton.action = #selector(save(_:))
        saveButton.keyEquivalent = "\r"
        saveButton.bezelStyle = .rounded
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel(_:)))
        cancel.keyEquivalent = "\u{1b}"
        cancel.bezelStyle = .rounded
        let buttons = NSStackView(views: [NSView(), cancel, saveButton])
        buttons.spacing = 8

        let stack = NSStackView(views: [explanation, nameField, issue, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = window.contentView!
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20),
            nameField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            explanation.widthAnchor.constraint(equalTo: stack.widthAnchor),
            issue.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func present(on parent: NSWindow, completion: @escaping (String?) -> Void) {
        guard let window else { return }
        window.appearance = parent.appearance
        window.level = parent.level
        parent.beginSheet(window) { [self] response in
            window.orderOut(nil)
            completion(response == .OK ? savedName : nil)
        }
        window.makeFirstResponder(nameField)
        nameField.selectText(nil)
    }

    @objc func save(_ sender: Any?) {
        guard validateName(), let window, let parent = window.sheetParent else { return }
        savedName = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        parent.endSheet(window, returnCode: .OK)
    }

    @objc func cancel(_ sender: Any?) {
        guard let window, let parent = window.sheetParent else { return }
        parent.endSheet(window, returnCode: .cancel)
    }

    func controlTextDidChange(_ notification: Notification) { _ = validateName() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool
    {
        if selector == #selector(NSResponder.insertNewline(_:)) {
            save(nil)
            return true
        }
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            cancel(nil)
            return true
        }
        return false
    }

    private func validateName() -> Bool {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let containsControl = name.unicodeScalars.contains {
            CharacterSet.controlCharacters.contains($0)
        }
        let message =
            name.unicodeScalars.count > 160
            ? "Use 160 characters or fewer."
            : containsControl ? "Use a single line without control characters." : ""
        issue.stringValue = message
        issue.isHidden = message.isEmpty
        saveButton.isEnabled = message.isEmpty
        return message.isEmpty
    }
}
