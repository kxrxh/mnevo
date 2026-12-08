import AppKit

extension SettingsWindowController {
    // MARK: - Page construction

    func appearancePage() -> NSViewController {
        themePopup.addItems(withTitles: ["System", "Light", "Dark"])
        themePopup.identifier = NSUserInterfaceItemIdentifier("theme")
        themePopup.target = self
        themePopup.action = #selector(pickTheme(_:))

        surfacePopup.addItems(withTitles: ["Solid", "Frosted", "Liquid Glass"])
        surfacePopup.identifier = NSUserInterfaceItemIdentifier("surface")
        surfacePopup.target = self
        surfacePopup.action = #selector(pickSurface(_:))
        surfacePopup.toolTip =
            "Liquid Glass uses macOS 26 or later; earlier versions use Frosted. Reduce Transparency uses Solid."

        let customBackgroundCheckbox = checkbox("Custom color", key: "useCustomBackground")
        customBackgroundCheckbox.toolTip =
            "Use a custom background for Solid or a tint for Frosted and Liquid Glass."
        let backgroundColorWell = NSColorWell()
        backgroundColorWell.identifier = NSUserInterfaceItemIdentifier("backgroundHex")
        backgroundColorWell.target = self
        backgroundColorWell.action = #selector(pickColor(_:))
        backgroundColorWell.setAccessibilityLabel("Background color")
        backgroundColorWell.widthAnchor.constraint(equalToConstant: 48).isActive = true

        colorWells["backgroundHex"] = backgroundColorWell
        let backgroundGroup = NSStackView(views: [
            customBackgroundCheckbox, NSView(), backgroundColorWell,
        ])
        backgroundGroup.spacing = 8

        let accentColorWell = NSColorWell()
        accentColorWell.identifier = NSUserInterfaceItemIdentifier("accentHex")
        accentColorWell.target = self
        accentColorWell.action = #selector(pickColor(_:))
        accentColorWell.setAccessibilityLabel("Selection color")
        colorWells["accentHex"] = accentColorWell
        let accentGroup = NSStackView(views: [accentColorWell, NSView()])
        accentColorWell.widthAnchor.constraint(equalToConstant: 48).isActive = true

        surfaceNote.identifier = NSUserInterfaceItemIdentifier("surfaceNote")
        surfaceNote.font = .systemFont(ofSize: 12)
        surfaceNote.textColor = .secondaryLabelColor
        surfaceNote.isHidden = true

        return page(
            [
                group([heading("Preview"), appearancePreview]),
                separator(),
                group([
                    heading("Theme and surface"),
                    row("Theme:", themePopup),
                    row("Surface:", surfacePopup),
                    surfaceNote,
                ]),
                separator(),
                group([
                    heading("Colors"),
                    row("Background:", backgroundGroup),
                    row("Selection:", accentGroup),
                    slider("opacity", minimum: 0.65, maximum: 1, step: 0.05, title: "Opacity"),
                ]),
                separator(),
                group([
                    heading("Layout"),
                    slider(
                        "cornerRadius", minimum: 0, maximum: 24, step: 1, title: "Corner radius"),
                    slider(
                        "popupWidth", minimum: 420, maximum: 720, step: 20, title: "Popup width"),
                    slider("fontSize", minimum: 12, maximum: 18, step: 1, title: "Text size"),
                    checkbox("Show image thumbnails", key: "showThumbnails"),
                ]),
            ], key: "appearance", spacing: 12)
    }

    // MARK: - Live preview

    func refreshAppearancePreview() {
        appearancePreview.apply(settings)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            surfaceNote.stringValue = "Reduce Transparency is on. Using a solid surface."
        } else if settings.surface == .liquidGlass {
            if #available(macOS 26, *) {
                surfaceNote.stringValue = ""
            } else {
                surfaceNote.stringValue = "Liquid Glass uses Frosted on this macOS version."
            }
        } else {
            surfaceNote.stringValue = ""
        }
        surfaceNote.isHidden = surfaceNote.stringValue.isEmpty
    }

    // MARK: - Actions and control refresh

    @objc func pickTheme(_ sender: NSPopUpButton) {
        var candidate = settings
        candidate.theme = AppTheme.allCases[sender.indexOfSelectedItem]
        apply(candidate)
    }

    @objc func pickSurface(_ sender: NSPopUpButton) {
        var candidate = settings
        candidate.surface = SurfaceStyle.allCases[sender.indexOfSelectedItem]
        apply(candidate)
    }

    @objc func pickColor(_ sender: NSColorWell) {
        guard let rgb = sender.color.usingColorSpace(.deviceRGB) else { return }
        let hex = String(
            format: "#%02X%02X%02X",
            Int((min(1, max(0, rgb.redComponent)) * 255).rounded()),
            Int((min(1, max(0, rgb.greenComponent)) * 255).rounded()),
            Int((min(1, max(0, rgb.blueComponent)) * 255).rounded())
        )

        var candidate = settings
        if sender.identifier?.rawValue == "backgroundHex" {
            candidate.backgroundHex = hex
        } else {
            candidate.accentHex = hex
        }
        apply(candidate)
    }

    func refreshAppearanceControls() {
        themePopup.selectItem(at: AppTheme.allCases.firstIndex(of: settings.theme) ?? 0)
        surfacePopup.selectItem(at: SurfaceStyle.allCases.firstIndex(of: settings.surface) ?? 0)

        let values = [
            ("opacity", settings.opacity),
            ("cornerRadius", settings.cornerRadius),
            ("popupWidth", settings.popupWidth),
            ("fontSize", settings.fontSize),
        ]
        for (key, value) in values {
            sliders[key]?.doubleValue = value
        }
        sliderLabels["opacity"]?.stringValue = "\(Int((settings.opacity * 100).rounded()))%"
        sliderLabels["cornerRadius"]?.stringValue = "\(Int(settings.cornerRadius)) pt"
        sliderLabels["popupWidth"]?.stringValue = "\(Int(settings.popupWidth)) pt"
        sliderLabels["fontSize"]?.stringValue = "\(Int(settings.fontSize)) pt"
        colorWells["backgroundHex"]?.isEnabled = settings.useCustomBackground
        colorWells["backgroundHex"]?.color = settingsColor(settings.backgroundHex)
        colorWells["accentHex"]?.color = settingsColor(settings.accentHex)

        switch settings.theme {
        case .system: window?.appearance = nil
        case .light: window?.appearance = NSAppearance(named: .aqua)
        case .dark: window?.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

private func settingsColor(_ hex: String) -> NSColor {
    let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
    return NSColor(
        srgbRed: CGFloat((value >> 16) & 255) / 255,
        green: CGFloat((value >> 8) & 255) / 255,
        blue: CGFloat(value & 255) / 255,
        alpha: 1
    )
}
