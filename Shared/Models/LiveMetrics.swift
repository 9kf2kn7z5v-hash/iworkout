import Foundation

/// Métriques temps réel publiées par le moteur de séance vers l'interface (~1 Hz).
/// Structure légère et copiable : les vues ne touchent jamais directement le moteur.
public struct LiveMetrics: Sendable {
    /// Temps actif écoulé (hors pauses), en secondes.
    public var elapsedActiveSeconds: TimeInterval
    /// Distance parcourue sur les points GPS acceptés, en mètres.
    public var distanceMeters: Double
    /// Allure instantanée lissée en s/km (nil si trop peu de distance fiable).
    public var currentPaceSecPerKm: Double?
    /// Allure moyenne en s/km (nil si distance nulle).
    public var avgPaceSecPerKm: Double?
    /// Fréquence cardiaque instantanée en bpm.
    public var heartRateBpm: Double?
    /// Index de la zone cardiaque courante (1...5).
    public var zoneIndex: Int?
    /// Puissance de course en watts.
    public var powerWatts: Double?
    /// Cadence courante en pas/min (dernier échantillon calculé, jamais estimé).
    public var cadenceSpm: Double?
    /// Calories actives cumulées HealthKit depuis le début de la séance (kcal).
    public var activeEnergyKcal: Double?
    /// Dénivelé positif cumulé sur les points GPS acceptés (m, deadband 2 m).
    public var elevationGainMeters: Double?
    /// true si un chemin réseau satisfait est présent ; nil si inconnu.
    public var networkAvailable: Bool?
    /// Dernière position GPS acceptée.
    public var lastPosition: GPSSample?
    /// Dernière observation météo récupérée pendant la séance (avec son horodatage).
    public var latestWeather: WeatherSnapshot?
    /// Cap du coureur en degrés horaires [0, 360) (nil si boussole indisponible).
    public var headingDegrees: Double?
    /// false quand le cap est trop ancien ou trop instable pour être affiché en confiance.
    public var headingReliable: Bool
    public var isPaused: Bool

    public init() {
        self.elapsedActiveSeconds = 0
        self.distanceMeters = 0
        self.currentPaceSecPerKm = nil
        self.avgPaceSecPerKm = nil
        self.heartRateBpm = nil
        self.zoneIndex = nil
        self.powerWatts = nil
        self.cadenceSpm = nil
        self.activeEnergyKcal = nil
        self.elevationGainMeters = nil
        self.networkAvailable = nil
        self.lastPosition = nil
        self.latestWeather = nil
        self.headingDegrees = nil
        self.headingReliable = false
        self.isPaused = false
    }
}
