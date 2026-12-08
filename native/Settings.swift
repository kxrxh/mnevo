import AppKit
import Carbon

enum AppTheme: String, Codable, CaseIterable { case system, light, dark }
enum SurfaceStyle: String, Codable, CaseIterable { case solid, frosted, liquidGlass }

struct KeyboardShortcut: Codable, Equatable {
    static let modifierMask: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
    var keyCode: UInt16
    var modifiers: UInt

    var normalized: KeyboardShortcut {
        KeyboardShortcut(keyCode: keyCode, modifiers: NSEvent.ModifierFlags(rawValue: modifiers).intersection(Self.modifierMask).rawValue)
    }
    var carbonModifiers: UInt32 {
        let flags = NSEvent.ModifierFlags(rawValue: modifiers)
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }
    var displayName: String {
        let names: [UInt16: String] = [
            0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",
            18:"1",19:"2",20:"3",21:"4",22:"6",23:"5",24:"=",25:"9",26:"7",27:"−",28:"8",29:"0",30:"]",31:"O",32:"U",33:"[",34:"I",35:"P",
            36:"Return",37:"L",38:"J",39:"′",40:"K",41:";",42:"\\",43:",",44:"/",45:"N",46:"M",47:".",48:"Tab",49:"Space",50:"`",51:"Delete",53:"Escape",
            65:"Keypad .",67:"Keypad *",69:"Keypad +",71:"Clear",75:"Keypad /",76:"Enter",78:"Keypad −",81:"Keypad =",82:"Keypad 0",83:"Keypad 1",84:"Keypad 2",85:"Keypad 3",86:"Keypad 4",87:"Keypad 5",88:"Keypad 6",89:"Keypad 7",91:"Keypad 8",92:"Keypad 9",
            122:"F1",120:"F2",99:"F3",118:"F4",96:"F5",97:"F6",98:"F7",100:"F8",101:"F9",109:"F10",103:"F11",111:"F12",105:"F13",107:"F14",113:"F15",106:"F16",64:"F17",79:"F18",80:"F19",90:"F20",
            114:"Help",115:"Home",116:"Page Up",117:"Forward Delete",119:"End",121:"Page Down",123:"←",124:"→",125:"↓",126:"↑"
        ]
        let flags = NSEvent.ModifierFlags(rawValue: modifiers)
        let prefix = (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "") + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "")
        return prefix + (names[keyCode] ?? "Key \(keyCode)")
    }
    func matches(_ event: NSEvent) -> Bool {
        event.keyCode == keyCode && event.modifierFlags.intersection(Self.modifierMask).rawValue == normalized.modifiers
    }
}

