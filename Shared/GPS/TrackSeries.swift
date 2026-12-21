import Foundation

/// Allures des deux moitiés d'une activité, calculées par distance depuis le tracé.
public struct HalfPaceSplit: Codable, Hashable, Sendable {
    /// Allure de la première moitié, en s/km.
    public let firstHalfPaceSecPerKm: Double
    /// Allure de la deuxième moitié, en s/km.
    public let secondHalfPaceSecPerKm: Double

    public init(firstHalfPaceSecPerKm: Double, secondHalfPaceSecPerKm: Double) {
        self.firstHalfPaceSecPerKm = firstHalfPaceSecPerKm
        self.secondHalfPaceSecPerKm = secondHalfPaceSecPerKm
    }

    /// Écart d'allure entre les deux moitiés, en s/km (2e moitié − 1re moitié).
    /// Positif si la deuxième moitié est plus lente, négatif si elle est plus rapide.
    public var splitSecPerKm: Double {
        secondHalfPaceSecPerKm - firstHalfPaceSecPerKm
    }

    /// Écart relatif de la deuxième moitié par rapport à la première, en % (nil si 1re moitié nulle).
    public var splitPercent: Double? {
        var result: Double?
        if firstHalfPaceSecPerKm > 0 {
            result = splitSecPerKm / firstHalfPaceSecPerKm * 100.0
        }
        return result
    }
}

/// Séries temporelles dérivées d'un tracé GPS, pour les graphiques du détail
/// (mêmes grandeurs que l'app Fitness : allure, altitude, distance, précision).
public enum TrackSeries {

    /// Points valides dans l'ordre temporel, sans horodatage dupliqué.
    /// En cas de doublon on conserve la meilleure précision horizontale.
    public static func normalized_points(_ points: [GPSSample]) -> [GPSSample] {
        let valid = points.filter { $0.hasValidCoordinate && $0.timestamp.timeIntervalSinceReferenceDate.isFinite }
        let sorted = valid.sorted {
            if $0.timestamp == $1.timestamp {
                let left = $0.horizontalAccuracy > 0 ? $0.horizontalAccuracy : Double.infinity
                let right = $1.horizontalAccuracy > 0 ? $1.horizontalAccuracy : Double.infinity
                return left < right
            }
            return $0.timestamp < $1.timestamp
        }
        var result: [GPSSample] = []
        for point in sorted where result.last?.timestamp != point.timestamp {
            result.append(point)
        }
        return result
    }

    /// Allure en s/km à chaque point ayant une vitesse positive.
    public static func pace_samples(from points: [GPSSample]) -> [MetricSample] {
        var samples: [MetricSample] = []
        for point in normalized_points(points) {
            if point.speedMs.isFinite, point.speedMs > 0, (1000.0 / point.speedMs).isFinite {
                let pace = 1000.0 / point.speedMs
                samples.append(MetricSample(timestamp: point.timestamp, value: pace))
            }
        }
        return samples
    }

    /// Allure sur la distance cumulée horodatée. La vitesse GPS instantanée
    /// peut être absente ou bruitée même lorsque le parcours est exploitable.
    public static func distance_pace_samples(_ samples: [MetricSample], pauses: [PauseInterval] = []) -> [MetricSample] {
        let sorted = samples.filter {
            $0.value.isFinite && $0.value >= 0 && $0.timestamp.timeIntervalSinceReferenceDate.isFinite
        }.sorted { $0.timestamp < $1.timestamp }
        var result: [MetricSample] = []
        var anchor: MetricSample?
        var previous: MetricSample?
        for sample in sorted {
            if let previous {
                let dt = sample.timestamp.timeIntervalSince(previous.timestamp)
                if dt <= 0 { continue }
                let paused = RunningMath.paused_duration(start: previous.timestamp, end: sample.timestamp, pauses: pauses) > 0
                if dt > 90 || sample.value < previous.value || paused {
                    anchor = sample
                }
            }
            if let start = anchor {
                let seconds = sample.timestamp.timeIntervalSince(start.timestamp)
                let meters = sample.value - start.value
                if seconds > 0, meters >= 20 {
                    if let pace = RunningMath.pace_sec_per_km(active_seconds: seconds, distance_meters: meters) {
                        result.append(MetricSample(timestamp: sample.timestamp, value: pace))
                    }
                    anchor = sample
                } else if seconds >= 60 {
                    anchor = sample
                }
            } else {
                anchor = sample
            }
            previous = sample
        }
        return result
    }

    /// Allures fiables : écarte les points aberrants (arrêts, micro-coups GPS) dont
    /// l'allure sort de la plage [médiane / 3, médiane × 3].
    public static func filtered_pace_samples(from points: [GPSSample]) -> [MetricSample] {
        let raw = pace_samples(from: points)
        var result = raw
        if raw.count >= 3 {
            let values = raw.map { $0.value }
            if let median = RunningMath.median(values), median > 0 {
                let lowerBound = median / 3.0
                let upperBound = median * 3.0
                result = []
                for sample in raw {
                    if sample.value >= lowerBound, sample.value <= upperBound {
                        result.append(sample)
                    }
                }
            }
        }
        return result
    }

