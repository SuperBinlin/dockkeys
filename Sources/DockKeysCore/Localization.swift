import Foundation

public enum InterfaceLanguage: String, CaseIterable, Sendable {
    case system
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    public func resolve(preferredLanguages: [String]) -> SupportedLanguage {
        switch self {
        case .simplifiedChinese: return .simplifiedChinese
        case .english: return .english
        case .system:
            for identifier in preferredLanguages {
                let tag = identifier.lowercased().replacingOccurrences(of: "_", with: "-")
                if tag == "zh" || tag.hasPrefix("zh-") { return .simplifiedChinese }
                if tag == "en" || tag.hasPrefix("en-") { return .english }
            }
            return .english
        }
    }
}

public enum SupportedLanguage: String, CaseIterable, Sendable {
    case simplifiedChinese = "zh-Hans"
    case english = "en"
}

/// UI state is changed on the application main thread. Tests use explicit-language lookup.
public enum L10n {
    public static let preferenceKey = "interface.language"
    public private(set) static var preference = InterfaceLanguage(rawValue: UserDefaults.standard.string(forKey: preferenceKey) ?? "") ?? .system
    public private(set) static var language = preference.resolve(preferredLanguages: systemLanguages)

    private static var systemLanguages: [String] {
        // Honor a macOS per-app override, then the current system language order.
        if let identifier = Bundle.main.bundleIdentifier,
           let languages = UserDefaults.standard.persistentDomain(forName: identifier)?["AppleLanguages"] as? [String] {
            return languages
        }
        return UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String] ?? Locale.preferredLanguages
    }
    public static func setPreference(_ preference: InterfaceLanguage) {
        self.preference = preference
        UserDefaults.standard.set(preference.rawValue, forKey: preferenceKey)
        if preference == .system { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        else { UserDefaults.standard.set([preference.rawValue], forKey: "AppleLanguages") }
        language = preference.resolve(preferredLanguages: systemLanguages)
    }
    public static func refreshSystemLanguage() {
        guard preference == .system else { return }
        language = preference.resolve(preferredLanguages: systemLanguages)
    }
    public static let resourceBundle: Bundle = {
        // Standalone app bundles must use their embedded copy, never the development build path.
        if let url = Bundle.main.resourceURL?.appendingPathComponent("DockKeys_DockKeysCore.bundle"),
           let bundle = Bundle(url: url) { return bundle }
        return Bundle.module
    }()
    public static func tr(_ key: String, _ arguments: CVarArg...) -> String {
        text(key, language: language, arguments: arguments)
    }
    public static func text(_ key: String, language: SupportedLanguage, arguments: [CVarArg] = []) -> String {
        guard let path = resourceBundle.path(forResource: language.rawValue, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return key }
        let format = bundle.localizedString(forKey: key, value: key, table: "Localizable")
        guard !arguments.isEmpty else { return format }
        return String(format: format, locale: Locale(identifier: language.rawValue), arguments: arguments)
    }
}
