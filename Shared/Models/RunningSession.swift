import Foundation

/// Séance de course à pied complète, telle que persistée localement et synchronisée.
/// C'est l'unité de données échangée entre la montre et l'iPhone.
public struct RunningSession: Identifiable, Codable, Hashable, Sendable {
    /// v2 : ajout des séries de distance/pas, métadonnées appareil, connectivité,
    /// batterie, médias et VO2max à la date (tous champs optionnels ou par défaut).
    public static let currentSchemaVersion = 2

    public let id: UUID
    public var schemaVersion: Int
    /// Incrémenté à chaque réécriture ; sert à trancher les conflits de synchronisation.
    public var revision: Int
    public var startDate: Date
    public var endDate: Date
    /// Durée totale horloge (début → fin), pauses comprises.
    public var totalDuration: TimeInterval
    /// Temps effectivement en mouvement (hors pauses).
    public var activeDuration: TimeInterval
    public var pauses: [PauseInterval]
    /// Distance calculée sur les points GPS acceptés, en mètres.
    public var distanceMeters: Double
    /// Tracé GPS validé par le filtre, dans l'ordre chronologique.
    public var gpsPoints: [GPSSample]
    /// Nombre de points GPS rejetés par le filtre.
    public var rejectedPointCount: Int
    /// Durées des coupures GPS détectées, en secondes.
    public var gpsGaps: [TimeInterval]

    // Échantillons temporels (~1 Hz), valeurs réelles HealthKit ou calculées (documentées).
    public var heartRateSamples: [MetricSample]
    public var powerSamples: [MetricSample]
    /// Cadence calculée depuis runningStrideLength + distance (pas de type natif cadence course).
    public var cadenceSamples: [MetricSample]
    /// Allure instantanée lissée en s/km, pour le graphique d'allure.
    public var paceSamples: [MetricSample]

    // Statistiques agrégées finales.
    public var avgHeartRate: Double?
    public var maxHeartRate: Double?
    public var avgPower: Double?
    public var maxPower: Double?
    public var avgCadence: Double?
    public var maxCadence: Double?
    /// Vitesse maximale fiable en km/h (basée sur les vitesses système cohérentes avec le GPS).
    public var maxSpeedKmh: Double?
    /// Calories actives HealthKit, en kcal.
    public var activeEnergyIntervals: [EnergyInterval]? = nil
    public var activeEnergyKcal: Double?
    /// Calories totales HealthKit (actives + basales), en kcal si disponibles.
    public var totalEnergyKcal: Double?
    /// Temps passé dans chaque zone cardiaque, en secondes (clé = index de zone).
    public var zoneSeconds: [Int: TimeInterval]
    /// Zones cardiaques en vigueur pendant la séance (pour recalculs cohérents).
    public var heartRateZones: HeartRateZones
    /// Observations météo récupérées pendant la séance.
    public var weather: [WeatherSnapshot]
    public var gpsQuality: GPSQualityReport?
    /// Appareil ayant enregistré la séance ("watch" ou "iphone").
    public var sourceDevice: String
    /// true si la séance a été reconstituée depuis un snapshot après interruption.
    public var isInterrupted: Bool
    /// Date de finalisation de la séance, si elle a pu être terminée proprement.
    public var completedAt: Date?

    // Informations générales (schéma v2).
    public var name: String?
    public var comment: String?
    public var intent: SessionIntent?
    /// Nom de l'activité (ex. « Course à pied »).
    public var activityTypeName: String
    /// Type de lieu (ex. « Extérieur »).
    public var locationTypeName: String
    /// Version de l'application ayant enregistré la séance.
    public var appVersion: String?
    /// Source principale des données (« healthkit-live », « recuperation »…).
    public var dataSource: String

    // Séries temporelles complémentaires (schéma v2).
    /// Distance cumulée (m) horodatée : base de l'interpolation des splits.
    public var distanceSamples: [MetricSample]
    /// Nombre de pas cumulés horodaté, réel ou anciennement estimé (voir provenance).
    public var stepCountSamples: [MetricSample]
    public var stepCountSource: MetricSource?
    /// Longueurs de pas brutes (m) par échantillon système (provenance de la foulée).
    public var strideLengthSamples: [MetricSample]

    // Physiologie (schéma v2).
    public var minHeartRate: Double?
    public var startHeartRate: Double?
    public var endHeartRate: Double?

    // Biomécanique (schéma v2).
    public var totalSteps: Double?
    public var avgStepLengthMeters: Double?
    public var minCadence: Double?

