import Foundation

/// The language of the interface (not of the speech: see `LanguageChoice`).
enum AppLanguage: String, CaseIterable {
    case system, en, es, fr
}

/// Looks up texts in the chosen language. Keys are the English texts, so anything missing shows in English.
enum L10n {
    static let supported = ["en", "es", "fr"]
    static let key = "appLanguage"

    nonisolated(unsafe) private(set) static var code = resolve(saved)
    nonisolated(unsafe) private(set) static var bundle = bundle(for: code)

    static var saved: AppLanguage {
        UserDefaults.standard.string(forKey: key).flatMap(AppLanguage.init) ?? .system
    }

    /// For dates: the system's own formats unless another language was picked.
    static var locale: Locale {
        Locale.current.language.languageCode?.identifier == code ? .current : Locale(identifier: code)
    }

    static func resolve(_ choice: AppLanguage, preferences: [String] = Locale.preferredLanguages) -> String {
        if choice != .system { return choice.rawValue }
        // English when the system uses none of the three.
        return Bundle.preferredLocalizations(from: supported, forPreferences: preferences).first ?? "en"
    }

    static func use(_ choice: AppLanguage) {
        UserDefaults.standard.set(choice.rawValue, forKey: key)
        // Also moves the menus macOS provides, from the next launch.
        if choice == .system {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([choice.rawValue], forKey: "AppleLanguages")
        }
        code = resolve(choice)
        bundle = bundle(for: code)
    }

    private static func bundle(for code: String) -> Bundle {
        Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }
}

/// The text in the app's language. `arguments` fill the %@ and %d in it.
func tr(_ key: String, _ arguments: CVarArg...) -> String {
    let text = L10n.code == "en" ? key : L10n.bundle.localizedString(forKey: key, value: key, table: nil)
    return arguments.isEmpty ? text : String(format: text, arguments: arguments)
}
