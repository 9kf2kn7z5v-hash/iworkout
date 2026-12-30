import Foundation

/// Origine de la météo affichée dans le détail (IW-01-C03) : observation
/// enregistrée pendant la séance ou donnée historique fournisseur identifiée
/// comme telle — jamais la météo actuelle à la place.
public enum SessionWeatherOrigin: String, Codable, Sendable {
    case recorded
    case archive

    public var label: String {
        switch self {
        case .recorded:
            return tr("Observation enregistrée pendant la séance")
        case .archive:
            return tr("Donnée historique Open-Meteo (archive)")
        }
    }
}

/// Séries de course obtenues directement de la séance Santé.
public struct RunningMetricEnrichment: Codable, Hashable, Sendable {
    public var power: [MetricSample] = []
    public var strideLength: [MetricSample] = []
    public var groundContactMs: [MetricSample] = []
    public var verticalOscillationCm: [MetricSample] = []
    public var totalSteps: Double?
    public init() {}
}

/// Enrichissement HealthKit d'une activité importée, persisté dans le cache
/// de la montre (IW-01-C03) : courbe cardio, tracé GPS, VO2max réellement
/// enregistré et précision GPS. Toutes les valeurs proviennent de HealthKit ;
/// aucune n'est inventée.
public struct HealthWorkoutEnrichment: Codable, Hashable, Sendable {
    public let workoutID: String
    public var heartRateSamples: [MetricSample]
    public var routePoints: [GPSSample]
    /// VO2max effectivement enregistré dans HealthKit, avec sa date de mesure.
    public var vo2max: VO2maxInfo?
    public var gpsMeanAccuracyMeters: Double?
    public var gpsWorstAccuracyMeters: Double?
    /// Date de la dernière enrichissement réussi.
    public var runningMetrics: RunningMetricEnrichment?
    public var enrichedAt: Date

    public init(
        workoutID: String,
        heartRateSamples: [MetricSample],
        routePoints: [GPSSample],
        vo2max: VO2maxInfo?,
        gpsMeanAccuracyMeters: Double?,
        gpsWorstAccuracyMeters: Double?,
        enrichedAt: Date
    ) {
        self.runningMetrics = nil
        self.workoutID = workoutID
        self.heartRateSamples = heartRateSamples
        self.routePoints = routePoints
        self.vo2max = vo2max
        self.gpsMeanAccuracyMeters = gpsMeanAccuracyMeters
        self.gpsWorstAccuracyMeters = gpsWorstAccuracyMeters
        self.enrichedAt = enrichedAt
    }
}

/// Valeurs normalisées du détail de séance unifié (IW-01-C03) : même fiche pour
/// les séances iWorkout et les activités importées. Les données indisponibles
/// restent nil (l'interface les signale explicitement) ; la provenance de chaque
/// groupe (mesure Santé, calcul documenté, archive) est portée par l'interface.
public struct SessionDetailFacts: Hashable, Sendable {
    // Identité / en-tête.
    public let entryID: String
    public let isIworkoutSession: Bool
    public let sourceLabel: String
    public let activityTypeName: String
    public let startDate: Date
    public let isInterrupted: Bool

    // Résumé.
    public let totalDuration: TimeInterval
    public let activeDuration: TimeInterval?
    public let distanceMeters: Double?
    public let avgPaceSecPerKm: Double?
    public let activeEnergyKcal: Double?

    // Allure.
    public let bestKilometerPaceSecPerKm: Double?
    public let avgSpeedKmh: Double?
    public let maxSpeedKmh: Double?

    // Cardio.
    public let minHeartRate: Double?
    public let avgHeartRate: Double?
    public let maxHeartRate: Double?
    public let heartRateSamples: [MetricSample]
    public let zoneSeconds: [Int: TimeInterval]
    public let heartRateZones: HeartRateZones

    // Performance.
    public let kilometerSplits: [SessionSplit]?
    /// VO2max avec date de mesure réelle (nil = aucune mesure Santé).
    public let vo2max: VO2maxInfo?
    /// VO2max embarqué sur l'activité sans date de mesure conservée.
    public let vo2maxUndatedValue: Double?

