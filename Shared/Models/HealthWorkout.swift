import Foundation

/// Activité lue depuis l'app Santé, enregistrée par une autre source que cette
/// application (par exemple l'application native de l'Apple Watch).
public struct HealthWorkout: Codable, Hashable, Sendable {
    /// Identifiant stable de l'échantillon HKWorkout dans HealthKit.
    public let id: String
    public let startDate: Date
    /// Durée active déclarée par HealthKit (ne pas en déduire la date de fin).
    public let duration: TimeInterval
    /// Ces champs optionnels gardent les anciens caches décodables.
    public var recordedEndDate: Date?
    public var pauseIntervals: [PauseInterval]?
    public var vo2maxSampleDate: Date?
    public var endDate: Date {
        recordedEndDate ?? startDate.addingTimeInterval(duration)
    }
    public var elapsedDuration: TimeInterval {
        max(0, endDate.timeIntervalSince(startDate))
    }
    /// Nom localisé du type d'activité (ex. « Course en extérieur »).
    public let activityTypeName: String
    /// Source qui a enregistré l'activité (ex. « Apple Watch »).
    public let sourceName: String
    public var distanceMeters: Double?
    /// Total déclaré par le workout, distinct d'une somme de série partielle.
    public var totalSteps: Double?
    public var avgPaceSecPerKm: Double?
    public var minHeartRate: Double?
    public var avgHeartRate: Double?
    public var maxHeartRate: Double?
    public var activeEnergyIntervals: [EnergyInterval]? = nil
    public var activeEnergyKcal: Double?
    public var totalEnergyKcal: Double?
    /// Tracé GPS de l'activité (vide si aucune route n'a été enregistrée).
    public var routePoints: [GPSSample]
    /// Courbe de fréquence cardiaque pendant l'activité (vide si indisponible).
    public var heartRateSamples: [MetricSample]
    /// VO2max calculé par la source pour cette activité, en mL/(kg·min) (nil si absent).
    public var vo2maxMlPerKgMin: Double?
    /// Précision horizontale moyenne du tracé GPS, en mètres (nil si pas de tracé).
    public var gpsMeanAccuracyMeters: Double?
    /// Précision horizontale la plus faible (valeur max) du tracé GPS, en mètres.
    public var gpsWorstAccuracyMeters: Double?

    // Séries HealthKit complètes (IW-UI-01-C02) : nil/vide = réellement absent.

    /// Dénivelé positif déclaré par la source, en mètres (HKMetadataKeyElevationAscended).
    public var elevationGainMeters: Double?
    /// Dénivelé négatif déclaré par la source, en mètres (HKMetadataKeyElevationDescended).
    public var elevationLossMeters: Double?
    /// Vitesse de course instantanée (m/s), type runningSpeed.
    public var runningSpeedSamples: [MetricSample]
    /// Puissance de course (watts), type runningPower.
    public var powerSamples: [MetricSample]
    /// Longueur de pas (m, un pas = un appui), type runningStrideLength.
    public var strideLengthSamples: [MetricSample]
    /// Temps de contact au sol (ms), type runningGroundContactTime.
    public var groundContactTimeMsSamples: [MetricSample]
    /// Oscillation verticale (cm), type runningVerticalOscillation.
    public var verticalOscillationCmSamples: [MetricSample]
    /// Nombre de pas CUMULÉ horodaté, type stepCount (compteurs d'intervalle intégrés).
    public var stepCountSamples: [MetricSample]
    /// Distance cumulée (m) horodatée, type distanceWalkingRunning.
    public var distanceSamples: [MetricSample]
    /// Observation météo portée dans les métadonnées du HKWorkout (nil si absente).
    public var weatherMetadata: WeatherSnapshot?
    /// Nom d'activité donné par la source (HKMetadataKeyActivityName, nil si absent).
    public var name: String?
    /// Commentaire de la source (HKMetadataKeyComments, nil si absent).
    public var comment: String?
    /// Séance en intérieur selon la source (nil si elle ne le précise pas).
    public var isIndoor: Bool?

    public init(
        id: String,
        startDate: Date,
        duration: TimeInterval,
        activityTypeName: String,
        sourceName: String,
        distanceMeters: Double?,
        avgPaceSecPerKm: Double?,
        minHeartRate: Double?,
        avgHeartRate: Double?,
        maxHeartRate: Double?,
        activeEnergyKcal: Double?,
        routePoints: [GPSSample],
        heartRateSamples: [MetricSample],
        vo2maxMlPerKgMin: Double?,
        gpsMeanAccuracyMeters: Double?,
        gpsWorstAccuracyMeters: Double?,
        elevationGainMeters: Double? = nil,
        elevationLossMeters: Double? = nil,
        runningSpeedSamples: [MetricSample] = [],
        powerSamples: [MetricSample] = [],
        strideLengthSamples: [MetricSample] = [],
        groundContactTimeMsSamples: [MetricSample] = [],
        verticalOscillationCmSamples: [MetricSample] = [],
        stepCountSamples: [MetricSample] = [],
        distanceSamples: [MetricSample] = [],
        weatherMetadata: WeatherSnapshot? = nil,
        name: String? = nil,
        comment: String? = nil,
        recordedEndDate: Date? = nil,
        pauseIntervals: [PauseInterval]? = nil,
        vo2maxSampleDate: Date? = nil,
        totalSteps: Double? = nil,
        totalEnergyKcal: Double? = nil
    ) {
        self.id = id
        self.startDate = startDate
        self.duration = duration
        self.recordedEndDate = recordedEndDate
        self.pauseIntervals = pauseIntervals
        self.vo2maxSampleDate = vo2maxSampleDate
        self.activityTypeName = activityTypeName
        self.sourceName = sourceName
        self.distanceMeters = distanceMeters
        self.totalSteps = totalSteps
        self.avgPaceSecPerKm = avgPaceSecPerKm
        self.minHeartRate = minHeartRate
        self.avgHeartRate = avgHeartRate
        self.maxHeartRate = maxHeartRate
        self.activeEnergyKcal = activeEnergyKcal
        self.totalEnergyKcal = totalEnergyKcal
        self.routePoints = routePoints
        self.heartRateSamples = heartRateSamples
        self.vo2maxMlPerKgMin = vo2maxMlPerKgMin
        self.gpsMeanAccuracyMeters = gpsMeanAccuracyMeters
        self.gpsWorstAccuracyMeters = gpsWorstAccuracyMeters
        self.elevationGainMeters = elevationGainMeters
        self.elevationLossMeters = elevationLossMeters
        self.runningSpeedSamples = runningSpeedSamples
        self.powerSamples = powerSamples
        self.strideLengthSamples = strideLengthSamples
        self.groundContactTimeMsSamples = groundContactTimeMsSamples
        self.verticalOscillationCmSamples = verticalOscillationCmSamples
        self.stepCountSamples = stepCountSamples
        self.distanceSamples = distanceSamples
        self.weatherMetadata = weatherMetadata
        self.name = name
        self.comment = comment
    }
}

extension HealthWorkout {
    /// Totaux seuls : ce que porte la liste avant l'ouverture d'une fiche.
    public func summarized() -> HealthWorkout {
        var copy = self
        copy.routePoints = []
        copy.heartRateSamples = []
        copy.runningSpeedSamples = []
        copy.powerSamples = []
        copy.strideLengthSamples = []
        copy.groundContactTimeMsSamples = []
        copy.verticalOscillationCmSamples = []
        copy.stepCountSamples = []
        copy.distanceSamples = []
        copy.activeEnergyIntervals = nil
        return copy
    }
}
