import Foundation

/// Calcul des segments (splits) d'une séance à partir des séries temporelles réelles.
///
/// Méthode documentée :
/// - Les seuils de distance (1 km, 500 m, 100 m) sont franchis par interpolation linéaire
///   entre les deux échantillons de distance cumulée adjacents au seuil.
/// - La durée d'un segment est la différence des instants de franchissement ; la durée
///   active exclut l'overlap avec les pauses.
/// - L'allure utilise le temps actif ; la vitesse aussi. Le temps écoulé est conservé à part.
/// - Les métriques instantanées (FC, cadence, puissance) sont moyennées sur les échantillons
///   dont l'horodatage tombe dans l'intervalle du segment.
/// - Le dénivelé par segment applique un deadband de 2 m au bruit altimétrique GPS.
public enum SplitCalculator {

    /// Version de la formule (conservée dans chaque rapport pour traçabilité).
    public static let formulaVersion = 1

    /// Densité minimale d'échantillons de distance pour autoriser les splits de 100 m
    /// (un échantillon tous les ~50 m ou moins).
    public static let minSamplesPerKmForHundredMeters = 20.0

    /// Deadband altimétrique en mètres : les variations inférieures sont considérées comme du bruit.
    public static let elevationDeadbandMeters = 2.0

    /// Durée maximale entre deux échantillons pour qu'un point de franchissement soit « fiable ».
    public static let maxBoundaryGapSeconds: TimeInterval = 30
    /// Au-delà de cette valeur, la fiabilité du point de franchissement passe à « moyenne ».
    public static let lowBoundaryGapSeconds: TimeInterval = 60

    /// Données nécessaires au calcul des segments (toutes séries optionnelles).
    public struct Input: Sendable {
        public let startDate: Date
        public let endDate: Date
        public let pauses: [PauseInterval]
        /// Distance cumulée (m) horodatée, croissante (échantillons système).
        public let distanceSamples: [MetricSample]
        /// Nombre de pas cumulés horodaté (nil si indisponible).
        public let stepCountSamples: [MetricSample]
        public let heartRateSamples: [MetricSample]
        public let cadenceSamples: [MetricSample]
        public let powerSamples: [MetricSample]
        public let gpsPoints: [GPSSample]
        public let totalDistanceMeters: Double
        public let activeDuration: TimeInterval

        public init(
            startDate: Date,
            endDate: Date,
            pauses: [PauseInterval],
            distanceSamples: [MetricSample],
            stepCountSamples: [MetricSample],
            heartRateSamples: [MetricSample],
            cadenceSamples: [MetricSample],
            powerSamples: [MetricSample],
            gpsPoints: [GPSSample],
            totalDistanceMeters: Double,
            activeDuration: TimeInterval
        ) {
            self.startDate = startDate
            self.endDate = endDate
            self.pauses = pauses
            self.distanceSamples = distanceSamples
            self.stepCountSamples = stepCountSamples
            self.heartRateSamples = heartRateSamples
            self.cadenceSamples = cadenceSamples
            self.powerSamples = powerSamples
            self.gpsPoints = gpsPoints
            self.totalDistanceMeters = totalDistanceMeters
            self.activeDuration = activeDuration
        }
    }

    /// Calcule les splits kilométriques (et la fraction finale) d'une séance.
    /// Renvoie une liste vide si la série de distance est insuffisante (< 2 points ou < 100 m).
    public static func compute_kilometer_splits(_ input: Input) -> [SessionSplit] {
        compute_fixed_splits(input, stepMeters: 1000)
    }

    /// Splits de 500 m.
    public static func compute_half_kilometer_splits(_ input: Input) -> [SessionSplit] {
        compute_fixed_splits(input, stepMeters: 500)
    }

    /// Splits de 100 m, uniquement si la densité des échantillons de distance le justifie ;
    /// sinon renvoie une liste vide (la granularité n'est pas atteignable sans inventer).
    public static func compute_hundred_meter_splits(_ input: Input) -> [SessionSplit] {
        var result: [SessionSplit] = []
        if let kilometers = meters_to_kilometers(input.totalDistanceMeters), kilometers > 0 {
            let density = Double(sanitized_distance_series(input.distanceSamples).count) / kilometers
            if density >= minSamplesPerKmForHundredMeters {
                result = compute_fixed_splits(input, stepMeters: 100)
            }
        }
        return result
    }

