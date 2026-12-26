import Foundation

/// Ce qu'une recherche peut vérifier sur une activité. Une valeur inconnue ne répond à aucun critère.
public struct ActivityFacts: Sendable {
    public var sport: String
    public var start: Date
    public var meters: Double?
    public var seconds: Double
    public var pace: Double?
    public var conditions: SessionConditions?
    /// « Paris » ou « Paris / Vincennes ».
    public var place: String?
    public var isFavorite = false
    public var hasPhoto = false
    public var hasNotes = false
    /// Paire portée, choisie sur la séance ou utilisée par défaut ce jour-là.
    public var shoes: UUID?

    public init(sport: String, start: Date, meters: Double?, seconds: Double, pace: Double?, conditions: SessionConditions? = nil, place: String? = nil) {
        self.sport = SportVolume.family(sport)
        self.start = start
        self.meters = meters
        self.seconds = seconds
        self.pace = pace
        self.conditions = conditions
        self.place = place
    }

    public init(_ entry: HistoryEntry, conditions: SessionConditions? = nil, place: String? = nil) {
        self.init(sport: entry.activityTypeName, start: entry.startDate, meters: entry.distanceMeters, seconds: entry.activeSeconds,
                  pace: entry.paceSecPerKm, conditions: conditions, place: place)
    }

    public var cities: [String] { Self.cities(place) }
    public static func cities(_ place: String?) -> [String] { place?.components(separatedBy: " / ") ?? [] }
}

/// Bornes facultatives : « au moins », « au plus », ou les deux.
public struct Bounds: Hashable, Sendable {
    public var low: Double?
    public var high: Double?
    public init(low: Double? = nil, high: Double? = nil) {
        self.low = low
        self.high = high
    }

    public var isActive: Bool { low != nil || high != nil }

    /// Bornes saisies à l'envers : elles sont remises dans l'ordre.
    public func contains(_ value: Double?) -> Bool {
        guard isActive else { return true }
        guard let value, value.isFinite else { return false }
        var (bottom, top) = (low ?? -.infinity, high ?? .infinity)
        if bottom > top { swap(&bottom, &top) }
        return value >= bottom && value <= top
    }
}

/// Critères de recherche d'une séance. Tous les critères renseignés doivent être remplis ; dans une
/// même liste (sports, villes, ciel, chaussures), une seule réponse suffit.
public struct ActivityFilter: Hashable, Sendable {
    public enum Sky: String, CaseIterable, Identifiable, Sendable {
        case clear = "Soleil", cloudy = "Nuages", rain = "Pluie", snow = "Neige", fog = "Brouillard"
        public var id: String { rawValue }

        public init?(_ condition: WeatherCondition?) {
            switch condition {
            case .clear: self = .clear
            case .partlyCloudy, .cloudy: self = .cloudy
            case .drizzle, .rain, .storm: self = .rain
            case .snow: self = .snow
            case .fog: self = .fog
            case nil: return nil
            }
        }

        public var symbol: String {
            switch self {
            case .clear: "sun.max.fill"
            case .cloudy: "cloud.fill"
            case .rain: "cloud.rain.fill"
            case .snow: "cloud.snow.fill"
            case .fog: "cloud.fog.fill"
            }
        }
    }

    public var sports: Set<String> = []
    /// Mètres, secondes, secondes par kilomètre, degrés Celsius.
    public var distance = Bounds()
    public var duration = Bounds()
    public var pace = Bounds()
    public var temperature = Bounds()
    /// Heures de départ, de 0 à 24. « De 22 h à 5 h » passe par minuit.
    public var hours = Bounds()
    public var skies: Set<Sky> = []
    public var highPollen = false
    public var cities: Set<String> = []
    public var favorites = false
    public var photos = false
    public var notes = false
    public var shoes: Set<UUID> = []

    public init() {}

    /// Nombre de critères renseignés.
    public var count: Int {
        [!sports.isEmpty, distance.isActive, duration.isActive, pace.isActive, temperature.isActive, hours.isActive,
         !skies.isEmpty, highPollen, !cities.isEmpty, favorites, photos, notes, !shoes.isEmpty].filter { $0 }.count
    }
    public var isActive: Bool { count > 0 }

    public func matches(_ facts: ActivityFacts, calendar: Calendar = .current) -> Bool {
        if favorites && !facts.isFavorite || photos && !facts.hasPhoto || notes && !facts.hasNotes { return false }
        if !sports.isEmpty && !sports.contains(facts.sport) { return false }
        if !shoes.isEmpty {
            guard let worn = facts.shoes, shoes.contains(worn) else { return false }
        }
        guard distance.contains(facts.meters), duration.contains(facts.seconds), pace.contains(facts.pace),
              temperature.contains(facts.conditions?.weather?.temperatureCelsius), starts(facts.start, calendar) else { return false }
        if !skies.isEmpty {
            guard let sky = Sky(facts.conditions?.weather?.condition), skies.contains(sky) else { return false }
        }
        if highPollen {
            guard let level = facts.conditions?.air?.worstPollen?.level, level >= .high else { return false }
        }
        return cities.isEmpty || !cities.isDisjoint(with: facts.cities)
    }

    private func starts(_ date: Date, _ calendar: Calendar) -> Bool {
        guard hours.isActive else { return true }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
        let from = hours.low ?? 0, to = hours.high ?? 24
        return from <= to ? hour >= from && hour <= to : hour >= from || hour <= to
    }
}
