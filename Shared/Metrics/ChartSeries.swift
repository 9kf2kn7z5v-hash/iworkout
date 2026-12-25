import Foundation

/// Statistiques min/moyenne/max d'une série, calculées sur les données sources
/// complètes (avant toute décimation graphique).
public struct ChartSeriesStats: Sendable {
    public let min: Double
    public let mean: Double
    public let max: Double

    public init(min: Double, mean: Double, max: Double) {
        self.min = min
        self.mean = mean
        self.max = max
    }
}

/// Point préparé pour un graphique (pré-agrégé hors du thread principal au besoin).
public struct ChartSeriesPoint: Sendable {
    public let id: Int
    public let timestamp: Date
    /// Distance cumulée en km (nil si la série de distance est indisponible).
    public let km: Double?
    public let value: Double

    public init(id: Int, timestamp: Date, km: Double?, value: Double) {
        self.id = id
        self.timestamp = timestamp
        self.km = km
        self.value = value
    }
}

/// Données de graphique préparées depuis une séance : points décimés si très
/// longues (sans altérer les données originales enregistrées) et statistiques
/// min/moyenne/max calculées sur les séries sources complètes, avant décimation.
public struct SessionChartData: Sendable {
    public let heartRatePoints: [ChartSeriesPoint]
    public let heartRateStats: ChartSeriesStats?
    public let pacePoints: [ChartSeriesPoint]
    public let paceStats: ChartSeriesStats?
    public let cadencePoints: [ChartSeriesPoint]
    public let cadenceStats: ChartSeriesStats?
    public let powerPoints: [ChartSeriesPoint]
    public let powerStats: ChartSeriesStats?
    // IW-UI-01-C02 : séries réellement lues dans HealthKit (vides si non fournies).
    /// Vitesse de course instantanée (m/s), type runningSpeed.
    public let speedPoints: [ChartSeriesPoint]
    public let speedStats: ChartSeriesStats?
    /// Longueur de pas (m), type runningStrideLength.
    public let strideLengthPoints: [ChartSeriesPoint]
    public let strideLengthStats: ChartSeriesStats?
    /// Temps de contact au sol (ms), type runningGroundContactTime.
    public let groundContactMsPoints: [ChartSeriesPoint]
    public let groundContactMsStats: ChartSeriesStats?
    /// Oscillation verticale (cm), type runningVerticalOscillation.
    public let verticalOscillationCmPoints: [ChartSeriesPoint]
    public let verticalOscillationCmStats: ChartSeriesStats?
    /// Nombre de pas CUMULÉ horodaté, type stepCount.
    public let stepCountPoints: [ChartSeriesPoint]
    public let stepCountStats: ChartSeriesStats?
    /// Profil altimétrique décimé (distance parcourue en km, altitude en m).
    public let elevationPoints: [ChartSeriesPoint]
    public let elevationStats: ChartSeriesStats?
    public let hasDistanceSamples: Bool
    /// Série de distance suivie (enregistrée ou dérivée du tracé GPS) : sert à
    /// construire le KMLookup des séries résolues à la volée (allure/vitesse).
    public let distanceSeries: [MetricSample]
    /// Distance totale réelle en km (dernière valeur de la série système) :
    /// borne haute du domaine d'abscisse « Distance » des graphiques communs.
    public let totalDistanceKm: Double
    /// Durée totale de la séance en secondes (horloge murale début → fin) :
    /// borne basse du domaine d'abscisse « Temps ».
    public let totalElapsedSeconds: TimeInterval

    /// La série de distance suit l'analyse (enregistrée ou dérivée du tracé GPS pour
    /// les séances antérieures au schéma v2) ; sans analyse, la série brute de la séance.
    public static func build(session: RunningSession, analysis: SessionAnalysis?) -> SessionChartData {
        build(session: session, distanceSeries: analysis?.distanceSamples ?? session.distanceSamples)
    }