    // Biomécanique.
    public let cadenceAvgSpm: Double?
    public let cadenceMinSpm: Double?
    public let stepLengthMeters: Double?
    public let powerAvgW: Double?
    public let powerMaxW: Double?
    public let groundContactMs: Double?
    public let verticalOscillationCm: Double?

    // Altimétrie.
    public let elevation: ElevationAnalyzer.Report?

    // Météo.
    public let weather: WeatherSnapshot?
    public let weatherOrigin: SessionWeatherOrigin?

    // Parcours.
    public let trackPoints: [GPSSample]
    public let gpsMeanAccuracyMeters: Double?
    public let gpsWorstAccuracyMeters: Double?

    public init(
        entryID: String,
        isIworkoutSession: Bool,
        sourceLabel: String,
        activityTypeName: String,
        startDate: Date,
        isInterrupted: Bool,
        totalDuration: TimeInterval,
        activeDuration: TimeInterval?,
        distanceMeters: Double?,
        avgPaceSecPerKm: Double?,
        activeEnergyKcal: Double?,
        bestKilometerPaceSecPerKm: Double?,
        avgSpeedKmh: Double?,
        maxSpeedKmh: Double?,
        minHeartRate: Double?,
        avgHeartRate: Double?,
        maxHeartRate: Double?,
        heartRateSamples: [MetricSample],
        zoneSeconds: [Int: TimeInterval],
        heartRateZones: HeartRateZones,
        kilometerSplits: [SessionSplit]?,
        vo2max: VO2maxInfo?,
        vo2maxUndatedValue: Double?,
        cadenceAvgSpm: Double?,
        cadenceMinSpm: Double?,
        stepLengthMeters: Double?,
        powerAvgW: Double?,
        powerMaxW: Double?,
        elevation: ElevationAnalyzer.Report?,
        weather: WeatherSnapshot?,
        weatherOrigin: SessionWeatherOrigin?,
        trackPoints: [GPSSample],
        gpsMeanAccuracyMeters: Double?,
        gpsWorstAccuracyMeters: Double?,
        groundContactMs: Double? = nil,
        verticalOscillationCm: Double? = nil
    ) {
        self.entryID = entryID
        self.isIworkoutSession = isIworkoutSession
        self.sourceLabel = sourceLabel
        self.activityTypeName = activityTypeName
        self.startDate = startDate
        self.isInterrupted = isInterrupted
        self.totalDuration = totalDuration
        self.activeDuration = activeDuration
        self.distanceMeters = distanceMeters
        self.avgPaceSecPerKm = avgPaceSecPerKm
        self.activeEnergyKcal = activeEnergyKcal
        self.bestKilometerPaceSecPerKm = bestKilometerPaceSecPerKm
        self.avgSpeedKmh = avgSpeedKmh
        self.maxSpeedKmh = maxSpeedKmh
        self.minHeartRate = minHeartRate
        self.avgHeartRate = avgHeartRate
        self.maxHeartRate = maxHeartRate
        self.heartRateSamples = heartRateSamples
        self.zoneSeconds = zoneSeconds
        self.heartRateZones = heartRateZones
        self.kilometerSplits = kilometerSplits
        self.vo2max = vo2max
        self.vo2maxUndatedValue = vo2maxUndatedValue
        self.cadenceAvgSpm = cadenceAvgSpm
        self.cadenceMinSpm = cadenceMinSpm
        self.stepLengthMeters = stepLengthMeters
        self.powerAvgW = powerAvgW
        self.powerMaxW = powerMaxW
        self.groundContactMs = groundContactMs
        self.verticalOscillationCm = verticalOscillationCm
        self.elevation = elevation
        self.weather = weather
        self.weatherOrigin = weatherOrigin
        self.trackPoints = trackPoints
        self.gpsMeanAccuracyMeters = gpsMeanAccuracyMeters
        self.gpsWorstAccuracyMeters = gpsWorstAccuracyMeters
    }
}