    /// Un segment par bloc actif (entre pause/reprise), avec distance et métriques du bloc.
    public static func compute_active_block_splits(_ input: Input) -> [SessionSplit] {
        var result: [SessionSplit] = []
        let blocks = active_intervals(start: input.startDate, end: input.endDate, pauses: input.pauses)
        for (index, block) in blocks.enumerated() {
            if block.1.timeIntervalSince(block.0) <= 0 {
                continue
            }
            let split = make_split(
                index: index + 1,
                kind: .activeBlock,
                startWall: block.0,
                endWall: block.1,
                distanceStartM: nil,
                distanceEndM: nil,
                input: input
            )
            if let split {
                result.append(split)
            }
        }
        return result
    }

    // MARK: - Calcul des tranches fixes

    private static func compute_fixed_splits(_ input: Input, stepMeters: Double) -> [SessionSplit] {
        var result: [SessionSplit] = []
        let series = sanitized_distance_series(input.distanceSamples)
        if series.count < 2 || input.totalDistanceMeters < stepMeters / 2 {
            return result
        }
        let kind = kind_for_step(stepMeters)
        // Défense en profondeur : si la série effective dépasse la distance déclarée
        /// (condensés, tracé plus long), les seuils suivent la série — jamais l'inverse.
        var total = input.totalDistanceMeters
        if let seriesEnd = series.last?.value, seriesEnd > total {
            total = seriesEnd
        }
        // Instants de franchissement des seuils complets (stepMeters, 2×stepMeters, …).
        var crossings: [(distance: Double, date: Date, gapSeconds: TimeInterval)] = []
        var threshold = stepMeters
        while threshold < total {
            if let crossing = crossing_info(series, threshold: threshold) {
                crossings.append(crossing)
            }
            threshold += stepMeters
        }
        // Chaque tranche va du franchissement précédent (ou départ) au franchissement suivant.
        var previousDate = series.first!.timestamp
        var previousDistance = 0.0
        var index = 0
        for crossing in crossings {
            index += 1
            let split = make_bounded_split(
                index: index,
                kind: kind,
                startWall: previousDate,
                endWall: crossing.date,
                boundaryGapSeconds: crossing.gapSeconds,
                distanceStartM: previousDistance,
                distanceEndM: crossing.distance,
                input: input
            )
            if let split {
                result.append(split)
            }
            previousDate = crossing.date
            previousDistance = crossing.distance
        }
        // Fraction finale après le dernier seuil complet (si elle a une longueur notable).
        if total - previousDistance >= stepMeters / 10 {
            index += 1
            let finalDate = series.last!.timestamp
            let finalGap = finalGapSeconds(series, lastCrossingDistance: previousDistance)
            let split = make_bounded_split(
                index: index,
                kind: .finalPartial,
                startWall: previousDate,
                endWall: finalDate,
                boundaryGapSeconds: finalGap,
                distanceStartM: previousDistance,
                distanceEndM: total,
                input: input
            )
            if let split {
                result.append(split)
            }
        }
        return result
    }

    private static func kind_for_step(_ stepMeters: Double) -> SplitKind {
        var result: SplitKind = .kilometer
        if stepMeters == 500 {
            result = .halfKilometer
        } else if stepMeters == 100 {
            result = .hundredMeter
        }
        return result
    }

    // MARK: - Interpolation des franchissements

    /// Série de distance non décroissante : les recules sont ignorées, les plateaux
    /// (ex. pause) conservent leurs bornes temporelles pour une interpolation fidèle.
    private static func sanitized_distance_series(_ samples: [MetricSample]) -> [MetricSample] {
        var result: [MetricSample] = []
        for sample in samples {
            if let last = result.last {
                if sample.value > last.value {
                    result.append(sample)
                } else if sample.value == last.value && sample.timestamp > last.timestamp {
                    // Plateau : la borne temporelle suivante est conservée (distance constante).
                    result.append(sample)
                }
            } else {
                result.append(sample)
            }
        }
        return result
    }

    /// Instant interpolé auquel la distance cumulée franchit `threshold`,
    /// avec l'écart temporel entre les deux échantillons encadrants (qualité de l'interpolation).
    private static func crossing_info(_ series: [MetricSample], threshold: Double) -> (distance: Double, date: Date, gapSeconds: TimeInterval)? {
        var result: (distance: Double, date: Date, gapSeconds: TimeInterval)?
        let count = series.count
        if count >= 2 {
            var i = 0
            while i + 1 < count {
                let lower = series[i]
                let upper = series[i + 1]
                if lower.value < threshold && upper.value >= threshold {
                    let date = interpolate_date(lower: lower, upper: upper, at: threshold)
                    let gap = upper.timestamp.timeIntervalSince(lower.timestamp)
                    result = (threshold, date, gap)
                    break
                }
                i += 1
            }
        }
        return result
    }