    public static func build(session: RunningSession, distanceSeries: [MetricSample]) -> SessionChartData {
        let kmLookup = KMLookup(series: distanceSeries)
        let elevations = session.gpsPoints.filter(\.hasValidAltitude).map { $0.altitude }
        let paceSeries = effective_pace_series(session)
        // IW-UI-01-C04 §8 : la courbe de cadence est dérivée par fenêtres de
        // 60 s depuis les pas cumulés (pas/minute réels, pauses interrompues,
        // aucun pic par division sur intervalle court). Les échantillons bruts
        // du moteur restent conservés en série de repli.
        let cadenceSeries = cadence_source_series(session)
        // Bornes réelles des domaines d'abscisse communs (jamais inventées).
        let declaredKm = session.distanceMeters / 1000
        let lastKm = (distanceSeries.last?.value ?? 0) / 1000
        let totalKm = declaredKm.isFinite && declaredKm > 0 ? declaredKm : max(0, lastKm)
        // Ces mesures sont strictement positives dans leurs unités canoniques.
        let stride = session.strideLengthSamples.filter { $0.value.isFinite && $0.value > 0 }
        let contact = session.groundContactTimeMsSamples.filter { $0.value.isFinite && $0.value > 0 }
        let oscillation = session.verticalOscillationCmSamples.filter { $0.value.isFinite && $0.value > 0 }
        let elapsedSeconds = max(0, session.endDate.timeIntervalSince(session.startDate))
        return SessionChartData(
            heartRatePoints: prepare(session.heartRateSamples, kmLookup: kmLookup),
            heartRateStats: heart_rate_stats(session),
            pacePoints: prepare(paceSeries, kmLookup: kmLookup),
            paceStats: stats(of: paceSeries.map { $0.value }),
            cadencePoints: prepare(cadenceSeries, kmLookup: kmLookup),
            cadenceStats: cadence_stats(session, samples: cadenceSeries),
            powerPoints: prepare(session.powerSamples.filter { $0.value.isFinite && $0.value >= 0 }, kmLookup: kmLookup),
            powerStats: power_stats(session),
            speedPoints: prepare(session.runningSpeedSamples, kmLookup: kmLookup),
            speedStats: stats(of: session.runningSpeedSamples.map { $0.value }),
            strideLengthPoints: prepare(stride, kmLookup: kmLookup),
            strideLengthStats: stats(of: stride.map { $0.value }),
            groundContactMsPoints: prepare(contact, kmLookup: kmLookup),
            groundContactMsStats: stats(of: contact.map { $0.value }),
            verticalOscillationCmPoints: prepare(oscillation, kmLookup: kmLookup),
            verticalOscillationCmStats: stats(of: oscillation.map { $0.value }),
            stepCountPoints: prepare(session.stepCountSamples, kmLookup: kmLookup),
            stepCountStats: stats(of: session.stepCountSamples.map { $0.value }),
            elevationPoints: prepare_elevation(session),
            elevationStats: stats(of: elevations),
            hasDistanceSamples: distance_axis_is_usable(distanceSeries, start: session.startDate, end: session.endDate)
                && (declaredKm <= 0 || lastKm >= declaredKm * 0.95),
            distanceSeries: distanceSeries,
            totalDistanceKm: totalKm,
            totalElapsedSeconds: elapsedSeconds
        )
    }

    /// L'axe distance exige une couverture temporelle suffisante. Quelques
    /// totaux HealthKit espacés ne permettent pas de placer les autres mesures.
    public static func distance_axis_is_usable(_ samples: [MetricSample], start: Date, end: Date) -> Bool {
        let series = SessionRecords.normalized_distance_series(samples)
        let duration = end.timeIntervalSince(start)
        guard duration > 0, let first = series.first, let last = series.last,
              series.count >= 2, last.value > first.value,
              first.timestamp.timeIntervalSince(start) <= 90,
              end.timeIntervalSince(last.timestamp) <= 90 else { return false }
        var covered = 0.0
        for index in 1..<series.count {
            let lower = max(start, series[index - 1].timestamp)
            let upper = min(end, series[index].timestamp)
            let span = series[index].timestamp.timeIntervalSince(series[index - 1].timestamp)
            if span > 0 && span <= 90 {
                covered += max(0, upper.timeIntervalSince(lower))
            }
        }
        return covered / duration >= 0.9
    }

    private static func cadence_stats(_ session: RunningSession, samples: [MetricSample]) -> ChartSeriesStats? {
        guard let raw = stats(of: samples.map(\.value)) else { return nil }
        let average = CadenceCalculator.average_spm(totalSteps: session.totalSteps, activeSeconds: session.activeDuration)
        return ChartSeriesStats(min: raw.min, mean: average ?? raw.mean, max: raw.max)
    }

    private static func heart_rate_stats(_ session: RunningSession) -> ChartSeriesStats? {
        guard let raw = stats(of: session.heartRateSamples.map(\.value)) else { return nil }
        if let mean = session.avgHeartRate, mean.isFinite, mean > 0 {
            return ChartSeriesStats(min: raw.min, mean: mean, max: raw.max)
        }
        return raw
    }

    private static func power_stats(_ session: RunningSession) -> ChartSeriesStats? {
        let samples = session.powerSamples.filter { sample in
            sample.value.isFinite && sample.value >= 0 && sample.timestamp >= session.startDate && sample.timestamp <= session.endDate
                && !session.pauses.contains { pause in pause.start <= sample.timestamp && sample.timestamp < pause.end }
        }
        guard let raw = stats(of: samples.map(\.value)) else { return nil }
        let mean = RunningMath.covered_statistics(samples: samples, start: session.startDate,
            end: session.endDate, pauses: session.pauses).mean ?? raw.mean
        return ChartSeriesStats(min: raw.min, mean: mean, max: raw.max)
    }