/// Construit les faits normalisés du détail unifié (IW-01-C03). Fonctions pures
/// réutilisant les calculateurs partagés (TrackSeries, ElevationAnalyzer,
/// SplitCalculator, ZoneCalculator) : aucune logique de calcul n'est dupliquée.
public enum SessionDetailPresenter {

    /// Faits d'une séance iWorkout. `analysis` est optionnelle (chargement
    /// progressif) : les splits proviennent de l'analyse, l'altimétrie et le
    /// meilleur km retombent sur les calculateurs partagés directs.
    public static func facts(
        session: RunningSession,
        analysis: SessionAnalysis?,
        weather: WeatherSnapshot?,
        weatherOrigin: SessionWeatherOrigin?,
        vo2maxFallback: VO2maxInfo? = nil
    ) -> SessionDetailFacts {
        var distance: Double?
        if session.distanceMeters > 0 {
            distance = session.distanceMeters
        }
        var bestKm: Double?
        if let performance = analysis?.performance, let pace = performance.bestKilometerPaceSecPerKm {
            bestKm = pace
        }
        if bestKm == nil {
            bestKm = TrackSeries.best_kilometer_pace_sec_per_km(from: session.gpsPoints)
        }
        var stepLength: Double?
        if let stored = session.avgStepLengthMeters {
            stepLength = stored
        }
        if stepLength == nil, let strides = analysis?.strides {
            stepLength = strides.avgStepLengthM
        }
        var elevation: ElevationAnalyzer.Report?
        if let analysisElevation = analysis?.elevation {
            elevation = analysisElevation
        } else {
            elevation = ElevationAnalyzer.compute(points: session.gpsPoints)
        }
        var splits: [SessionSplit]?
        if let analysisSplits = analysis?.kilometerSplits, analysisSplits.count > 0 {
            splits = analysisSplits
        }
        return SessionDetailFacts(
            entryID: "session-" + session.id.uuidString,
            isIworkoutSession: true,
            sourceLabel: "iWorkout",
            activityTypeName: session.activityTypeName,
            startDate: session.startDate,
            isInterrupted: session.isInterrupted,
            totalDuration: session.totalDuration,
            activeDuration: session.activeDuration,
            distanceMeters: distance,
            avgPaceSecPerKm: session.avgPaceSecPerKm,
            activeEnergyKcal: session.activeEnergyKcal,
            bestKilometerPaceSecPerKm: bestKm,
            avgSpeedKmh: session.avgSpeedKmh,
            maxSpeedKmh: SpeedPeak.max_kmh(speeds: session.runningSpeedSamples, distances: [], pauses: session.pauses) ?? session.maxSpeedKmh,
            minHeartRate: session.minHeartRate,
            avgHeartRate: session.avgHeartRate,
            maxHeartRate: session.maxHeartRate,
            heartRateSamples: session.heartRateSamples,
            zoneSeconds: session.zoneSeconds,
            heartRateZones: session.heartRateZones,
            kilometerSplits: splits,
            vo2max: session.vo2maxAtDate ?? vo2maxFallback,
            vo2maxUndatedValue: nil,
            cadenceAvgSpm: session.avgCadence,
            cadenceMinSpm: session.minCadence,
            stepLengthMeters: stepLength,
            powerAvgW: session.avgPower,
            powerMaxW: session.maxPower,
            elevation: elevation,
            weather: weather,
            weatherOrigin: weatherOrigin,
            trackPoints: session.gpsPoints,
            gpsMeanAccuracyMeters: session.gpsQuality?.meanAccuracy,
            gpsWorstAccuracyMeters: session.gpsQuality?.worstAccuracy,
            groundContactMs: positive_mean(session.groundContactTimeMsSamples),
            verticalOscillationCm: positive_mean(session.verticalOscillationCmSamples)
        )
    }

