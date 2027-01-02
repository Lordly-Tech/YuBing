import Foundation

nonisolated enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case english
    case simplifiedChinese

    static let storageKey = "yubing.localization.language"

    var id: String { rawValue }

    var locale: Locale {
        switch self {
        case .system:
            .autoupdatingCurrent
        case .english:
            Locale(identifier: "en")
        case .simplifiedChinese:
            Locale(identifier: "zh-Hans")
        }
    }

    var title: String {
        switch self {
        case .system:
            L10n.string("ui.settings.language.option.system")
        case .english:
            L10n.string("ui.settings.language.option.english")
        case .simplifiedChinese:
            L10n.string("ui.settings.language.option.simplified_chinese")
        }
    }

    static var selected: AppLanguage {
        guard let rawValue = UserDefaults.standard.string(forKey: storageKey) else {
            return .system
        }
        return AppLanguage(rawValue: rawValue) ?? .system
    }

    /// Copies the value from the old `melox.localization.language` key if the
    /// new key has not been written yet. Call once before any `@AppStorage`
    /// binding or `AppSettings` init reads the key.
    static func migrateIfNeeded() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: storageKey) == nil,
              let legacy = defaults.object(forKey: "melox.localization.language")
        else { return }
        defaults.set(legacy, forKey: storageKey)
        defaults.removeObject(forKey: "melox.localization.language")
    }
}
