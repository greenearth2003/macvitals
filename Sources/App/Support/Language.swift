import SwiftUI

/// Language of the app. The English text is the key; Resources/vi.lproj holds the translation.
/// Not left to macOS, so that it can change while the app is open.
enum Language: String, CaseIterable {
    case system, en, vi
    static let key = "language"
    static var saved: Language { UserDefaults.standard.string(forKey: key).flatMap(Language.init) ?? .system }

    private static var current = saved.resolved
    private static var words = current.load()

    static var isVietnamese: Bool { current == .vi }
    /// The one the button in the header switches to. Its texts are in that language, for whoever cannot read the current one.
    static var other: Language { isVietnamese ? .en : .vi }
    var badge: String { self == .vi ? "VI" : "EN" }
    var invitation: String { self == .vi ? "Chuyển sang tiếng Việt" : "Switch to English" }

    /// For dates and calendars.
    static var locale: Locale {
        if isVietnamese { return Locale(identifier: "vi_VN") }
        return Locale.current.language.languageCode == .english ? .current : Locale(identifier: "en")
    }
    fileprivate static func word(_ key: String) -> String { words[key] ?? key }

    /// English or Vietnamese, whichever comes first in the languages set in macOS.
    private var resolved: Language {
        guard self == .system else { return self }
        let wanted = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? []
        return Bundle.preferredLocalizations(from: ["en", "vi"], forPreferences: wanted).first == "vi" ? .vi : .en
    }
    private func load() -> [String: String] {
        guard self == .vi, let file = Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: "vi") else { return [:] }
        return NSDictionary(contentsOf: file) as? [String: String] ?? [:]
    }

    /// Switches the app over. The words come first, because saving the choice redraws every window.
    func apply() {
        Self.current = resolved
        Self.words = Self.current.load()
        // The menus that macOS supplies follow at the next launch.
        if self == .system { UserDefaults.standard.removeObject(forKey: "AppleLanguages") } else { UserDefaults.standard.set([rawValue], forKey: "AppleLanguages") }
        UserDefaults.standard.set(rawValue, forKey: Self.key)
        LanguageChange.shared.objectWillChange.send()
    }
}

/// Redraws the menus after a switch. `@AppStorage`, which the windows use, does not do that in `Commands`.
final class LanguageChange: ObservableObject {
    static let shared = LanguageChange()
}

/// Translates a text of the user interface. With values, `key` is a format string.
func tr(_ key: String, _ values: CVarArg...) -> String {
    values.isEmpty ? Language.word(key) : String(format: Language.word(key), locale: Language.isVietnamese ? Language.locale : nil, arguments: values)
}

/// Formats numbers the way the language writes them: 36.2 in English, 36,2 in Vietnamese.
func fmt(_ format: String, _ values: CVarArg...) -> String {
    String(format: format, locale: Language.isVietnamese ? Language.locale : nil, arguments: values)
}

/// Unit for showing temperatures. Everything is measured, compared and stored in °C.
enum TemperatureUnit: String, CaseIterable {
    case celsius, fahrenheit
    static let key = "temperatureUnit"
    private(set) static var current = UserDefaults.standard.string(forKey: key).flatMap(TemperatureUnit.init) ?? .celsius

    var symbol: String { self == .celsius ? "°C" : "°F" }
    func from(celsius t: Double) -> Double { self == .celsius ? t : t * 1.8 + 32 }
    func toCelsius(_ t: Double) -> Double { self == .celsius ? t : (t - 32) / 1.8 }

    func apply() {
        Self.current = self
        UserDefaults.standard.set(rawValue, forKey: Self.key)
    }
}

private struct FollowsPreferences: ViewModifier {
    @AppStorage(Language.key) private var language = Language.system
    @AppStorage(TemperatureUnit.key) private var unit = TemperatureUnit.celsius
    @AppStorage(TextSize.key) private var textSize = TextSize.normal
    func body(content: Content) -> some View {
        content.id("\(language) \(unit) \(textSize)").environment(\.locale, Language.locale).font(textSize == .normal ? nil : .text(13)).controlSize(textSize == .largest ? .large : .regular)
    }
}
extension View {
    /// Goes on the root view of every window: rebuilds it when the language, the temperature unit or the text size changes.
    func followsPreferences() -> some View { modifier(FollowsPreferences()) }
}
