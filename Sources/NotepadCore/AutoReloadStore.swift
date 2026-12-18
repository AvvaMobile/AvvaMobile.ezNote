import Foundation

/// "Reload files changed by other apps" ayarı; hiç seçilmediyse açık.
public struct AutoReloadStore {
    private let defaults: UserDefaults
    private let key = "autoReload"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    public func save(_ value: Bool) {
        defaults.set(value, forKey: key)
    }
}
