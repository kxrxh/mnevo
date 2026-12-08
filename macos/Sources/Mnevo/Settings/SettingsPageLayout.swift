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
    func label(_ title: String, secondary: Bool = false) -> NSTextField {
        let view = NSTextField(wrappingLabelWithString: title)
        view.font = .systemFont(ofSize: secondary ? 12 : 13)
        view.textColor = secondary ? .secondaryLabelColor : .labelColor
        return view
    }

    func heading(_ title: String) -> NSTextField {
        let view = label(title)
        view.font = .systemFont(ofSize: 13, weight: .semibold)
        return view
    }

    func row(_ title: String, _ control: NSView) -> NSView {
        let name = label(title)
        name.alignment = .right
        name.widthAnchor.constraint(equalToConstant: 132).isActive = true
        let stack = NSStackView(views: [name, control])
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

    func page(_ content: [NSView], key: String, spacing: CGFloat = 15) -> NSViewController {
        let controller = NSViewController()
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: 600))
        controller.view = root
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let document = SettingsDocumentView()
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        let stack = NSStackView(views: content)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        let reset = NSButton(
            title: "Reset All Settings…", target: self, action: #selector(resetDefaults))
        reset.bezelStyle = .rounded
        reset.identifier = NSUserInterfaceItemIdentifier("resetAllSettings")
        reset.toolTip = "Restore all Mnevo preferences. Saved history and Launch at login are kept."
        reset.setContentHuggingPriority(.required, for: .horizontal)
        resetButtons.append(reset)
        let error = label("", secondary: true)
        error.textColor = .systemRed
        error.maximumNumberOfLines = 2
        error.setContentHuggingPriority(.defaultLow, for: .horizontal)
        error.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        error.isHidden = true
        error.identifier = NSUserInterfaceItemIdentifier("settingsError")
        errorLabels[key] = error
        for view in [scroll, reset, error] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        let preferredDocumentHeight = document.heightAnchor.constraint(
            equalTo: scroll.contentView.heightAnchor)
        preferredDocumentHeight.priority = .defaultLow
        NSLayoutConstraint.activate([
            preferredDocumentHeight,
            document.heightAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.heightAnchor),
            scroll.topAnchor.constraint(equalTo: root.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: reset.topAnchor, constant: -18),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor, constant: 24),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 26),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -26),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: document.bottomAnchor, constant: -24),
            reset.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 26),
            reset.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18),
            error.leadingAnchor.constraint(equalTo: reset.trailingAnchor, constant: 16),
            error.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -26),
            error.centerYAnchor.constraint(equalTo: reset.centerYAnchor),
        ])
        for item in content {
            item.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return controller
    }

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
