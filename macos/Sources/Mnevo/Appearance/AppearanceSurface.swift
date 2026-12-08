import AppKit

// MARK: - Color conversion and contrast

extension NSColor {
    static func mnevoHex(_ value: String) -> NSColor {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = text.hasPrefix("#") ? String(text.dropFirst()) : text
        let rgb = digits.count == 6 ? UInt32(digits, radix: 16) ?? 0x292929 : 0x292929
        return NSColor(
            srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    var mnevoHexString: String {
        guard let rgb = usingColorSpace(.sRGB) else { return "#292929" }
        return String(
            format: "#%02X%02X%02X", Int((rgb.redComponent * 255).rounded()),
            Int((rgb.greenComponent * 255).rounded()), Int((rgb.blueComponent * 255).rounded()))
    }

    var mnevoContrastingText: NSColor {
        guard let rgb = usingColorSpace(.sRGB) else { return .white }
        func linear(_ value: CGFloat) -> Double {
            let component = Double(value)
            return component <= 0.04045
                ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        let luminance =
            0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722
            * linear(rgb.blueComponent)
        return 1.05 / (luminance + 0.05) >= (luminance + 0.05) / 0.05 ? .white : .black
    }
}

// MARK: - Settings resolution

extension AppSettings {
    var nsAppearance: NSAppearance? {
        switch theme {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    var accentColor: NSColor { .mnevoHex(accentHex) }

    var bodyColor: NSColor {
        customSolidInk(
            self,
            reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
            ?? .labelColor
    }

    var secondaryTextColor: NSColor {
        customSolidInk(
            self,
            reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
            ?? .secondaryLabelColor
    }
}

func customSolidInk(_ settings: AppSettings, reduceTransparency: Bool) -> NSColor? {
    guard settings.useCustomBackground,
        resolvedSurface(settings.surface, reduceTransparency: reduceTransparency) == .solid
    else { return nil }
    return NSColor.mnevoHex(settings.backgroundHex).mnevoContrastingText
}

func resolvedSurface(_ requested: SurfaceStyle, reduceTransparency: Bool) -> SurfaceStyle {
    if reduceTransparency { return .solid }
    if requested == .liquidGlass {
        if #available(macOS 26.0, *) { return .liquidGlass }
        return .frosted
    }
    return requested
}

// MARK: - Native surface rendering

final class AppearanceSurface: NSView {
    let content = NSView()
    private let backdrop = NSView()
    private let tint = NSView()

    private var effect: NSView?
    private var activeStyle: SurfaceStyle?
    private var settings = AppSettings()
    private var accessibilityObserver: NSObjectProtocol?

    // MARK: - View lifecycle

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        for view in [backdrop, content] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        backdrop.wantsLayer = true
        tint.wantsLayer = true
        tint.frame = backdrop.bounds
        tint.autoresizingMask = [.width, .height]
        backdrop.addSubview(tint)
        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.apply(self.settings)
        }
        apply(settings)
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        if let accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if activeStyle != nil { apply(settings) }
    }

    // MARK: - Applying settings

    func apply(_ settings: AppSettings) {
        self.settings = settings
        let desiredAppearance = settings.nsAppearance
        if appearance?.name != desiredAppearance?.name { appearance = desiredAppearance }

        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let style = resolvedSurface(settings.surface, reduceTransparency: reduceTransparency)
        let radius = settings.cornerRadius.isFinite ? min(24, max(0, settings.cornerRadius)) : 12
        let opacity = settings.opacity.isFinite ? min(1, max(0.65, settings.opacity)) : 1
        layer?.cornerRadius = radius
        backdrop.alphaValue = reduceTransparency ? 1 : opacity

        if activeStyle != style {
            effect?.removeFromSuperview()
            effect = nil
            switch style {
            case .solid: break
            case .frosted:
                let frostedView = NSVisualEffectView(frame: bounds)
                frostedView.material = .popover
                frostedView.blendingMode = .behindWindow
                frostedView.state = .active
                effect = frostedView
            case .liquidGlass:
                if #available(macOS 26.0, *) {
                    let glassView = NSGlassEffectView(frame: bounds)
                    glassView.style = .regular
                    glassView.contentView = NSView(frame: bounds)
                    effect = glassView
                }
            }
            if let effect {
                effect.frame = backdrop.bounds
                effect.autoresizingMask = [.width, .height]
                backdrop.addSubview(effect, positioned: .below, relativeTo: tint)
            }
            activeStyle = style
        }

        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let color: NSColor =
            settings.useCustomBackground
            ? .mnevoHex(settings.backgroundHex)
            : isDark ? .mnevoHex("#292929") : .windowBackgroundColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            backdrop.layer?.backgroundColor =
                style == .solid ? color.cgColor : NSColor.clear.cgColor
            tint.layer?.backgroundColor = color.withAlphaComponent(0.18).cgColor
        }

        tint.isHidden = style != .frosted || !settings.useCustomBackground
        if #available(macOS 26.0, *), let glass = effect as? NSGlassEffectView {
            glass.cornerRadius = radius
            glass.tintColor = settings.useCustomBackground ? color : nil
        }
    }
}