    /// Interpolation linéaire de l'instant où la valeur cumulée atteint `at`.
    private static func interpolate_date(lower: MetricSample, upper: MetricSample, at value: Double) -> Date {
        var result = upper.timestamp
        let span = upper.value - lower.value
        if span > 0 {
            let fraction = (value - lower.value) / span
            let interval = upper.timestamp.timeIntervalSince(lower.timestamp)
            result = lower.timestamp.addingTimeInterval(interval * fraction)
        }
        return result
    }

    /// Écart entre le dernier seuil complet et la fin de la série (fiabilité de la fraction finale).
    private static func finalGapSeconds(_ series: [MetricSample], lastCrossingDistance: Double) -> TimeInterval {
        var result: TimeInterval = 0
        let count = series.count
        if count >= 2 {
            var i = 0
            while i + 1 < count {
                let lower = series[i]
                let upper = series[i + 1]
                if lower.value < lastCrossingDistance && upper.value >= lastCrossingDistance {
                    result = upper.timestamp.timeIntervalSince(lower.timestamp)
                    break
                }
                i += 1
            }
        }
        return result
    }

    // MARK: - Assemblage d'un segment

    /// Segment borné par deux instants connus (franchissements interpolés).
    private static func make_bounded_split(
        index: Int,
        kind: SplitKind,
        startWall: Date,
        endWall: Date,
        boundaryGapSeconds: TimeInterval,
        distanceStartM: Double,
        distanceEndM: Double,
        input: Input
    ) -> SessionSplit? {
        var result: SessionSplit?
        let elapsed = max(0, endWall.timeIntervalSince(startWall))
        let active = overlap_seconds(with: startWall, endWall: endWall, input: input)
        let distance = max(0, distanceEndM - distanceStartM)
        if distance > 0 && elapsed > 0 {
            let pace = RunningMath.pace_sec_per_km(active_seconds: active, distance_meters: distance)
            let speed = RunningMath.speed_kmh(distance_meters: distance, seconds: active)
            let hr = average_in_range(input.heartRateSamples, from: startWall, to: endWall)
            let cadence = average_in_range(input.cadenceSamples, from: startWall, to: endWall)
            let power = average_in_range(input.powerSamples, from: startWall, to: endWall)
            let steps = interpolated_steps(from: startWall, to: endWall, input: input)
            var stepLength: Double?
            if let steps, steps > 0 {
                stepLength = distance / steps
            }
            let elevation = elevation_in_range(from: startWall, to: endWall, points: input.gpsPoints)
            let reliability = reliability(boundaryGapSeconds: boundaryGapSeconds, heartRateCoverage: hr.coverage)
            let trace = MetricTrace(
                source: .calculated,
                reliability: reliability,
                sampleCount: hr.sampleCount,
                coveredSeconds: active,
                formulaVersion: Self.formulaVersion,
                limitations: reliability == .high ? nil : "Interpolation de franchissement sur intervalle large"
            )
            result = SessionSplit(
                index: index,
                kind: kind,
                distanceStartM: distanceStartM,
                distanceEndM: distanceEndM,
                distanceM: distance,
                startWall: startWall,
                endWall: endWall,
                elapsedSeconds: elapsed,
                activeSeconds: active,
                paceSecPerKm: pace,
                speedKmh: speed,
                avgHeartRate: hr.value,
                minHeartRate: hr.minValue,
                maxHeartRate: hr.maxValue,
                avgCadence: cadence.value,
                steps: steps,
                avgStepLengthM: stepLength,
                avgPowerW: power.value,
                elevationGainM: elevation?.gain,
                elevationLossM: elevation?.loss,
                trace: trace
            )
        }
        return result
    }

