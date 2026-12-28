import AppKit

enum AppTheme: String, Codable, CaseIterable { case system, light, dark }

enum SurfaceStyle: String, Codable, CaseIterable { case solid, frosted, liquidGlass }

struct HistoryLimits: Equatable {
    var items = 0
    var megabytes = 0
    var days = 0

    var bytes: Int64 { Int64(megabytes) * 1_000_000 }
    var isValid: Bool { [items, megabytes, days].allSatisfy { (0...1_000_000).contains($0) } }
}

struct AppSettings: Codable, Equatable {
    // MARK: - Defaults

    var showMenuBarIcon = true
    var openHistoryOnLaunch = true
    var pasteOnSelect = false
    var historyLimits = HistoryLimits()

    var openShortcut: KeyboardShortcut? = KeyboardShortcut(
        keyCode: 9, modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue)
    var deleteShortcut: KeyboardShortcut? = KeyboardShortcut(keyCode: 51, modifiers: 0)

    var theme: AppTheme = .dark
    var surface: SurfaceStyle = .solid
    var useCustomBackground = false
    var backgroundHex = "#292929"
    var accentHex = "#1A66D1"
    var opacity: Double = 1
    var cornerRadius: Double = 12
    var popupWidth: Double = 520
    var fontSize: Double = 14
    var showThumbnails = true

    var hoverPreview = true
    var hoverDelay: Double = 2

    init() {}

    // MARK: - Persistence

    private enum CodingKeys: String, CodingKey {
        case showMenuBarIcon, openHistoryOnLaunch, pasteOnSelect, historyLimit, historyMegabytes,
            historyDays, openShortcut,
            deleteShortcut, theme, surface, useCustomBackground, backgroundHex, accentHex, opacity,
            cornerRadius, popupWidth, fontSize, showThumbnails, hoverPreview, hoverDelay
    }