struct AppSettings: Codable, Equatable {
    var showMenuBarIcon = true
    var openHistoryOnLaunch = true
    var historyLimit = 0
    var openShortcut: KeyboardShortcut? = KeyboardShortcut(keyCode: 9, modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue)
    var previewShortcut: KeyboardShortcut? = KeyboardShortcut(keyCode: 49, modifiers: 0)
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
    private enum CodingKeys: String, CodingKey {
        case showMenuBarIcon, openHistoryOnLaunch, historyLimit, openShortcut, previewShortcut, deleteShortcut, theme, surface, useCustomBackground, backgroundHex, accentHex, opacity, cornerRadius, popupWidth, fontSize, showThumbnails, hoverPreview, hoverDelay
    }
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
        historyLimit = field(.historyLimit, historyLimit)
        openShortcut = shortcut(.openShortcut, openShortcut)
        previewShortcut = shortcut(.previewShortcut, previewShortcut)
        deleteShortcut = shortcut(.deleteShortcut, deleteShortcut)
        theme = field(.theme, theme); surface = field(.surface, surface)
        useCustomBackground = field(.useCustomBackground, useCustomBackground)
        backgroundHex = field(.backgroundHex, backgroundHex); accentHex = field(.accentHex, accentHex)
        opacity = field(.opacity, opacity); cornerRadius = field(.cornerRadius, cornerRadius)
        popupWidth = field(.popupWidth, popupWidth); fontSize = field(.fontSize, fontSize)
        showThumbnails = field(.showThumbnails, showThumbnails); hoverPreview = field(.hoverPreview, hoverPreview)
        hoverDelay = field(.hoverDelay, hoverDelay)
    }
    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(showMenuBarIcon, forKey: .showMenuBarIcon)
        try fields.encode(openHistoryOnLaunch, forKey: .openHistoryOnLaunch)
        try fields.encode(historyLimit, forKey: .historyLimit)
        try fields.encode(openShortcut, forKey: .openShortcut)
        try fields.encode(previewShortcut, forKey: .previewShortcut)
        try fields.encode(deleteShortcut, forKey: .deleteShortcut)
        try fields.encode(theme, forKey: .theme); try fields.encode(surface, forKey: .surface)
        try fields.encode(useCustomBackground, forKey: .useCustomBackground)
        try fields.encode(backgroundHex, forKey: .backgroundHex); try fields.encode(accentHex, forKey: .accentHex)
        try fields.encode(opacity, forKey: .opacity); try fields.encode(cornerRadius, forKey: .cornerRadius)
        try fields.encode(popupWidth, forKey: .popupWidth); try fields.encode(fontSize, forKey: .fontSize)
        try fields.encode(showThumbnails, forKey: .showThumbnails); try fields.encode(hoverPreview, forKey: .hoverPreview)
        try fields.encode(hoverDelay, forKey: .hoverDelay)
    }
    func normalized() -> AppSettings {
        var result = self
        func clamped(_ value: Double, _ range: ClosedRange<Double>, fallback: Double) -> Double {
            value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : fallback
        }
        func color(_ hex: String, fallback: String) -> String {
            let value = hex.uppercased()
            return value.range(of: "^#[0-9A-F]{6}$", options: .regularExpression) != nil ? value : fallback
        }
        result.openShortcut = openShortcut?.normalized
        result.previewShortcut = previewShortcut?.normalized
        result.deleteShortcut = deleteShortcut?.normalized
        result.historyLimit = min(1_000_000, max(0, historyLimit))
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
        let shortcuts = [("Open history", openShortcut), ("Preview", previewShortcut), ("Delete", deleteShortcut)]
        var seen: [KeyboardShortcut] = []
        let functionKeys: Set<UInt16> = [122,120,99,118,96,97,98,100,101,109,103,111,105,107,113,106,64,79,80,90]
        for (name, optional) in shortcuts {
            guard let shortcut = optional?.normalized else { continue }
            if shortcut.keyCode > 127 { return "\(name) uses an unsupported key. Record a new shortcut." }
            let flags = NSEvent.ModifierFlags(rawValue: shortcut.modifiers)
            if flags.contains(.command) && [UInt16(12),13,43,18,19,20,21,23,22,26,28,25].contains(shortcut.keyCode) {
                return "⌘Q, ⌘W, ⌘, and ⌘1–9 are reserved. Choose another shortcut."
            }
            if name != "Open history" && [UInt16(36),76,53,48,123,124,125,126].contains(shortcut.keyCode) {
                return "Return, Escape, Tab and arrow keys stay available for navigation. Choose another shortcut."
            }
            if name == "Open history" && flags.intersection([.command, .option, .control]).isEmpty && !functionKeys.contains(shortcut.keyCode) {
                return "Open history needs ⌘, ⌥ or ⌃ with the key, or a function key."
            }
            if seen.contains(shortcut) { return "Each action needs a different shortcut." }
            seen.append(shortcut)
        }
        return nil
    }
}

final class SettingsStore {
    static let storageKey = "mnevo.settings.v1"
    private let defaults: UserDefaults
    private(set) var value: AppSettings
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var loaded = defaults.data(forKey: Self.storageKey).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) }?.normalized() ?? AppSettings()
        if loaded.validationError() != nil {
            loaded.openShortcut = AppSettings().openShortcut
            loaded.previewShortcut = AppSettings().previewShortcut
            loaded.deleteShortcut = AppSettings().deleteShortcut
        }
        value = loaded
    }
    func save(_ value: AppSettings) {
        let normalized = value.normalized()
        guard normalized.validationError() == nil, let data = try? JSONEncoder().encode(normalized) else { return }
        defaults.set(data, forKey: Self.storageKey)
        self.value = normalized
    }
}
