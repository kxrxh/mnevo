import AppKit

@main enum MnevoMain {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let preview = CommandLine.arguments.contains("--preview")
        let suite =
            ProcessInfo.processInfo.environment["MNEVO_SETTINGS_SUITE"]
            ?? (preview ? "dev.kxrxh.mnevo.preview" : nil)
        let defaults = suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        let delegate = AppDelegate(
            clipboard: preview ? .withUniqueName() : .general,
            settingsStore: SettingsStore(defaults: defaults))
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