    /// Faits d'une activité importée. `enrichment` est optionnelle (chargement
    /// progressif) : sans elle, seules les statistiques embarquées du HKWorkout
    /// sont affichées ; tracé, courbe cardio et VO2max daté viennent de Santé.
    public static func facts(
        workout: HealthWorkout,
        enrichment: HealthWorkoutEnrichment?,
        zones: HeartRateZones,
        weather: WeatherSnapshot?,
        weatherOrigin: SessionWeatherOrigin?
    ) -> SessionDetailFacts {
        let endDate = workout.endDate
        var routePoints: [GPSSample] = workout.routePoints
        if let enrichmentRoute = enrichment?.routePoints, enrichmentRoute.count >= 2 {
            routePoints = enrichmentRoute
        }
        var heartRateSamples: [MetricSample] = workout.heartRateSamples
        if let enrichmentHeartRate = enrichment?.heartRateSamples, enrichmentHeartRate.count > 0 {
            heartRateSamples = enrichmentHeartRate
        }
        // Précision GPS : l'enrichissement (relu depuis Santé au chargement) prime
        // sur la valeur embarquée, repli sinon — cohérence avec tracé et cardio.
        var meanAccuracy: Double?
        if let enrichmentAccuracy = enrichment?.gpsMeanAccuracyMeters {
            meanAccuracy = enrichmentAccuracy
        }
        if meanAccuracy == nil, let base = workout.gpsMeanAccuracyMeters {
            meanAccuracy = base
        }
        var worstAccuracy: Double?
        if let enrichmentAccuracy = enrichment?.gpsWorstAccuracyMeters {
            worstAccuracy = enrichmentAccuracy
        }
        if worstAccuracy == nil, let base = workout.gpsWorstAccuracyMeters {
            worstAccuracy = base
        }
        // Zones : calculées seulement si une courbe cardio est réellement présente.
        var zoneSeconds: [Int: TimeInterval] = [:]
        if heartRateSamples.count > 0 {
            zoneSeconds = ZoneCalculator.accumulate_zone_seconds(
                heart_rate_samples: heartRateSamples,
                zones: zones,
                end: endDate,
                start: workout.startDate,
                pauses: workout.pauseIntervals ?? []
            )
        }
        // VO2max : mesure Santé datée (enrichissement) en priorité ; sinon valeur
        // embarquée sur l'activité, signalée sans date de mesure conservée.
        var vo2max: VO2maxInfo?
        var vo2maxUndated: Double?
        if let enrichmentVO2 = enrichment?.vo2max {
            vo2max = enrichmentVO2
        } else if let baseVO2 = workout.vo2maxMlPerKgMin {
            if let date = workout.vo2maxSampleDate {
                vo2max = VO2maxInfo(valueMlPerKgMin: baseVO2, sampleDate: date, source: "healthkit")
            } else {
                vo2maxUndated = baseVO2
            }
        }
        // Vitesses dérivées distance/temps (calcul documenté, jamais une mesure).
        var avgSpeed: Double?
        if let distance = workout.distanceMeters, distance > 0, workout.duration > 0 {
            avgSpeed = (distance / 1000.0) / (workout.duration / 3600.0)
        }
        var maxSpeed: Double?
        if routePoints.count >= 2 {
            maxSpeed = top_speed_kmh(routePoints)
        }
        var splits: [SessionSplit]?
        if routePoints.count >= 2 {
            splits = compute_imported_splits(workout: workout, routePoints: routePoints, heartRateSamples: heartRateSamples)
        }
        var elevation: ElevationAnalyzer.Report?
        if routePoints.count >= 2 {
            elevation = ElevationAnalyzer.compute(points: routePoints)
        }
        let metrics = enrichment?.runningMetrics
        let power = (metrics?.power ?? workout.powerSamples).filter { $0.value.isFinite && $0.value > 0 }
        let steps = metrics?.totalSteps ?? workout.totalSteps
        let cadence = CadenceCalculator.average_spm(totalSteps: steps, activeSeconds: workout.duration)
        let powerMean = RunningMath.covered_statistics(samples: power, start: workout.startDate, end: workout.endDate,
            pauses: workout.pauseIntervals ?? []).mean ?? positive_mean(power)
        return SessionDetailFacts(
            entryID: "workout-" + workout.id,
            isIworkoutSession: false,
            sourceLabel: workout.sourceName,
            activityTypeName: workout.activityTypeName,
            startDate: workout.startDate,
            isInterrupted: false,
            totalDuration: workout.elapsedDuration,
            activeDuration: workout.recordedEndDate != nil ? workout.duration : nil,
            distanceMeters: workout.distanceMeters,
            avgPaceSecPerKm: workout.avgPaceSecPerKm,
            activeEnergyKcal: workout.activeEnergyKcal,
            bestKilometerPaceSecPerKm: TrackSeries.best_kilometer_pace_sec_per_km(from: routePoints),
            avgSpeedKmh: avgSpeed,
            maxSpeedKmh: maxSpeed,
            minHeartRate: workout.minHeartRate,
            avgHeartRate: workout.avgHeartRate,
            maxHeartRate: workout.maxHeartRate,
            heartRateSamples: heartRateSamples,
            zoneSeconds: zoneSeconds,
            heartRateZones: zones,
            kilometerSplits: splits,
            vo2max: vo2max,
            vo2maxUndatedValue: vo2maxUndated,
            cadenceAvgSpm: cadence,
            cadenceMinSpm: nil,
            stepLengthMeters: positive_mean(metrics?.strideLength ?? workout.strideLengthSamples),
            powerAvgW: powerMean,
            powerMaxW: power.map(\.value).max(),
            elevation: elevation,
            weather: weather,
            weatherOrigin: weatherOrigin,
            trackPoints: routePoints,
            gpsMeanAccuracyMeters: meanAccuracy,
            gpsWorstAccuracyMeters: worstAccuracy,
            groundContactMs: positive_mean(metrics?.groundContactMs ?? workout.groundContactTimeMsSamples),
            verticalOscillationCm: positive_mean(metrics?.verticalOscillationCm ?? workout.verticalOscillationCmSamples)
        )
    }

