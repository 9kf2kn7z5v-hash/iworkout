import Foundation
import Observation

/// Langues de l'app. Le français est la langue des sources : ses textes servent de clés aux autres.
public enum AppLanguage: String, CaseIterable, Sendable {
    case french = "fr", english = "en", spanish = "es"

    /// Nom de la langue dans cette langue : il se lit même quand l'app est réglée dans une autre.
    public var name: String {
        switch self {
        case .french: "Français"
        case .english: "English"
        case .spanish: "Español"
        }
    }

    /// Voix de synthèse des annonces.
    public var voice: String {
        switch self {
        case .french: "fr-FR"
        case .english: "en-US"
        case .spanish: "es-ES"
        }
    }

    var region: String {
        switch self {
        case .french: "fr_FR"
        case .english: "en_US"
        case .spanish: "es_ES"
        }
    }

    /// La première langue connue parmi celles de l'appareil, sinon l'anglais.
    public static func preferred(among identifiers: [String]) -> AppLanguage {
        for identifier in identifiers {
            if let found = AppLanguage(rawValue: String(identifier.prefix { $0 != "-" && $0 != "_" }).lowercased()) { return found }
        }
        return .english
    }

    /// Langue affichée. Toute vue qui affiche un texte traduit la suit : un changement s'applique aussitôt.
    public static var current: AppLanguage { LanguageState.shared.language }

    /// Applique le réglage de l'app. Nil, ou une valeur inconnue : la langue de l'appareil.
    /// `persists` transmet aussi le choix au système, pour ses propres textes au prochain lancement
    /// (« Annuler », menu de partage). Une extension ne l'écrit pas.
    public static func apply(_ setting: String?, persists: Bool = true) {
        let chosen = setting.flatMap(AppLanguage.init(rawValue:))
        if persists { SystemLanguage.write(chosen) }
        LanguageState.shared.set(chosen ?? preferred(among: SystemLanguage.identifiers()))
    }
}

extension AppLanguage {
    /// Heure ronde : « 8 h », « 8:00 » ou « 8 AM ».
    public static func hourText(_ hour: Int) -> String {
        guard current != .french else { return "\(hour) h" }
        let cycle = Locale.app.hourCycle
        guard cycle == .oneToTwelve || cycle == .zeroToEleven else { return "\(hour):00" }
        return "\(hour % 12 == 0 ? 12 : hour % 12) \(hour < 12 ? "AM" : "PM")"
    }

    /// Langue à donner aux widgets : le choix fait dans l'app, ou celui fait pour elle dans les Réglages de l'iPhone.
    public static func transmitted(_ setting: String?) -> String? {
        if let chosen = setting.flatMap(AppLanguage.init(rawValue:)) { return chosen.rawValue }
        return SystemLanguage.own().map { preferred(among: $0).rawValue }
    }
}

/// Langue choisie pour les textes du système dans cette app.
private enum SystemLanguage {
    static let key = "AppleLanguages", mark = "iWorkout.languageOverride"

    static func write(_ language: AppLanguage?) {
        let defaults = UserDefaults.standard
        if let language {
            guard defaults.string(forKey: mark) != language.rawValue else { return }
            defaults.set([language.rawValue], forKey: key)
            defaults.set(language.rawValue, forKey: mark)
        } else if defaults.string(forKey: mark) != nil {
            // Seulement ce que l'app a écrit : le choix fait dans les Réglages de l'iPhone reste.
            defaults.removeObject(forKey: key)
            defaults.removeObject(forKey: mark)
        }
    }

    /// Langues réglées pour cette app seulement.
    static func own() -> [String]? {
        let own = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[key] as? [String]
        return own?.isEmpty == false ? own : nil
    }

    static func identifiers() -> [String] {
        if let own = own() { return own }
        let device = CFPreferencesCopyValue(key as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        if let device, !device.isEmpty { return device }
        return Locale.preferredLanguages
    }
}

/// Langue courante, observée par les vues à travers `tr`. Français tant que l'app n'a rien appliqué.
final class LanguageState: Observable, @unchecked Sendable {
    static let shared = LanguageState()
    private let registrar = ObservationRegistrar()
    private let lock = NSLock()
    private var value = AppLanguage.french
    private var shownLocale = Locale(identifier: "fr_FR")

    var language: AppLanguage {
        registrar.access(self, keyPath: \.language)
        return lock.withLock { value }
    }

    var locale: Locale {
        registrar.access(self, keyPath: \.language)
        return lock.withLock { shownLocale }
    }

    func set(_ language: AppLanguage) {
        guard lock.withLock({ value }) != language else { return }
        // Les heures gardent le format de l'appareil, 12 ou 24 heures.
        var parts = Locale.Components(identifier: language.region)
        if language != .french { parts.hourCycle = Locale.current.hourCycle }
        let locale = Locale(components: parts)
        registrar.withMutation(of: self, keyPath: \.language) {
            lock.withLock { value = language; shownLocale = locale }
        }
    }
}

extension Locale {
    /// Dates et nombres dans la langue de l'app.
    public static var app: Locale { LanguageState.shared.locale }
}

extension Date {
    /// Date et heure courtes dans la langue de l'app.
    public func text(date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle) -> String {
        formatted(Date.FormatStyle(date: date, time: time, locale: .app))
    }

    /// Jour et heure : « 30 déc. 2026 · 09:36 ».
    public func momentText(year: Bool = true) -> String {
        let day = Date.FormatStyle.dateTime.locale(.app).day().month(.abbreviated)
        return formatted(year ? day.year() : day) + " · " + clockText
    }

    /// Heure : « 09:36 », ou « 9:36 AM » sur un appareil réglé sur 12 heures.
    public var clockText: String {
        let locale = Locale.app
        let halfDay = locale.hourCycle == .oneToTwelve || locale.hourCycle == .zeroToEleven
        return formatted(halfDay ? .dateTime.hour().minute().locale(locale)
            : .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(locale))
    }
}
