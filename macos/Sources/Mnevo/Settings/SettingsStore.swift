import Foundation

final class SettingsStore {
    static let storageKey = "mnevo.settings.v1"
    private let defaults: UserDefaults
    private(set) var value: AppSettings

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var loaded =
            defaults.data(forKey: Self.storageKey).flatMap {
                try? JSONDecoder().decode(AppSettings.self, from: $0)
            }?.normalized() ?? AppSettings()

        if loaded.validationError() != nil {
            loaded.openShortcut = AppSettings().openShortcut
            loaded.deleteShortcut = AppSettings().deleteShortcut
        }
        value = loaded
    }

    func firstLaunch(of version: UpdateVersion) -> Bool {
        let key = "mnevo.lastLaunchVersion"
        let build = "\(version.number)-\(version.build)"
        guard defaults.string(forKey: key) != build else { return false }
        defaults.set(build, forKey: key)
        return true
    }

    func save(_ value: AppSettings) {
        let normalized = value.normalized()
        guard normalized.validationError() == nil, let data = try? JSONEncoder().encode(normalized)
        else { return }

        defaults.set(data, forKey: Self.storageKey)
        self.value = normalized
    }
}