    /// Segment borné par deux instants, distance non bornée (bloc actif) : la distance
    /// est interpolée sur la série de distance aux bornes temporelles.
    private static func make_split(
        index: Int,
        kind: SplitKind,
        startWall: Date,
        endWall: Date,
        distanceStartM: Double?,
        distanceEndM: Double?,
        input: Input
    ) -> SessionSplit? {
        var result: SessionSplit?
        let series = sanitized_distance_series(input.distanceSamples)
        var startDistance = distanceStartM ?? distance_at_time(startWall, series: series)
        var endDistance = distanceEndM ?? distance_at_time(endWall, series: series)
        if endDistance < startDistance {
            let swapped = startDistance
            startDistance = endDistance
            endDistance = swapped
        }
        let elapsed = max(0, endWall.timeIntervalSince(startWall))
        let active = overlap_seconds(with: startWall, endWall: endWall, input: input)
        let distance = max(0, endDistance - startDistance)
        if elapsed > 0 && distance > 0 {
            let pace = RunningMath.pace_sec_per_km(active_seconds: active, distance_meters: distance)
            let speed = RunningMath.speed_kmh(distance_meters: distance, seconds: active)
            let hr = average_in_range(input.heartRateSamples, from: startWall, to: endWall)
            let cadence = average_in_range(input.cadenceSamples, from: startWall, to: endWall)
            let power = average_in_range(input.powerSamples, from: startWall, to: endWall)
            let steps = interpolated_steps(from: startWall, to: endWall, input: input)
            var stepLength: Double?
            if let steps, steps > 0 {
                stepLength = distance / steps
            }
            let elevation = elevation_in_range(from: startWall, to: endWall, points: input.gpsPoints)
            let trace = MetricTrace(
                source: .calculated,
                reliability: .medium,
                sampleCount: hr.sampleCount,
                coveredSeconds: active,
                formulaVersion: Self.formulaVersion,
                limitations: "Distance interpolée sur les bornes temporelles du bloc actif"
            )
            result = SessionSplit(
                index: index,
                kind: kind,
                distanceStartM: startDistance,
                distanceEndM: endDistance,
                distanceM: distance,
                startWall: startWall,
                endWall: endWall,
                elapsedSeconds: elapsed,
                activeSeconds: active,
                paceSecPerKm: pace,
                speedKmh: speed,
                avgHeartRate: hr.value,
                minHeartRate: hr.minValue,
                maxHeartRate: hr.maxValue,
                avgCadence: cadence.value,
                steps: steps,
                avgStepLengthM: stepLength,
                avgPowerW: power.value,
                elevationGainM: elevation?.gain,
                elevationLossM: elevation?.loss,
                trace: trace
            )
        }
        return result
    }

    // MARK: - Agrégats sur intervalle temporel

    /// Moyenne / min / max / couverture d'une série sur [from, to[.
    private struct RangeStats {
        let value: Double?
        let minValue: Double?
        let maxValue: Double?
        let sampleCount: Int
        /// Fraction de l'intervalle couverte par des échantillons valides (0...1).
        let coverage: Double
    }

    private static func average_in_range(_ samples: [MetricSample], from: Date, to: Date) -> RangeStats {
        var sum = 0.0
        var count = 0
        var minValue: Double?
        var maxValue: Double?
        var firstTimestamp: Date?
        var lastTimestamp: Date?
        for sample in samples {
            if sample.timestamp >= from && sample.timestamp < to {
                sum += sample.value
                count += 1
                if let currentMin = minValue {
                    if sample.value < currentMin {
                        minValue = sample.value
                    }
                } else {
                    minValue = sample.value
                }
                if let currentMax = maxValue {
                    if sample.value > currentMax {
                        maxValue = sample.value
                    }
                } else {
                    maxValue = sample.value
                }
                if firstTimestamp == nil {
                    firstTimestamp = sample.timestamp
                }
                lastTimestamp = sample.timestamp
            }
        }
        var coverage = 0.0
        let interval = max(0, to.timeIntervalSince(from))
        if interval > 0, count >= 2, let firstTimestamp, let lastTimestamp {
            let covered = lastTimestamp.timeIntervalSince(firstTimestamp)
            coverage = min(1, covered / interval)
        }
        var mean: Double?
        if count > 0 {
            mean = sum / Double(count)
        }
        return RangeStats(value: mean, minValue: minValue, maxValue: maxValue, sampleCount: count, coverage: coverage)
    }

    /// Nombre de pas interpolé entre deux instants (série de pas cumulés).
    private static func interpolated_steps(from: Date, to: Date, input: Input) -> Double? {
        var result: Double?
        let series = input.stepCountSamples
        if series.count >= 2 {
            let startValue = value_at_time(from, series: series)
            let endValue = value_at_time(to, series: series)
            if let startValue, let endValue {
                let delta = endValue - startValue
                if delta > 0 {
                    result = delta
                }
            }
        }
        return result
    }

