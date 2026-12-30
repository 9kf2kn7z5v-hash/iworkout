import Foundation

/// Dossier commun à l'app et à son widget, sur l'appareil seulement.
public enum DayShareStore {
    public static let group = "group.fr.belmokhtar.iworkout"
    public static let widget = "iWorkoutDay"

    private static func url(_ name: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent(name)
    }

    private static func load<Value: Decodable>(_ name: String) -> Value? {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return url(name).flatMap { try? Data(contentsOf: $0) }.flatMap { try? decoder.decode(Value.self, from: $0) }
    }

    @discardableResult
    private static func save<Value: Encodable>(_ value: Value, _ name: String) -> Bool {
        let encoder = JSONEncoder()
        // Une seule valeur non finie ferait échouer toute l'écriture.
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        guard let url = url(name), let data = try? encoder.encode(value) else { return false }
        #if os(macOS)
        return (try? data.write(to: url, options: .atomic)) != nil
        #else
        return (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
        #endif
    }

    /// Langue choisie dans l'app. Nil : celle de l'iPhone.
    public static var language: String? {
        get { UserDefaults(suiteName: group)?.string(forKey: "language") }
        set { UserDefaults(suiteName: group)?.set(newValue, forKey: "language") }
    }

    public static func share() -> DayShare? { load("analyse.json") }
    /// Vrai si le contenu a changé et a été écrit.
    public static func save(_ share: DayShare) -> Bool {
        if let known = Self.share(), share.matches(known) { return false }
        return save(share, "analyse.json")
    }

    /// Dernière lecture du widget, gardée pour les moments où l'iPhone verrouillé ferme l'accès à Santé.
    public static func board() -> DayBoard? { load("journee.json") }
    public static func save(_ board: DayBoard) { save(board, "journee.json") }
}
