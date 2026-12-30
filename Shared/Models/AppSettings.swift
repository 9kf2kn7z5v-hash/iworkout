import Foundation

/// Paramètres configurables de l'application.
/// Source de vérité : iPhone. Synchronisés vers la montre à chaque modification.
public struct AppSettings: Codable, Hashable, Sendable {
    /// Rejet des points GPS dont horizontalAccuracy dépasse cette valeur (mètres).
    public var maxGPSErrorMeters: Double
    /// Vitesse maximale plausible d'un coureur (m/s) pour le rejet des sauts.
    public var maxPlausibleSpeedMs: Double
    /// Facteur de tolérance appliqué au déplacement maximal attendu entre deux points.
    public var jumpToleranceFactor: Double
    /// Durée au-delà de laquelle une absence de point valide est comptée comme coupure (secondes).
    public var gpsGapThresholdSeconds: TimeInterval
    /// Fenêtre glissante du calcul d'allure instantanée (secondes).
    public var paceWindowSeconds: TimeInterval
    /// Distance minimale dans la fenêtre avant que l'allure instantanée soit affichée (mètres).
    public var paceMinDistanceMeters: Double
    /// Période d'actualisation météo pendant une séance (minutes).
    public var weatherRefreshMinutes: Int
    /// Zones cardiaques personnalisées.
    public var heartRateZones: HeartRateZones
    /// FC de repos utilisée par le calcul TRIMP (bpm).
    public var restingHeartRateBpm: Int
    /// FC maximale utilisée par le calcul TRIMP (bpm).
    public var maxHeartRateBpm: Int
    /// Sexe utilisé pour la constante de Banister dans le TRIMP.
    public var trimpGender: TrimpCalculator.Gender
    /// Système d'unités d'affichage (métrique : min/km + km/h ; impérial : min/mi + mph).
    public var unitSystem: UnitSystem
    /// Séance guidée : alerte hors de la cible (oui par défaut) et annonces parlées (non par défaut).
    public var guidedAlerts: Bool?
    public var guidedVoice: Bool?
    /// Écrans de la montre pendant une séance (nil : affichage d'origine).
    public var watchLayouts: WatchLayouts?
    /// Mannequin de musculation choisi, « male » ou « female ». Nil : suit `trimpGender`.
    public var mannequin: String?
    /// Vrai si l'utilisateur règle lui-même ses FC de repos et maximale. Sinon, elles suivent ses mesures.
    public var manualHeartProfile: Bool?
    /// Année de naissance saisie dans l'app. Elle ne sert que si Santé ne donne pas la date.
    public var birthYear: Int?
    /// Langue choisie, « fr », « en » ou « es ». Nil : celle de l'appareil.
    public var language: String?

    public init(
        maxGPSErrorMeters: Double = 30,
        maxPlausibleSpeedMs: Double = 12,
        jumpToleranceFactor: Double = 2.0,
        gpsGapThresholdSeconds: TimeInterval = 5,
        paceWindowSeconds: TimeInterval = 30,
        paceMinDistanceMeters: Double = 20,
        weatherRefreshMinutes: Int = 12,
        heartRateZones: HeartRateZones = .defaults,
        restingHeartRateBpm: Int = 60,
        maxHeartRateBpm: Int = 190,
        trimpGender: TrimpCalculator.Gender = .male,
        unitSystem: UnitSystem = .metric
    ) {
        self.maxGPSErrorMeters = maxGPSErrorMeters
        self.maxPlausibleSpeedMs = maxPlausibleSpeedMs
        self.jumpToleranceFactor = jumpToleranceFactor
        self.gpsGapThresholdSeconds = gpsGapThresholdSeconds
        self.paceWindowSeconds = paceWindowSeconds
        self.paceMinDistanceMeters = paceMinDistanceMeters
        self.weatherRefreshMinutes = weatherRefreshMinutes
        self.heartRateZones = heartRateZones
        self.restingHeartRateBpm = restingHeartRateBpm
        self.maxHeartRateBpm = maxHeartRateBpm
        self.trimpGender = trimpGender
        self.unitSystem = unitSystem
    }

    /// Décodage rétrocompatible : les paramètres v1 reçoivent les valeurs par défaut
    /// des nouveaux champs (TRIMP, unités).
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.maxGPSErrorMeters = try container.decode(Double.self, forKey: .maxGPSErrorMeters)
        self.maxPlausibleSpeedMs = try container.decode(Double.self, forKey: .maxPlausibleSpeedMs)
        self.jumpToleranceFactor = try container.decode(Double.self, forKey: .jumpToleranceFactor)
        self.gpsGapThresholdSeconds = try container.decode(TimeInterval.self, forKey: .gpsGapThresholdSeconds)
        self.paceWindowSeconds = try container.decode(TimeInterval.self, forKey: .paceWindowSeconds)
        self.paceMinDistanceMeters = try container.decode(Double.self, forKey: .paceMinDistanceMeters)
        self.weatherRefreshMinutes = try container.decode(Int.self, forKey: .weatherRefreshMinutes)
        self.heartRateZones = try container.decode(HeartRateZones.self, forKey: .heartRateZones)
        self.restingHeartRateBpm = try container.decodeIfPresent(Int.self, forKey: .restingHeartRateBpm) ?? 60
        self.maxHeartRateBpm = try container.decodeIfPresent(Int.self, forKey: .maxHeartRateBpm) ?? 190
        self.trimpGender = try container.decodeIfPresent(TrimpCalculator.Gender.self, forKey: .trimpGender) ?? .male
        self.unitSystem = try container.decodeIfPresent(UnitSystem.self, forKey: .unitSystem) ?? .metric
        self.guidedAlerts = try container.decodeIfPresent(Bool.self, forKey: .guidedAlerts)
        self.guidedVoice = try container.decodeIfPresent(Bool.self, forKey: .guidedVoice)
        // Un affichage illisible ne doit pas faire perdre les autres réglages.
        self.watchLayouts = (try? container.decodeIfPresent(WatchLayouts.self, forKey: .watchLayouts)) ?? nil
        self.mannequin = (try? container.decodeIfPresent(String.self, forKey: .mannequin)) ?? nil
        self.manualHeartProfile = (try? container.decodeIfPresent(Bool.self, forKey: .manualHeartProfile)) ?? nil
        self.birthYear = (try? container.decodeIfPresent(Int.self, forKey: .birthYear)) ?? nil
        self.language = (try? container.decodeIfPresent(String.self, forKey: .language)) ?? nil
    }
}

/// Système d'unités d'affichage. Les conversions sont exactes (1 mi = 1,609344 km).
public enum UnitSystem: String, Codable, CaseIterable, Sendable {
    case metric
    case imperial

    public var label: String {
        switch self {
        case .metric:
            return tr("Métrique")
        case .imperial:
            return tr("Impérial")
        }
    }
}

/// Conversions métriques ↔ impériales (facteur exact du mile international).
public enum UnitConversion {
    public static let kilometers_per_mile = 1.609344
    public static let meters_per_foot = 0.3048

    /// Kilomètres → miles.
    public static func miles(from_kilometers kilometers: Double) -> Double {
        kilometers * 0.621371192237334
    }

    /// km/h → mph.
    public static func mph(from_kmh kmh: Double) -> Double {
        kmh * 0.621371192237334
    }

    /// Allure en s/km → allure en s/mile (un mile mesure 1,609344 km).
    public static func sec_per_mile(from_sec_per_km secPerKm: Double) -> Double {
        secPerKm * 1.609344
    }
}