    /// Valeur interpolée d'une série cumulative croissante à un instant donné
    /// (nil si l'instant est hors de la portée temporelle de la série).
    private static func value_at_time(_ time: Date, series: [MetricSample]) -> Double? {
        var result: Double?
        let count = series.count
        if count >= 1 {
            if time <= series.first!.timestamp {
                result = series.first!.value
            } else if time >= series[count - 1].timestamp {
                result = series[count - 1].value
            } else {
                var i = 0
                while i + 1 < count {
                    let lower = series[i]
                    let upper = series[i + 1]
                    if time >= lower.timestamp && time <= upper.timestamp {
                        let span = upper.timestamp.timeIntervalSince(lower.timestamp)
                        if span > 0 {
                            let fraction = time.timeIntervalSince(lower.timestamp) / span
                            result = lower.value + (upper.value - lower.value) * fraction
                        } else {
                            result = upper.value
                        }
                        break
                    }
                    i += 1
                }
            }
        }
        return result
    }

    private static func distance_at_time(_ time: Date, series: [MetricSample]) -> Double {
        value_at_time(time, series: series) ?? 0
    }

    /// Dénivelé positif/négatif des points GPS dans [from, to[, avec deadband anti-bruit.
    private static func elevation_in_range(from: Date, to: Date, points: [GPSSample]) -> (gain: Double, loss: Double)? {
        var result: (gain: Double, loss: Double)?
        let relevant = points.filter { $0.timestamp >= from && $0.timestamp < to }
        if relevant.count >= 2 {
            var gain = 0.0
            var loss = 0.0
            var reference = relevant.first!.altitude
            for index in 1..<relevant.count {
                let altitude = relevant[index].altitude
                if altitude > reference + Self.elevationDeadbandMeters {
                    gain += altitude - reference
                    reference = altitude
                } else if altitude < reference - Self.elevationDeadbandMeters {
                    loss += reference - altitude
                    reference = altitude
                }
            }
            result = (gain, loss)
        }
        return result
    }

    // MARK: - Temps actif et fiabilité

    /// Intervalles actifs (séance sans les pauses), triés et bornés à [start, end].
    public static func active_intervals(start: Date, end: Date, pauses: [PauseInterval]) -> [(Date, Date)] {
        guard end > start else { return [] }
        var result: [(Date, Date)] = []
        let sorted = pauses.sorted { $0.start < $1.start }
        var cursor = start
        for pause in sorted {
            // Seules les pauses qui prolongent le curseur (début ou fin après lui) agissent ;
            // les pauses entièrement dans le passé laissent le curseur inchangé.
            let pauseStart = max(pause.start, cursor)
            let pauseEnd = min(pause.end, end)
            if pauseEnd > pauseStart {
                if pauseStart > cursor {
                    result.append((cursor, pauseStart))
                }
                cursor = pauseEnd
            }
        }
        if cursor < end {
            result.append((cursor, end))
        }
        return result
    }

    /// Somme des secondes actives dans [startWall, endWall].
    private static func overlap_seconds(with startWall: Date, endWall: Date, input: Input) -> TimeInterval {
        var total: TimeInterval = 0
        let blocks = active_intervals(start: input.startDate, end: input.endDate, pauses: input.pauses)
        for block in blocks {
            let overlapStart = max(startWall, block.0)
            let overlapEnd = min(endWall, block.1)
            if overlapEnd > overlapStart {
                total += overlapEnd.timeIntervalSince(overlapStart)
            }
        }
        return total
    }

    /// Fiabilité d'un point de franchissement selon l'écart entre les échantillons encadrants.
    private static func reliability(boundaryGapSeconds: TimeInterval, heartRateCoverage: Double) -> MetricReliability {
        var result: MetricReliability = .low
        if boundaryGapSeconds <= maxBoundaryGapSeconds {
            if heartRateCoverage >= 0.8 {
                result = .high
            } else {
                result = .medium
            }
        } else if boundaryGapSeconds <= lowBoundaryGapSeconds {
            result = .medium
        }
        return result
    }

    private static func meters_to_kilometers(_ meters: Double) -> Double? {
        var result: Double?
        if meters > 0 {
            result = meters / 1000.0
        }
        return result
    }
}