    /// Allure moyenne ajustée à la pente, en s/km (plat équivalent de l'effort réel).
    /// Modèle linéaire documenté : pour chaque segment, facteur d'effort = 1 − 4 × pente
    /// (pente bornée à ±20 %), cohérent avec la perte de vitesse observée en côte.
    /// Renvoie nil si le tracé ne couvre aucun segment exploitable.
    public static func grade_adjusted_pace_sec_per_km(from rawPoints: [GPSSample]) -> Double? {
        let points = normalized_points(rawPoints)
        var result: Double?
        if points.count >= 2 {
            var totalDistance = 0.0
            var flatSeconds = 0.0
            var hasSegments = false
            for index in 1..<points.count {
                let previous = points[index - 1]
                let current = points[index]
                let seconds = current.timestamp.timeIntervalSince(previous.timestamp)
                let distance = RunningMath.haversine_meters(
                    from_lat: previous.latitude,
                    from_lon: previous.longitude,
                    to_lat: current.latitude,
                    to_lon: current.longitude
                )
                if seconds > 0, distance > 0, previous.hasValidAltitude, current.hasValidAltitude {
                    hasSegments = true
                    totalDistance += distance
                    let grade = (current.altitude - previous.altitude) / distance
                    let clampedGrade = min(max(grade, -0.2), 0.2)
                    let effortFactor = 1.0 - 4.0 * clampedGrade
                    flatSeconds += seconds * effortFactor
                }
            }
            if hasSegments, totalDistance > 0, flatSeconds > 0 {
                result = flatSeconds / (totalDistance / 1000.0)
            }
        }
        return result
    }

    /// Altitude mesurée (y compris sous le niveau marin) si validée par la précision verticale.
    public static func altitude_samples(from points: [GPSSample]) -> [MetricSample] {
        var samples: [MetricSample] = []
        for point in normalized_points(points) {
            if point.hasValidAltitude {
                samples.append(MetricSample(timestamp: point.timestamp, value: point.altitude))
            }
        }
        return samples
    }

    /// Précision horizontale à chaque point dont la valeur est valide (> 0).
    public static func accuracy_samples(from points: [GPSSample]) -> [MetricSample] {
        var samples: [MetricSample] = []
        for point in normalized_points(points) {
            if point.horizontalAccuracy.isFinite, point.horizontalAccuracy > 0 {
                samples.append(MetricSample(timestamp: point.timestamp, value: point.horizontalAccuracy))
            }
        }
        return samples
    }

    /// Distance cumulée (mètres) à chaque point, par haversine successifs.
    public static func cumulative_distance_samples(from rawPoints: [GPSSample]) -> [MetricSample] {
        let points = normalized_points(rawPoints)
        var samples: [MetricSample] = []
        var total = 0.0
        for (index, point) in points.enumerated() {
            if index > 0 {
                let previous = points[index - 1]
                let segment = RunningMath.haversine_meters(
                    from_lat: previous.latitude,
                    from_lon: previous.longitude,
                    to_lat: point.latitude,
                    to_lon: point.longitude
                )
                total += segment
            }
            samples.append(MetricSample(timestamp: point.timestamp, value: total))
        }
        return samples
    }

    /// Allures des deux moitiés de l'activité, scindées à la mi-distance du tracé.
    /// Renvoie nil si le tracé est trop court ou ne couvre aucune distance.
    public static func half_pace_split(from rawPoints: [GPSSample]) -> HalfPaceSplit? {
        let points = normalized_points(rawPoints)
        var result: HalfPaceSplit?
        if points.count >= 2, let firstPoint = points.first, let lastPoint = points.last {
            var cumulative: [Double] = []
            var total = 0.0
            for (index, point) in points.enumerated() {
                if index > 0 {
                    let previous = points[index - 1]
                    total += RunningMath.haversine_meters(
                        from_lat: previous.latitude,
                        from_lon: previous.longitude,
                        to_lat: point.latitude,
                        to_lon: point.longitude
                    )
                }
                cumulative.append(total)
            }
            if total > 0 {
                let halfDistance = total / 2.0
                if let midTimestamp = midpoint_timestamp(points: points, cumulative: cumulative, target: halfDistance) {
                    let firstHalfSeconds = midTimestamp.timeIntervalSince(firstPoint.timestamp)
                    let secondHalfSeconds = lastPoint.timestamp.timeIntervalSince(midTimestamp)
                    let halfKilometers = halfDistance / 1000.0
                    if firstHalfSeconds > 0, secondHalfSeconds > 0 {
                        result = HalfPaceSplit(
                            firstHalfPaceSecPerKm: firstHalfSeconds / halfKilometers,
                            secondHalfPaceSecPerKm: secondHalfSeconds / halfKilometers
                        )
                    }
                }
            }
        }
        return result
    }

    /// Horodatage à la distance cible : interpolation linéaire dans le segment qui la franchit.
    private static func midpoint_timestamp(points: [GPSSample], cumulative: [Double], target: Double) -> Date? {
        var result: Date?
        for index in 1..<cumulative.count {
            if cumulative[index] >= target {
                let segmentStart = cumulative[index - 1]
                let segmentLength = cumulative[index] - segmentStart
                if segmentLength > 0 {
                    let fraction = (target - segmentStart) / segmentLength
                    let startInterval = points[index - 1].timestamp.timeIntervalSinceReferenceDate
                    let endInterval = points[index].timestamp.timeIntervalSinceReferenceDate
                    result = Date(timeIntervalSinceReferenceDate: startInterval + (endInterval - startInterval) * fraction)
                }
                break
            }
        }
        return result
    }

    /// Meilleur kilomètre CONTIGU du tracé, temps écoulé ; pas seulement
    /// les kilomètres numérotés depuis le départ.
    public static func best_kilometer_pace_sec_per_km(from points: [GPSSample]) -> Double? {
        SessionRecords.fastest_time(distanceSamples: cumulative_distance_samples(from: points), distanceMeters: 1000)
    }
}