    // Biomécanique et altimétrie (IW-UI-01-C02) : séries réellement lues dans
    // HealthKit ; vides si la source ne les a pas enregistrés.
    /// Temps de contact au sol (ms), type runningGroundContactTime.
    public var groundContactTimeMsSamples: [MetricSample]
    /// Oscillation verticale (cm), type runningVerticalOscillation.
    public var verticalOscillationCmSamples: [MetricSample]
    /// Dénivelé positif déclaré par la source (HKMetadataKeyElevationAscended).
    public var hkElevationAscendedMeters: Double?
    /// Dénivelé négatif déclaré par la source (HKMetadataKeyElevationDescended).
    public var hkElevationDescendedMeters: Double?
    /// Vitesse de course instantanée (m/s), type runningSpeed (vide si non enregistré).
    public var runningSpeedSamples: [MetricSample]
    /// Version de l'importateur ayant produit la séance (séances healthkit-import).
    public var importerVersion: Int?

    // Technique (schéma v2).
    public var deviceInfo: DeviceInfo?
    public var connectivitySamples: [ConnectivitySample]
    public var watchBatteryStart: BatteryReading?
    public var watchBatteryEnd: BatteryReading?
    public var phoneBatteryStart: BatteryReading?
    public var phoneBatteryEnd: BatteryReading?
    public var mediaEvents: [MediaEvent]
    /// VO2max réel connu à la date de la séance (rempli côté iPhone après synchronisation).
    public var vo2maxAtDate: VO2maxInfo?
    /// UUID HealthKit du HKWorkout finalisé (nil si non finalisé) : sert au
    /// dédoublonnage de l'historique montre entre séance locale et copie Santé.
    public var healthKitUUID: String?
    /// Séance structurée suivie pendant la course, avec les étapes réellement courues.
    public var guided: GuidedRun?
    /// Muscles et séries d'une séance de musculation.
    public var strength: StrengthLog?
    /// Vrai pour une copie sans séries (liste, statistiques). Elle ne doit jamais être
    /// analysée ni enregistrée à la place de la séance complète.
    public internal(set) var isSummary = false
    /// Tracé simplifié d'une copie sans séries ; nil sur une séance complète.
    public internal(set) var silhouette: RouteShape?

    /// Tracé à dessiner dans une liste ou une miniature.
    public var routeShape: RouteShape? {
        if let silhouette { return silhouette }
        guard gpsPoints.count >= 2 else { return nil }
        let shape = RouteShape(points: gpsPoints, activityTypeName: activityTypeName)
        return shape.isEmpty ? nil : shape
    }

    public init(
        id: UUID,
        startDate: Date,
        endDate: Date,
        sourceDevice: String
    ) {
        self.id = id
        self.schemaVersion = Self.currentSchemaVersion
        self.revision = 1
        self.startDate = startDate
        self.endDate = endDate
        self.totalDuration = max(0, endDate.timeIntervalSince(startDate))
        self.activeDuration = 0
        self.pauses = []
        self.distanceMeters = 0
        self.gpsPoints = []
        self.rejectedPointCount = 0
        self.gpsGaps = []
        self.heartRateSamples = []
        self.powerSamples = []
        self.cadenceSamples = []
        self.paceSamples = []
        self.avgHeartRate = nil
        self.maxHeartRate = nil
        self.avgPower = nil
        self.maxPower = nil
        self.avgCadence = nil
        self.maxCadence = nil
        self.maxSpeedKmh = nil
        self.activeEnergyKcal = nil
        self.totalEnergyKcal = nil
        self.zoneSeconds = [:]
        self.heartRateZones = .defaults
        self.weather = []
        self.gpsQuality = nil
        self.sourceDevice = sourceDevice
        self.isInterrupted = false
        self.completedAt = nil
        // Valeurs par défaut du schéma v2 (jamais inventées : nil ou valeur neutre).
        self.name = nil
        self.comment = nil
        self.intent = nil
        self.activityTypeName = "Course à pied"
        self.locationTypeName = "Extérieur"
        self.appVersion = nil
        self.dataSource = "healthkit-live"
        self.distanceSamples = []
        self.stepCountSamples = []
        self.stepCountSource = nil
        self.strideLengthSamples = []
        self.minHeartRate = nil
        self.startHeartRate = nil
        self.endHeartRate = nil
        self.totalSteps = nil
        self.avgStepLengthMeters = nil
        self.minCadence = nil
        // IW-UI-01-C02 : champs absents par défaut (jamais inventés).
        self.groundContactTimeMsSamples = []
        self.verticalOscillationCmSamples = []
        self.hkElevationAscendedMeters = nil
        self.hkElevationDescendedMeters = nil
        self.runningSpeedSamples = []
        self.importerVersion = nil
        self.deviceInfo = nil
        self.connectivitySamples = []
        self.watchBatteryStart = nil
        self.watchBatteryEnd = nil
        self.phoneBatteryStart = nil
        self.phoneBatteryEnd = nil
        self.mediaEvents = []
        self.vo2maxAtDate = nil
        self.healthKitUUID = nil
    }