    public static func effective_pace_series(_ session: RunningSession) -> [MetricSample] {
        if session.sourceDevice == HealthWorkoutImporter.sourceDevice {
            let measured = PaceSpeedSeries.convert_speed_to_pace_sec_per_km(session.runningSpeedSamples)
            if !measured.isEmpty { return measured }
            let gps = TrackSeries.pace_samples(from: session.gpsPoints)
            if !gps.isEmpty { return gps }
            let distance = DistanceSeriesResolver.resolve(session).samples
            if distance_axis_is_usable(distance, start: session.startDate, end: session.endDate) {
                let derived = TrackSeries.distance_pace_samples(distance, pauses: session.pauses)
                if !derived.isEmpty { return derived }
            }
            return session.paceSamples.filter { $0.value.isFinite && $0.value > 0 }
        }
        return session.paceSamples.filter { $0.value.isFinite && $0.value > 0 }
    }

    /// Série source de la cadence affichée (IW-UI-01-C04 §8) : fenêtres de 60 s
    /// sur les pas cumulés quand ils existent (source canonique, commune aux
    /// séances enregistrées et importées) ; sinon repli sur les échantillons
    /// bruts du moteur (séances antérieures sans série de pas).
    public static func cadence_source_series(_ session: RunningSession) -> [MetricSample] {
        var result: [MetricSample] = []
        if session.stepCountSamples.count >= 2 {
            result = SampleSeriesMath.cadence_series_windowed(session.stepCountSamples, sessionStart: session.startDate, pauses: session.pauses)
        } else if session.sourceDevice != HealthWorkoutImporter.sourceDevice && !session.cadenceSamples.isEmpty {
            result = session.cadenceSamples.filter { $0.value.isFinite && $0.value > 0 && $0.value <= 300 }
        }
        return result
    }

    /// Statistiques sur la série complète (nil si vide) — jamais sur le sous-ensemble décimé.
    private static func stats(of values: [Double]) -> ChartSeriesStats? {
        let values = values.filter(\.isFinite)
        var result: ChartSeriesStats?
        if values.count > 0 {
            let total = values.reduce(0, +)
            result = ChartSeriesStats(min: values.min()!, mean: total / Double(values.count), max: values.max()!)
        }
        return result
    }

    /// Décime à moins de 1000 points par pas constant (la donnée brute reste intacte).
    private static func prepare(_ samples: [MetricSample], kmLookup: KMLookup) -> [ChartSeriesPoint] {
        let step = max(1, samples.count / 1000)
        var result: [ChartSeriesPoint] = []
        var index = 0
        while index < samples.count {
            if index % step == 0 {
                let sample = samples[index]
                let km = kmLookup.km(at: sample.timestamp)
                result.append(ChartSeriesPoint(id: index, timestamp: sample.timestamp, km: km, value: sample.value))
            }
            index += 1
        }
        return result
    }

    /// Altitude des points GPS validés, décimée ; la distance suit le tracé GPS.
    private static func prepare_elevation(_ session: RunningSession) -> [ChartSeriesPoint] {
        let points = TrackSeries.normalized_points(session.gpsPoints)
        let step = max(1, points.count / 600)
        var result: [ChartSeriesPoint] = []
        var cumulativeMeters = 0.0
        var previous: GPSSample?
        for (index, point) in points.enumerated() {
            if let previous {
                cumulativeMeters += RunningMath.haversine_meters(
                    from_lat: previous.latitude,
                    from_lon: previous.longitude,
                    to_lat: point.latitude,
                    to_lon: point.longitude
                )
            }
            if index % step == 0, point.hasValidAltitude {
                result.append(ChartSeriesPoint(
                    id: index,
                    timestamp: point.timestamp,
                    km: cumulativeMeters / 1000.0,
                    value: point.altitude
                ))
            }
            previous = point
        }
        return result
    }
}

/// Interpolation de la distance cumulée (m) à un instant, sur la série système.
public struct KMLookup: Sendable {
    private let series: [MetricSample]

    public init(series: [MetricSample]) {
        self.series = SessionRecords.normalized_distance_series(series)
    }

    public func km(at date: Date) -> Double? {
        var result: Double?
        let count = series.count
        if count >= 2 {
            var meters: Double?
            if date < series.first!.timestamp || date > series[count - 1].timestamp {
                return nil
            } else if date == series.first!.timestamp {
                meters = series.first!.value
            } else if date == series[count - 1].timestamp {
                meters = series[count - 1].value
            } else {
                var low = 0
                var high = count - 1
                while high - low > 1 {
                    let mid = low + (high - low) / 2
                    if series[mid].timestamp <= date { low = mid } else { high = mid }
                }
                let lower = series[low]
                let upper = series[high]
                let span = upper.timestamp.timeIntervalSince(lower.timestamp)
                if date == lower.timestamp {
                    meters = lower.value
                } else if date == upper.timestamp {
                    meters = upper.value
                } else if span > 0 && span <= 90 {
                    let fraction = date.timeIntervalSince(lower.timestamp) / span
                    meters = lower.value + (upper.value - lower.value) * fraction
                }
            }
            if let meters {
                result = meters / 1000.0
            }
        }
        return result
    }
}