    // Missing fields keep defaults; explicit null disables a shortcut.
    init(from decoder: Decoder) throws {
        self.init()
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        func field<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? fields.decode(T.self, forKey: key)) ?? fallback
        }
        func shortcut(_ key: CodingKeys, _ fallback: KeyboardShortcut?) -> KeyboardShortcut? {
            guard fields.contains(key) else { return fallback }
            if (try? fields.decodeNil(forKey: key)) == true { return nil }
            return (try? fields.decode(KeyboardShortcut.self, forKey: key)) ?? fallback
        }

        showMenuBarIcon = field(.showMenuBarIcon, showMenuBarIcon)
        openHistoryOnLaunch = field(.openHistoryOnLaunch, openHistoryOnLaunch)
        pasteOnSelect = field(.pasteOnSelect, pasteOnSelect)
        historyLimits.items = field(.historyLimit, 0)
        historyLimits.megabytes = field(.historyMegabytes, 0)
        historyLimits.days = field(.historyDays, 0)
        openShortcut = shortcut(.openShortcut, openShortcut)
        deleteShortcut = shortcut(.deleteShortcut, deleteShortcut)
        theme = field(.theme, theme)
        surface = field(.surface, surface)
        useCustomBackground = field(.useCustomBackground, useCustomBackground)
        backgroundHex = field(.backgroundHex, backgroundHex)
        accentHex = field(.accentHex, accentHex)
        opacity = field(.opacity, opacity)
        cornerRadius = field(.cornerRadius, cornerRadius)
        popupWidth = field(.popupWidth, popupWidth)
        fontSize = field(.fontSize, fontSize)
        showThumbnails = field(.showThumbnails, showThumbnails)
        hoverPreview = field(.hoverPreview, hoverPreview)
        hoverDelay = field(.hoverDelay, hoverDelay)
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(showMenuBarIcon, forKey: .showMenuBarIcon)
        try fields.encode(openHistoryOnLaunch, forKey: .openHistoryOnLaunch)
        try fields.encode(pasteOnSelect, forKey: .pasteOnSelect)
        try fields.encode(historyLimits.items, forKey: .historyLimit)
        try fields.encode(historyLimits.megabytes, forKey: .historyMegabytes)
        try fields.encode(historyLimits.days, forKey: .historyDays)
        try fields.encode(openShortcut, forKey: .openShortcut)
        try fields.encode(deleteShortcut, forKey: .deleteShortcut)
        try fields.encode(theme, forKey: .theme)
        try fields.encode(surface, forKey: .surface)
        try fields.encode(useCustomBackground, forKey: .useCustomBackground)
        try fields.encode(backgroundHex, forKey: .backgroundHex)
        try fields.encode(accentHex, forKey: .accentHex)
        try fields.encode(opacity, forKey: .opacity)
        try fields.encode(cornerRadius, forKey: .cornerRadius)
        try fields.encode(popupWidth, forKey: .popupWidth)
        try fields.encode(fontSize, forKey: .fontSize)
        try fields.encode(showThumbnails, forKey: .showThumbnails)
        try fields.encode(hoverPreview, forKey: .hoverPreview)
        try fields.encode(hoverDelay, forKey: .hoverDelay)
    }

    // MARK: - Normalization and validation

    func normalized() -> AppSettings {
        var result = self
        func clamped(_ value: Double, _ range: ClosedRange<Double>, fallback: Double) -> Double {
            value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : fallback
        }
        func color(_ hex: String, fallback: String) -> String {
            let value = hex.uppercased()
            return value.range(of: "^#[0-9A-F]{6}$", options: .regularExpression) != nil
                ? value : fallback
        }

        result.openShortcut = openShortcut?.normalized
        result.deleteShortcut = deleteShortcut?.normalized
        result.historyLimits.items = min(1_000_000, max(0, historyLimits.items))
        result.historyLimits.megabytes = min(1_000_000, max(0, historyLimits.megabytes))
        result.historyLimits.days = min(1_000_000, max(0, historyLimits.days))
        result.opacity = clamped(opacity, 0.65...1, fallback: 1)
        result.cornerRadius = clamped(cornerRadius, 0...24, fallback: 12)
        result.popupWidth = clamped(popupWidth, 420...720, fallback: 520)
        result.fontSize = clamped(fontSize, 12...18, fallback: 14)
        result.hoverDelay = clamped(hoverDelay, 1...5, fallback: 2)
        result.backgroundHex = color(backgroundHex, fallback: "#292929")
        result.accentHex = color(accentHex, fallback: "#1A66D1")
        return result
    }

    func validationError() -> String? {
        let shortcuts = [
            ("Open history", openShortcut),
            ("Delete", deleteShortcut),
        ]
        var seen: [KeyboardShortcut] = []
        let functionKeys: Set<UInt16> = [
            122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80,
            90,
        ]

        for (name, optional) in shortcuts {
            guard let shortcut = optional?.normalized else { continue }
            if shortcut.keyCode > 127 {
                return "\(name) uses an unsupported key. Record a new shortcut."
            }
            let flags = NSEvent.ModifierFlags(rawValue: shortcut.modifiers)
            if flags.contains(.command)
                && [UInt16(12), 13, 43, 18, 19, 20, 21, 23, 22, 26, 28, 25].contains(
                    shortcut.keyCode)
            {
                return "⌘Q, ⌘W, ⌘, and ⌘1–9 are reserved. Choose another shortcut."
            }
            if name != "Open history"
                && [UInt16(36), 76, 53, 48, 123, 124, 125, 126].contains(shortcut.keyCode)
            {
                return
                    "Return, Escape, Tab and arrow keys stay available for navigation. Choose another shortcut."
            }
            if name == "Open history" && flags.intersection([.command, .option, .control]).isEmpty
                && !functionKeys.contains(shortcut.keyCode)
            {
                return "Open history needs ⌘, ⌥ or ⌃ with the key, or a function key."
            }
            if seen.contains(shortcut) { return "Each action needs a different shortcut." }
            seen.append(shortcut)
        }
        return nil
    }
}