    /// Décodage rétrocompatible : les séances v1 (sans les clés du schéma v2)
    /// reçoivent leurs valeurs par défaut ; aucune donnée existante n'est perdue.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        self.revision = try container.decode(Int.self, forKey: .revision)
        self.startDate = try container.decode(Date.self, forKey: .startDate)
        self.endDate = try container.decode(Date.self, forKey: .endDate)
        self.totalDuration = try container.decode(TimeInterval.self, forKey: .totalDuration)
        self.activeDuration = try container.decode(TimeInterval.self, forKey: .activeDuration)
        self.pauses = try container.decode([PauseInterval].self, forKey: .pauses)
        self.distanceMeters = try container.decode(Double.self, forKey: .distanceMeters)
        self.gpsPoints = try container.decode([GPSSample].self, forKey: .gpsPoints)
        self.rejectedPointCount = try container.decode(Int.self, forKey: .rejectedPointCount)
        self.gpsGaps = try container.decode([TimeInterval].self, forKey: .gpsGaps)
        self.heartRateSamples = try container.decode([MetricSample].self, forKey: .heartRateSamples)
        self.powerSamples = try container.decode([MetricSample].self, forKey: .powerSamples)
        self.cadenceSamples = try container.decode([MetricSample].self, forKey: .cadenceSamples)
        self.paceSamples = try container.decode([MetricSample].self, forKey: .paceSamples)
        self.avgHeartRate = try container.decodeIfPresent(Double.self, forKey: .avgHeartRate)
        self.maxHeartRate = try container.decodeIfPresent(Double.self, forKey: .maxHeartRate)
        self.avgPower = try container.decodeIfPresent(Double.self, forKey: .avgPower)
        self.maxPower = try container.decodeIfPresent(Double.self, forKey: .maxPower)
        self.avgCadence = try container.decodeIfPresent(Double.self, forKey: .avgCadence)
        self.maxCadence = try container.decodeIfPresent(Double.self, forKey: .maxCadence)
        self.maxSpeedKmh = try container.decodeIfPresent(Double.self, forKey: .maxSpeedKmh)
        self.activeEnergyIntervals = try container.decodeIfPresent([EnergyInterval].self, forKey: .activeEnergyIntervals)
        self.activeEnergyKcal = try container.decodeIfPresent(Double.self, forKey: .activeEnergyKcal)
        self.totalEnergyKcal = try container.decodeIfPresent(Double.self, forKey: .totalEnergyKcal)
        self.zoneSeconds = try container.decode([Int: TimeInterval].self, forKey: .zoneSeconds)
        self.heartRateZones = try container.decode(HeartRateZones.self, forKey: .heartRateZones)
        self.weather = try container.decode([WeatherSnapshot].self, forKey: .weather)
        self.gpsQuality = try container.decodeIfPresent(GPSQualityReport.self, forKey: .gpsQuality)
        self.sourceDevice = try container.decode(String.self, forKey: .sourceDevice)
        self.isInterrupted = try container.decode(Bool.self, forKey: .isInterrupted)
        self.completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        // Champs du schéma v2 : absents dans les anciennes séances → valeurs par défaut.
        self.name = try container.decodeIfPresent(String.self, forKey: .name)
        self.comment = try container.decodeIfPresent(String.self, forKey: .comment)
        self.intent = try container.decodeIfPresent(SessionIntent.self, forKey: .intent)
        self.activityTypeName = try container.decodeIfPresent(String.self, forKey: .activityTypeName) ?? "Course à pied"
        self.locationTypeName = try container.decodeIfPresent(String.self, forKey: .locationTypeName) ?? "Extérieur"
        self.appVersion = try container.decodeIfPresent(String.self, forKey: .appVersion)
        self.dataSource = try container.decodeIfPresent(String.self, forKey: .dataSource) ?? "healthkit-live"
        self.distanceSamples = try container.decodeIfPresent([MetricSample].self, forKey: .distanceSamples) ?? []
        self.stepCountSamples = try container.decodeIfPresent([MetricSample].self, forKey: .stepCountSamples) ?? []
        self.stepCountSource = try container.decodeIfPresent(MetricSource.self, forKey: .stepCountSource)
        self.strideLengthSamples = try container.decodeIfPresent([MetricSample].self, forKey: .strideLengthSamples) ?? []
        self.minHeartRate = try container.decodeIfPresent(Double.self, forKey: .minHeartRate)
        self.startHeartRate = try container.decodeIfPresent(Double.self, forKey: .startHeartRate)
        self.endHeartRate = try container.decodeIfPresent(Double.self, forKey: .endHeartRate)
        self.totalSteps = try container.decodeIfPresent(Double.self, forKey: .totalSteps)
        self.avgStepLengthMeters = try container.decodeIfPresent(Double.self, forKey: .avgStepLengthMeters)
        self.minCadence = try container.decodeIfPresent(Double.self, forKey: .minCadence)
        // IW-UI-01-C02 : clés absentes dans les séances antérieures → valeurs par défaut.
        self.groundContactTimeMsSamples = try container.decodeIfPresent([MetricSample].self, forKey: .groundContactTimeMsSamples) ?? []
        self.verticalOscillationCmSamples = try container.decodeIfPresent([MetricSample].self, forKey: .verticalOscillationCmSamples) ?? []
        self.hkElevationAscendedMeters = try container.decodeIfPresent(Double.self, forKey: .hkElevationAscendedMeters)
        self.hkElevationDescendedMeters = try container.decodeIfPresent(Double.self, forKey: .hkElevationDescendedMeters)
        self.runningSpeedSamples = try container.decodeIfPresent([MetricSample].self, forKey: .runningSpeedSamples) ?? []
        self.importerVersion = try container.decodeIfPresent(Int.self, forKey: .importerVersion)
        self.deviceInfo = try container.decodeIfPresent(DeviceInfo.self, forKey: .deviceInfo)
        self.connectivitySamples = try container.decodeIfPresent([ConnectivitySample].self, forKey: .connectivitySamples) ?? []
        self.watchBatteryStart = try container.decodeIfPresent(BatteryReading.self, forKey: .watchBatteryStart)
        self.watchBatteryEnd = try container.decodeIfPresent(BatteryReading.self, forKey: .watchBatteryEnd)
        self.phoneBatteryStart = try container.decodeIfPresent(BatteryReading.self, forKey: .phoneBatteryStart)
        self.phoneBatteryEnd = try container.decodeIfPresent(BatteryReading.self, forKey: .phoneBatteryEnd)
        self.mediaEvents = try container.decodeIfPresent([MediaEvent].self, forKey: .mediaEvents) ?? []
        self.vo2maxAtDate = try container.decodeIfPresent(VO2maxInfo.self, forKey: .vo2maxAtDate)
        self.healthKitUUID = try container.decodeIfPresent(String.self, forKey: .healthKitUUID)
        self.guided = try container.decodeIfPresent(GuidedRun.self, forKey: .guided)
        self.strength = try container.decodeIfPresent(StrengthLog.self, forKey: .strength)
        self.isSummary = try container.decodeIfPresent(Bool.self, forKey: .isSummary) ?? false
        self.silhouette = try container.decodeIfPresent(RouteShape.self, forKey: .silhouette)
    }

    // Valeurs dérivées, jamais stockées (recalculées à la demande).

    /// Temps passé en pause, en secondes.
    public var pausedDuration: TimeInterval {
        RunningMath.paused_duration(start: startDate, end: endDate, pauses: pauses)
    }

    /// Allure moyenne en s/km sur le temps actif (nil si distance nulle).
    public var avgPaceSecPerKm: Double? {
        RunningMath.pace_sec_per_km(active_seconds: activeDuration, distance_meters: distanceMeters)
    }

    /// Vitesse moyenne en km/h sur le temps actif (nil si distance nulle).
    public var avgSpeedKmh: Double? {
        RunningMath.speed_kmh(distance_meters: distanceMeters, seconds: activeDuration)
    }

    /// Meilleur rythme fiable en s/km (minimum des allures instantanées positives).
    public var bestPaceSecPerKm: Double? {
        let reliable = paceSamples.filter { $0.value > 0 }
        return reliable.map(\.value).min()
    }
}