    private static func positive_mean(_ samples: [MetricSample]) -> Double? {
        RunningMath.mean(samples.map(\.value).filter { $0.isFinite && $0 > 0 })
    }

    /// Observation enregistrée la plus proche du référentiel (nil si aucune).
    public static func closest_recorded_observation(_ snapshots: [WeatherSnapshot], reference: Date) -> WeatherSnapshot? {
        var best: WeatherSnapshot?
        var bestDelta: TimeInterval?
        for snapshot in snapshots {
            let delta = abs(snapshot.observedAt.timeIntervalSince(reference))
            var shouldReplace = true
            if let currentBest = bestDelta {
                shouldReplace = delta < currentBest
            }
            if shouldReplace {
                best = snapshot
                bestDelta = delta
            }
        }
        return best
    }

    /// Splits kilométriques d'une activité importée : calculateur partagé appliqué
    /// à une série de distance synthétisée depuis le tracé (pas de pauses ni pas).
    private static func compute_imported_splits(
        workout: HealthWorkout,
        routePoints: [GPSSample],
        heartRateSamples: [MetricSample]
    ) -> [SessionSplit]? {
        var totalDistance = workout.distanceMeters ?? 0
        if totalDistance <= 0 {
            totalDistance = GPSMath.track_length_meters(routePoints)
        }
        let input = SplitCalculator.Input(
            startDate: workout.startDate,
            endDate: workout.endDate,
            pauses: workout.pauseIntervals ?? [],
            distanceSamples: TrackSeries.cumulative_distance_samples(from: routePoints),
            stepCountSamples: [],
            heartRateSamples: heartRateSamples,
            cadenceSamples: [],
            powerSamples: [],
            gpsPoints: routePoints,
            totalDistanceMeters: totalDistance,
            activeDuration: workout.duration
        )
        let splits = SplitCalculator.compute_kilometer_splits(input)
        var result: [SessionSplit]?
        if splits.count > 0 {
            result = splits
        }
        return result
    }

    /// Vitesse maximale du tracé en km/h (vitesses système cohérentes > 0).
    private static func top_speed_kmh(_ points: [GPSSample]) -> Double? {
        var topMs: Double?
        for point in points {
            if point.speedMs > 0 {
                var isTop = true
                if let current = topMs {
                    isTop = point.speedMs > current
                }
                if isTop {
                    topMs = point.speedMs
                }
            }
        }
        var result: Double?
        if let topMs {
            result = topMs * 3.6
        }
        return result
    }
}
