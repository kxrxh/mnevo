import AppKit

private final class SettingsDocumentView: NSView {
    override var isFlipped: Bool { true }
}

final class SettingsTabViewController: NSTabViewController {
    var onSelection: ((NSTabViewItem?) -> Void)?

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        onSelection?(tabViewItem)
    }
}

extension SettingsWindowController {
    // MARK: - Text and section layout

    func label(_ title: String, secondary: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: title)
        field.font = .systemFont(ofSize: secondary ? 12 : 13)
        field.textColor = secondary ? .secondaryLabelColor : .labelColor
        return field
    }

    func heading(_ title: String) -> NSTextField {
        let field = label(title)
        field.font = .systemFont(ofSize: 13, weight: .semibold)
        return field
    }

    func row(_ title: String, _ control: NSView) -> NSView {
        let titleLabel = label(title)
        titleLabel.alignment = .right
        titleLabel.widthAnchor.constraint(equalToConstant: 132).isActive = true
        let stack = NSStackView(views: [titleLabel, control])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 16
        control.widthAnchor.constraint(equalToConstant: 330).isActive = true
        return stack
    }

    func separator() -> NSView {
        let view = NSBox()
        view.boxType = .separator
        return view
    }

    func group(_ content: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let stack = NSStackView(views: content)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        for view in content {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }

    // MARK: - Scrollable page and shared footer

    func page(_ content: [NSView], key: String, spacing: CGFloat = 15) -> NSViewController {
        let controller = NSViewController()
        let rootView = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: 600))
        controller.view = rootView

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        let documentView = SettingsDocumentView()
        documentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = documentView

        let contentStack = NSStackView(views: content)
        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = spacing
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(contentStack)

        let resetButton = NSButton(
            title: "Reset All Settings…", target: self, action: #selector(resetDefaults))
        resetButton.bezelStyle = .rounded
        resetButton.identifier = NSUserInterfaceItemIdentifier("resetAllSettings")
        resetButton.toolTip =
            "Restore all Mnevo preferences. Saved history and Launch at login are kept."
        resetButton.setContentHuggingPriority(.required, for: .horizontal)
        resetButtons.append(resetButton)

        let errorLabel = label("", secondary: true)
        errorLabel.textColor = .systemRed
        errorLabel.maximumNumberOfLines = 2
        errorLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        errorLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        errorLabel.isHidden = true
        errorLabel.identifier = NSUserInterfaceItemIdentifier("settingsError")
        errorLabels[key] = errorLabel

        for view in [scrollView, resetButton, errorLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            rootView.addSubview(view)
        }

        let preferredDocumentHeight = documentView.heightAnchor.constraint(
            equalTo: scrollView.contentView.heightAnchor)
        preferredDocumentHeight.priority = .defaultLow
        NSLayoutConstraint.activate([
            preferredDocumentHeight,
            documentView.heightAnchor.constraint(
                greaterThanOrEqualTo: scrollView.contentView.heightAnchor),
            scrollView.topAnchor.constraint(equalTo: rootView.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: resetButton.topAnchor, constant: -18),
            documentView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            documentView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            documentView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
            contentStack.topAnchor.constraint(equalTo: documentView.topAnchor, constant: 24),
            contentStack.leadingAnchor.constraint(
                equalTo: documentView.leadingAnchor, constant: 26),
            contentStack.trailingAnchor.constraint(
                equalTo: documentView.trailingAnchor, constant: -26),
            contentStack.bottomAnchor.constraint(
                lessThanOrEqualTo: documentView.bottomAnchor, constant: -24),
            resetButton.leadingAnchor.constraint(equalTo: rootView.leadingAnchor, constant: 26),
            resetButton.bottomAnchor.constraint(equalTo: rootView.bottomAnchor, constant: -18),
            errorLabel.leadingAnchor.constraint(equalTo: resetButton.trailingAnchor, constant: 16),
            errorLabel.trailingAnchor.constraint(equalTo: rootView.trailingAnchor, constant: -26),
            errorLabel.centerYAnchor.constraint(equalTo: resetButton.centerYAnchor),
        ])
        for item in content {
            item.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
        }
        return controller
    }

    // MARK: - Settings controls

    func checkbox(_ title: String, key: String) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: self, action: #selector(toggle(_:)))
        button.identifier = NSUserInterfaceItemIdentifier(key)
        button.setAccessibilityLabel(title)
        checkboxes[key] = button
        return button
    }

    func slider(_ key: String, minimum: Double, maximum: Double, step: Double, title: String)
        -> NSView
    {
        let slider = NSSlider(
            value: minimum, minValue: minimum, maxValue: maximum, target: self,
            action: #selector(slide(_:)))
        slider.identifier = NSUserInterfaceItemIdentifier(key)
        slider.setAccessibilityLabel(title)
        slider.isContinuous = false
        slider.numberOfTickMarks = Int(((maximum - minimum) / step).rounded()) + 1
        slider.allowsTickMarkValuesOnly = true
        sliders[key] = slider
        let value = label("", secondary: true)
        value.alignment = .right
        value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        value.widthAnchor.constraint(equalToConstant: 64).isActive = true
        sliderLabels[key] = value
        let group = NSStackView(views: [slider, value])
        group.spacing = 12
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return row(title + ":", group)
    }
}
